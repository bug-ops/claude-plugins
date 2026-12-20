#!/usr/bin/env bash
# Feeds synthetic SubagentStop payloads and transcripts to dev-agents/hooks/handoff-gate.sh.
set -euo pipefail

gate=$(cd "$(dirname "$0")/../.." && pwd -P)/dev-agents/hooks/handoff-gate.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
status=0

prompt() { jq -nc --arg t "$1" '{type: "user", message: {role: "user", content: $t}}'; }
meta() { jq -nc --arg t "$1" '{type: "user", isMeta: true, message: {role: "user", content: [{type: "text", text: $t}]}}'; }
compact() { jq -nc --arg t "$1" '{type: "user", isCompactSummary: true, message: {role: "user", content: $t}}'; }
result() { jq -nc '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: "t1", content: "ok"}]}}'; }
tool() { jq -nc --arg n "$1" --arg p "$2" '{type: "assistant", message: {role: "assistant", content: [{type: "tool_use", id: "t1", name: $n, input: {file_path: $p}}]}}'; }
say() { jq -nc --arg t "$1" '{type: "assistant", message: {role: "assistant", content: [{type: "text", text: $t}]}}'; }

spawn=$'You are a teammate in this session\'s agent team, role `developer`.\n\nStack: rust\nHandoff dir: .local/handoff/2026-12-13T10-00-00-develop\nCode ownership: only developer edits source.'
handoff=/repo/.local/handoff/2026-12-13T10-00-00-develop/2026-12-13T10-05-00-developer.md

transcript() { # <lines...> -> path of a new transcript file
  local f
  f=$(mktemp "$work/t.XXXXXX") # a counter would not survive the command substitution the callers use
  printf '%s\n' "$@" >"$f"
  echo "$f"
}

expect() { # <block|pass> <name> <agent_type> <transcript> [stop_hook_active] [env assignment]
  local want=$1 name=$2 out got=pass
  # a here-string, not a pipe: a gate that exits before reading stdin would SIGPIPE the writer under pipefail
  out=$(env ${6:+"$6"} bash "$gate" <<<"$(jq -nc --arg a "$3" --arg t "$4" --argjson s "${5:-false}" \
    '{hook_event_name: "SubagentStop", agent_type: $a, agent_transcript_path: $t, stop_hook_active: $s}')")
  jq -e '.decision == "block"' <<<"$out" >/dev/null 2>&1 && got=block
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected $want, got $got: $out" >&2
    status=1
  fi
}

missing=$(transcript "$(prompt "$spawn")" "$(meta "skill text")" "$(tool Read /repo/src/a.rs)" "$(result)" "$(say finished)")
expect block "orchestrated agent with no handoff is sent back" dev-agents:developer "$missing"
expect block "bare role name resolves" developer "$missing"
wrapped=$(transcript "$(prompt "<teammate-message teammate_id=\"team-lead\">
$spawn
</teammate-message>")" "$(say finished)")
expect block "spawn prompt wrapped as a teammate message is a run" dev-agents:developer "$wrapped"
expect pass "second stop of the turn passes" dev-agents:developer "$missing" true
expect pass "DEV_AGENTS_HANDOFF_GATE=0 disables the gate" dev-agents:developer "$missing" false DEV_AGENTS_HANDOFF_GATE=0
expect pass "non-dev-agents agent passes" general-purpose "$missing"

wrote=$(transcript "$(prompt "$spawn")" "$(tool Write "$handoff")" "$(result)" "$(say finished)")
expect pass "handoff written with Write passes" dev-agents:developer "$wrote"

edited=$(transcript "$(prompt "$spawn")" "$(tool Edit "$handoff")" "$(result)")
expect pass "handoff edited passes" dev-agents:developer "$edited"

later=$(transcript "$(prompt "$spawn")" "$(tool Write "$handoff")" "$(result)" "$(compact "summary")" \
  "$(prompt '<teammate-message teammate_id="team-lead">Update the doc comment.</teammate-message>')" "$(say finished)")
expect pass "later short turn after a handoff passes" dev-agents:developer "$later"

other=$(transcript "$(prompt "$spawn")" "$(tool Write /repo/.local/notes.md)" "$(tool Write /repo/docs/handoff.md)" "$(result)")
expect block "a non-handoff markdown write does not count" dev-agents:developer "$other"

standalone=$(transcript "$(prompt "Update the README install section.")" "$(tool Edit /repo/README.md)" "$(result)")
expect pass "standalone agent without Handoff dir passes" dev-agents:tech-writer "$standalone"

injected=$(transcript "$(prompt "Answer a question.")" "$(meta "$spawn")" "$(say finished)")
expect pass "Handoff dir in skill text does not make a run" dev-agents:architect "$injected"

shutdown=$(transcript "$(prompt "$spawn")" "$(say working)" \
  "$(prompt '<teammate-message teammate_id="team-lead">{"type":"shutdown_request","request_id":"r1"}</teammate-message>')")
expect pass "shutdown turn passes" dev-agents:developer "$shutdown"

handback() { jq -nc --arg m "$1" '{type: "assistant", message: {role: "assistant", content: [{type: "tool_use", id: "t2", name: "SubagentHandback", input: {message: $m}}]}}'; }
report=$'## Handoff\n`.local/handoff/2026-12-13T10-00-00-develop/2026-12-13T10-05-00-developer.md`\nstatus: completed · follow_ups: 0\nDone.'
handed=$(transcript "$(prompt "$spawn")" "$(tool Read /repo/src/a.rs)" "$(result)" "$(handback "$report")")
expect block "SubagentHandback without a handoff file is sent back" dev-agents:developer "$handed"
handed_wrote=$(transcript "$(prompt "$spawn")" "$(tool Write "$handoff")" "$(result)" "$(handback "$report")")
expect pass "SubagentHandback after writing the handoff passes" dev-agents:developer "$handed_wrote"

# Fast path: the reported handoff file exists under the payload cwd, so the transcript is not read.
mkdir -p "$work/repo/.local/handoff/2026-12-13T10-00-00-develop"
touch "$work/repo/.local/handoff/2026-12-13T10-00-00-develop/2026-12-13T10-05-00-developer.md"
expect_msg() { # <block|pass> <name> <last_assistant_message> <transcript>
  local want=$1 name=$2 out got=pass
  out=$(jq -nc --arg m "$3" --arg t "$4" --arg c "$work/repo" \
    '{hook_event_name: "SubagentStop", agent_type: "dev-agents:developer", agent_transcript_path: $t, cwd: $c,
      stop_hook_active: false, last_assistant_message: $m}' | bash "$gate")
  jq -e '.decision == "block"' <<<"$out" >/dev/null 2>&1 && got=block
  if [[ $got == "$want" ]]; then echo "ok   $name"; else echo "FAIL $name: expected $want, got $got: $out" >&2; status=1; fi
}
expect_msg pass "reported handoff that exists passes without the transcript" "$report" "$handed"
expect_msg block "reported handoff that does not exist falls back to the transcript" \
  "${report//developer.md/missing.md}" "$handed"
expect_msg block "a path outside .local/handoff is ignored" $'## Handoff\n`README.md`\nstatus: completed' "$handed"
expect_msg block "a traversal path is ignored" \
  $'## Handoff\n`.local/handoff/../../x/y.md`\nstatus: completed' "$handed"

expect pass "missing transcript fails open" dev-agents:developer "$work/none.jsonl"
broken=$(transcript "$(prompt "$spawn")" '{not json')
expect pass "malformed transcript fails open" dev-agents:developer "$broken"

exit "$status"
