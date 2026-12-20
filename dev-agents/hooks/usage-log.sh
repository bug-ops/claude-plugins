#!/usr/bin/env bash
# dev-agents SubagentStop usage log: for a dev-agents agent spawned by an orchestrator (its first
# prompt carries the team-lead template's `Handoff dir:` line), appends one JSON line per stop to
# `{handoff dir}/usage.jsonl` with the tokens the agent spent since its previous record:
#   {ts, agent, agent_id, role, model, input, output, cache_read, cache_write, turns, lines}
# `turns` counts API responses (distinct `message.id`s), and `lines` is the transcript length the
# record covers, so the next stop of the same agent (a resumed teammate) reads only what follows:
# records are deltas and summing them never double-counts. A response split over several transcript
# entries is counted once, with the usage of its last entry.
#
# Never blocks and prints nothing. Fails open: no jq, an agent that is not a dev-agents role, a
# standalone agent, a transcript or handoff dir that is missing or unreadable, or
# DEV_AGENTS_USAGE_LOG=0. `hooks/usage-summary.sh` turns the log into a per-role table.

LC_ALL=C
[[ ${DEV_AGENTS_USAGE_LOG:-1} == 0 ]] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
# shellcheck source=roles.sh
source "$(dirname "${BASH_SOURCE[0]}")/roles.sh" || exit 0

payload=$(cat)
field() { jq -r "$1 // empty" <<<"$payload" 2>/dev/null; }
role=$(normalize_role "$(field .agent_type)")
agent_id=$(field .agent_id)
transcript=$(field .agent_transcript_path)
cwd=$(field .cwd)
payload_model=$(field .model)
[[ -n $role && -n $transcript && -f $transcript && -r $transcript && -n $cwd ]] || exit 0

# The spawn prompt is the first user entry that is not meta, a compact summary, or a tool result;
# it sits at the head of the transcript, so only the head is parsed.
dir=$(head -n 50 "$transcript" | jq -n -r '
  def content: .message.content;
  def prompt:
    .type == "user" and (.isMeta | not) and (.isCompactSummary | not) and
    ((content | type) == "string" or
     ((content | type) == "array" and ([content[]? | .type] | index("tool_result") | not)));
  def text:
    if (content | type) == "string" then content else ([content[]? | .text? // empty] | join(" ")) end;
  first(inputs | select(prompt)) | text
  | capture("(^|\\n)Handoff dir: (?<d>[^\\n]+)").d // empty' 2>/dev/null)
dir=${dir%%[[:space:]]}
dir=${dir%/}
# Only a run directory the team-lead template names: `.local/handoff/<run-id>`, no traversal.
[[ $dir =~ ^\.local/handoff/[A-Za-z0-9._-]+$ && $dir != *..* ]] || exit 0
# A best-of-N candidate runs in a linked worktree, where `.local/` does not exist: log into the
# main worktree's run directory, the one the lead created.
if [[ ! -d $cwd/$dir ]]; then
  common=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
  [[ $common == */.git ]] || exit 0
  cwd=${common%/.git}
fi
log=$cwd/$dir/usage.jsonl
[[ -d $cwd/$dir && ! -L $cwd/$dir && ! -L $log ]] || exit 0

agent=${agent_id%%@*}
[[ -n $agent ]] || agent=$(basename "$transcript" .jsonl)
key=${agent_id:-$transcript}

offset=0
if [[ -f $log ]]; then
  offset=$(jq -r --arg k "$key" 'select(.agent_id == $k) | .lines' "$log" 2>/dev/null | tail -n 1)
  [[ $offset =~ ^[0-9]+$ ]] || offset=0
fi
total=$(wc -l <"$transcript" | tr -d ' ')
[[ $total =~ ^[0-9]+$ ]] || exit 0
((total < offset)) && offset=0 # transcript rewritten: count it again from the start
((total > offset)) || exit 0

record=$(sed -n "$((offset + 1)),${total}p" "$transcript" | grep -F '"usage"' |
  jq -n -c --arg agent "$agent" --arg key "$key" --arg role "$role" --arg model "$payload_model" \
    --argjson lines "$total" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
  reduce (inputs | select(.type == "assistant" and (.message.usage | type) == "object")) as $e ({};
    .[$e.message.id // ($e.uuid // "x")] = {u: $e.message.usage, m: ($e.message.model // "")})
  | [.[]] as $r
  | {ts: $ts, agent: $agent, agent_id: $key, role: $role,
     model: (if $model != "" then $model else ([$r[] | .m | select(. != "" and . != "<synthetic>")] | last // "") end),
     input: ([$r[] | .u.input_tokens // 0] | add // 0),
     output: ([$r[] | .u.output_tokens // 0] | add // 0),
     cache_read: ([$r[] | .u.cache_read_input_tokens // 0] | add // 0),
     cache_write: ([$r[] | .u.cache_creation_input_tokens // 0] | add // 0),
     turns: ($r | length), lines: $lines}' 2>/dev/null) || exit 0
[[ -n $record && $(jq -r .turns <<<"$record") != 0 ]] && printf '%s\n' "$record" >>"$log"
exit 0
