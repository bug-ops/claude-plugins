#!/usr/bin/env bash
# dev-agents SubagentStop gate: a dev-agents agent spawned by an orchestrator (its first prompt
# carries the team-lead template's `Handoff dir:` line) that stops without ever having written a
# handoff file is sent back once to write it (agent-handoff protocol, "Before Finishing").
# A standalone agent is never gated.
#
# Passes once the agent's transcript holds any Write or Edit of a `.local/handoff/**.md` file, so
# a later short turn (a reply to the lead or a peer) is never blocked; a missed handoff in a
# resumed round is left to the lead's outcome table. A turn whose prompt is a `shutdown_request`
# passes. A prompt is a user entry that is not `isMeta` or `isCompactSummary` and carries no
# `tool_result`.
#
# Fast path: when `last_assistant_message` holds the protocol's `## Handoff` block and the file it
# names (a `.local/handoff/<run>/<id>.md` path, relative to the payload `cwd` or absolute) exists,
# the gate passes without parsing the transcript. On Claude Code 2.1.353+ that field also holds the
# report of an agent that hands back through `SubagentHandback`, and only from 2.1.353 can a
# SubagentStop hook block such an agent; on older versions the gate cannot send it back.
#
# Fails open: no jq, an agent that is not a dev-agents role, the second stop of a turn
# (`stop_hook_active`), a transcript that is missing or unreadable, or
# DEV_AGENTS_HANDOFF_GATE=0.

LC_ALL=C
[[ ${DEV_AGENTS_HANDOFF_GATE:-1} == 0 ]] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
# shellcheck source=roles.sh
source "$(dirname "${BASH_SOURCE[0]}")/roles.sh" || exit 0

payload=$(cat)
field() { jq -r "$1 // empty" <<<"$payload" 2>/dev/null; }

[[ $(field .stop_hook_active) == true ]] && exit 0
role=$(normalize_role "$(field .agent_type)")
[[ -n $role ]] || exit 0

handoff=$(field .last_assistant_message | sed -n '/^## Handoff[[:space:]]*$/,$p' | sed -n 's/^`\([^`]*\)`[[:space:]]*$/\1/p' | head -n 1)
if [[ $handoff =~ (^|/)\.local/handoff/[^/]+/[^/]+\.md$ && $handoff != *..* ]]; then
  [[ $handoff == /* ]] || handoff=$(field .cwd)/$handoff
  [[ -f $handoff ]] && exit 0
fi

transcript=$(field .agent_transcript_path)
[[ -n $transcript && -f $transcript && -r $transcript ]] || exit 0

verdict=$(jq -n -r '
  def content: .message.content;
  def prompt:
    .type == "user" and (.isMeta | not) and (.isCompactSummary | not) and
    ((content | type) == "string" or
     ((content | type) == "array" and ([content[]? | .type] | index("tool_result") | not)));
  def text:
    if (content | type) == "string" then content else ([content[]? | .text? // empty] | join(" ")) end;
  def handoff_write:
    .type == "assistant" and (content | type) == "array" and
    any(content[]; .type == "tool_use" and (.name == "Write" or .name == "Edit" or .name == "MultiEdit")
      and ((.input.file_path // "") | test("(^|/)\\.local/handoff/.+\\.md$")));
  reduce inputs as $e ({seen: false, run: false, wrote: false, shutdown: false};
    if ($e | prompt) then
      (if .seen then . else .run = ($e | text | test("(^|\\n)Handoff dir: ")) end)
      | .seen = true | .shutdown = ($e | text | test("shutdown_request"))
    elif ($e | handoff_write) then .wrote = true
    else . end)
  | if .run and (.wrote or .shutdown | not) then "block" else "pass" end' "$transcript" 2>/dev/null)

[[ $verdict == block ]] || exit 0
jq -n --arg r "dev-agents: you have not written a handoff file yet. Write it and report its Handoff block as the agent-handoff protocol says (Before Finishing). If this task needs no handoff (a plain question), stop again." \
  '{decision: "block", reason: $r}'
