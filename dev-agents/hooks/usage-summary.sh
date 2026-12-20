#!/usr/bin/env bash
# Prints a per-role token table from the usage logs that hooks/usage-log.sh writes:
#   usage-summary.sh .local/handoff/<run-id>/usage.jsonl [more logs...]
# Columns: agents (distinct agent ids), stops (records: first stop plus one per resume), turns (API
# responses), input, output, cache_read, cache_write (tokens), and hit = cache_read / (input +
# cache_read + cache_write), the share of input served from the prompt cache. The last row is the
# total. Covers the teammates only: the lead's own usage is not in the log. Malformed lines are skipped.
set -euo pipefail
(($# > 0)) || { echo "usage: usage-summary.sh <usage.jsonl>..." >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "usage-summary.sh: jq is required" >&2; exit 1; }

cat -- "$@" | jq -R -r -n '
  def k: if . >= 1000000 then "\(. / 100000 | floor / 10)M" elif . >= 1000 then "\(. / 100 | floor / 10)k" else tostring end;
  def hit: (.input + .cache_read + .cache_write) as $all | if $all == 0 then "-" else "\(.cache_read * 100 / $all | floor)%" end;
  def row($name): "| \($name) | \(.agents) | \(.stops) | \(.turns) | \(.input | k) | \(.output | k) | \(.cache_read | k) | \(.cache_write | k) | \(hit) |";
  def sum: {agents: (map(.agent_id) | unique | length), stops: length, turns: (map(.turns) | add),
            input: (map(.input) | add), output: (map(.output) | add),
            cache_read: (map(.cache_read) | add), cache_write: (map(.cache_write) | add)};
  [inputs | fromjson? | select(type == "object" and (.role | type) == "string")
   | .input //= 0 | .output //= 0 | .cache_read //= 0 | .cache_write //= 0 | .turns //= 0] as $r
  | if ($r | length) == 0 then "no usage records" else
    "| role | agents | stops | turns | input | output | cache read | cache write | hit |",
    "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ($r | group_by(.role) | map(sum + {role: .[0].role})
     | sort_by(-(.input + .output + .cache_read + .cache_write)) | .[] | row(.role)),
    ($r | sum | row("**total**"))
    end'
