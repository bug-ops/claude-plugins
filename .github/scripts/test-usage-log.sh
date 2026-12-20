#!/usr/bin/env bash
# Feeds synthetic SubagentStop payloads and transcripts to dev-agents/hooks/usage-log.sh and checks
# the records it appends, then the table dev-agents/hooks/usage-summary.sh prints from them.
set -euo pipefail

hooks=$(cd "$(dirname "$0")/../.." && pwd -P)/dev-agents/hooks
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
status=0
run=.local/handoff/2026-12-20T10-00-00-develop
repo=$work/repo
log=$repo/$run/usage.jsonl
mkdir -p "$repo/$run"

ok() { echo "ok   $1"; }
fail() { echo "FAIL $1" >&2; status=1; }
check() { if eval "$2"; then ok "$1"; else fail "$1: $3"; fi; }

prompt() { jq -nc --arg t "$1" '{type: "user", isSidechain: true, message: {role: "user", content: $t}}'; }
# One API response, written as one transcript entry per content block; the last entry carries the final usage.
response() { # <id> <input> <output> <cache_read> <cache_write>
  jq -nc --arg id "$1" '{type: "assistant", isSidechain: true, message: {id: $id, model: "claude-sonnet-5-5", role: "assistant",
    content: [{type: "text", text: "thinking"}], usage: {input_tokens: 3, output_tokens: 1, cache_read_input_tokens: 0, cache_creation_input_tokens: 0}}}'
  jq -nc --arg id "$1" --argjson i "$2" --argjson o "$3" --argjson r "$4" --argjson w "$5" '{type: "assistant", isSidechain: true,
    message: {id: $id, model: "claude-sonnet-5-5", role: "assistant", content: [{type: "tool_use", id: "t1", name: "Read", input: {file_path: "/repo/src/a.rs"}}],
    usage: {input_tokens: $i, output_tokens: $o, cache_read_input_tokens: $r, cache_creation_input_tokens: $w, service_tier: "standard"}}}'
}
result() { jq -nc '{type: "user", isSidechain: true, message: {role: "user", content: [{type: "tool_result", tool_use_id: "t1", content: "the word usage in a result"}]}}'; }

spawn="You are a teammate in this session's agent team, role \`developer\`.

Stack: rust
Handoff dir: $run
Code ownership: only developer edits source."

stop() { # <agent_type> <agent_id> <transcript> [env assignment]
  # a here-string, not a pipe: a hook that exits before reading stdin would SIGPIPE the writer under pipefail
  env ${4:+"$4"} bash "$hooks/usage-log.sh" <<<"$(jq -nc --arg a "$1" --arg id "$2" --arg t "$3" --arg c "$repo" \
    '{hook_event_name: "SubagentStop", agent_type: $a, agent_id: $id, agent_transcript_path: $t, cwd: $c, stop_hook_active: false}')"
}
records() { [[ -f $log ]] && wc -l <"$log" | tr -d ' ' || echo 0; }
last() { tail -n 1 "$log" | jq -c "$1"; }

t=$work/developer.jsonl
{ prompt "$spawn"; response m1 10 50 0 4000; result; response m2 5 20 4000 300; } >"$t"
out=$(stop dev-agents:developer developer@team "$t")
check "the hook prints nothing" '[[ -z $out ]]' "$out"
check "first stop appends one record" '[[ $(records) == 1 ]]' "$(records) records"
check "responses split over entries count once, with their final usage" \
  '[[ $(last "[.agent, .role, .model, .input, .output, .cache_read, .cache_write, .turns]") == "[\"developer\",\"developer\",\"claude-sonnet-5-5\",15,70,4000,4300,2]" ]]' "$(last .)"

stop dev-agents:developer developer@team "$t"
check "a stop with no new transcript lines appends nothing" '[[ $(records) == 1 ]]' "$(records) records"

{ prompt '<teammate-message teammate_id="team-lead">Fix the finding.</teammate-message>'; response m3 7 30 4300 0; } >>"$t"
stop dev-agents:developer developer@team "$t"
check "a resumed agent's record is a delta" \
  '[[ $(records) == 2 && $(last "[.input, .output, .cache_read, .cache_write, .turns]") == "[7,30,4300,0,1]" ]]' "$(last .)"

r=$work/reviewer.jsonl
{ prompt "${spawn//developer/code-reviewer}"; response m1 9 40 0 2000; } >"$r"
stop code-reviewer reviewer@team "$r"
check "agents are tracked separately, bare role names resolve" \
  '[[ $(records) == 3 && $(last "[.agent, .role, .input]") == "[\"reviewer\",\"code-reviewer\",9]" ]]' "$(last .)"

before=$(records)
s=$work/standalone.jsonl
{ prompt "Update the README."; response m1 1 1 0 0; } >"$s"
stop dev-agents:tech-writer w1 "$s"
stop general-purpose g1 "$t"
stop dev-agents:developer d2 "$t" DEV_AGENTS_USAGE_LOG=0
x=$work/traversal.jsonl
{ prompt $'role\nHandoff dir: .local/handoff/../../etc\n'; response m1 1 1 0 0; } >"$x"
stop dev-agents:developer d3 "$x"
stop dev-agents:developer d4 "$work/none.jsonl"
check "standalone, foreign, disabled, traversal, and missing-transcript stops log nothing" \
  '[[ $(records) == "$before" ]]' "$(records) records"

table=$(bash "$hooks/usage-summary.sh" "$log")
check "summary has one row per role, busiest first" \
  '[[ $(sed -n 3p <<<"$table") == "| developer | 1 | 2 | 3 | 22 | 100 | 8.3k | 4.3k | 65% |" ]]' "$table"
check "summary total covers every record" \
  '[[ $(tail -n 1 <<<"$table") == "| **total** | 2 | 3 | 4 | 31 | 140 | 8.3k | 6.3k | 56% |" ]]' "$table"

# Acceptance: under 200 ms per stop on a 5 MB transcript (best of three, so a busy runner does not flake).
b=$work/big.jsonl
{
  prompt "$spawn"
  pad=$(head -c 4000 /dev/zero | tr '\0' y)
  for i in $(seq 1 1200); do
    printf '{"type":"assistant","message":{"id":"b%d","model":"m","content":[{"type":"tool_use","id":"t","name":"Read","input":{}}],"usage":{"input_tokens":1,"output_tokens":1,"cache_read_input_tokens":1,"cache_creation_input_tokens":1}}}\n' "$i"
    printf '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"%s"}]}}\n' "$pad"
  done
} >"$b"
best=999999
for id in big1 big2 big3; do
  start=$(date +%s%N)
  stop dev-agents:developer "$id" "$b"
  ms=$((($(date +%s%N) - start) / 1000000))
  ((ms < best)) && best=$ms
done
check "a 5 MB transcript is logged in under 200 ms (best ${best} ms)" '((best < 200)) && [[ $(last .turns) == 1200 ]]' "$(last .)"

# A best-of-N candidate stops inside a linked worktree, which has no `.local/`: the record goes to the main tree's run dir.
git -C "$repo" init -q && git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$repo" worktree add -q "$work/wt" 2>/dev/null
before=$(records)
c=$work/candidate.jsonl
{ prompt "$spawn"; response m1 11 22 0 0; } >"$c"
bash "$hooks/usage-log.sh" <<<"$(jq -nc --arg t "$c" --arg c "$work/wt" \
  '{hook_event_name: "SubagentStop", agent_type: "dev-agents:developer", agent_id: "cand@x", agent_transcript_path: $t, cwd: $c, stop_hook_active: false}')"
check "a stop in a linked worktree logs into the main tree's run dir" \
  '[[ $(records) == $((before + 1)) && $(last "[.agent, .input, .output]") == "[\"cand\",11,22]" && ! -e $work/wt/.local ]]' "$(records) records"

exit "$status"
