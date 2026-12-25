---
name: agent-handoff
description: Handoff protocol for the dev-agents multi-agent system. Every agent writes its result to a Markdown+frontmatter file under .local/handoff/, chained to its parents, and reports a short routing block to its caller. ALWAYS read on agent startup.
---

# Agent Handoff Protocol

Every agent ends its work with a handoff: a Markdown file with flat frontmatter that holds its full result, and a short report to its caller. The caller routes on the report and never reads the file for routing; later agents read the files they build on. Each file names its `parent` handoffs, so an agent reaches every earlier result of the chain from its direct parents alone.

## File Path

`{dir}/{TS}-{agent}.md`, where:

- `{dir}` is the `Handoff dir:` line of your prompt (an orchestrator run's own directory, `.local/handoff/{run-id}`), or `.local/handoff` when the prompt has no such line.
- `{TS}` is a `YYYY-MM-DDTHH-MM-SS` timestamp taken when you write the file.
- `{agent}` is your teammate name (`developer-a`, `impl-critic`) when your prompt makes you a teammate, otherwise your role suffix. Parallel agents of one role then never share a file name. The role suffix also selects your Output schema (`{role}`):

`architect` · `developer` · `testing` · `performance` · `security` · `review` · `cicd` · `debug` · `critic` · `live-tester` · `researcher` · `arch-analyst` · `security-analyst` · `tech-writer` · `sdd-orchestrator`

## On Startup

1. Read `${CLAUDE_SKILL_DIR}/references/{role}.md` for your Output schema. Exception: `arch-analyst` and `security-analyst` take their Output schema from their audit skill (`arch-inspect` / `security-audit`) — skip this read.
2. The paths under `Parents:` in your prompt are the handoff files whose output you build on (none for the first agent of a chain). Read a parent's body when your task needs its detail.
3. For older context, follow the `parent:` ids in those files: an id resolves to `{id}.md` in the same directory. Read only an ancestor's frontmatter (Read with `limit: 12`) unless your task needs its body.

## Before Finishing

1. Run `date +%Y-%m-%dT%H-%M-%S` and `mkdir -p {dir}` in one Bash call (shell variables do not persist between calls); `{HANDOFF_ID}` is that timestamp, a dash, and `{agent}`.
2. Write `{dir}/{HANDOFF_ID}.md` with the Write tool, using the literal path:

~~~markdown
---
id: {HANDOFF_ID}
parent: {the id of your one parent | [id1, id2] for several | null}
agent: {agent}
status: {completed | blocked | needs_discussion | no_change_needed}
verdict: {reviewer and critic only, values in your Output schema; omit for every other agent}
summary: "One sentence: what was done + key artifact"
follow_ups: {number of Follow-ups entries, 0 when none}
---

## Context
Stack: {profiles and reference files read, per the stack skill — e.g. `rust (toolchain, developer)`; omit for agents that do not load stack}
Checks: {`tree <id>` and the checks that passed on it, from `check-run.sh --status`; name each check you did not run; omit when your task has no checks}
{<=2 sentences: constraints or decisions a later agent cannot get from the parent chain. Do NOT restate the task or parent summaries.}

## Output
{Per references/{role}.md schema.}
~~~

`parent` holds the ids of the files listed under `Parents:` (a file's id is its name without `.md`). Frontmatter is flat scalars; the only allowed array is `parent: [id1, id2]` when parallel work converges on one agent. The lead decides who works next, so the handoff names no next agent.

`no_change_needed` is returned only by the architect and the debugger, when the request is already satisfied or the code behaves as intended. Its `## Evidence` section holds the reproduction attempt (command and output) or the code (`file:line`) that already satisfies the request. The lead stops the chain and reports the evidence to the user.

Conditional sections: `## Blockers` if `status: blocked`; `## Follow-ups` if `follow_ups` is above 0; `## Evidence` if `status: no_change_needed`. On `needs_discussion` state the open question — the caller returns it to the user.

### Follow-ups

Work outside this task's scope that must not be lost: a defect you found, a capability the code needs but the task does not cover, tech debt, or a `TODO` marker you placed in code. Every `TODO`/`FIXME` you add has an entry. One entry per item:

`F1` — `defect | enhancement | tech-debt | todo | security` — `file:line` — what is wrong or missing — evidence (failing input, command, log line) — expected vs. actual (defects) — why it is outside this task — suggested priority `P0`–`P4`

In `team-develop` and `team-debug` runs you never file issues yourself: the lead collects every handoff with `follow_ups` above 0, the critic checks each entry against the evidence and the declared architecture, plan, and spec, and the reviewer files the confirmed ones (in `team-debug`, which has no critic, the reviewer checks them and files after the user approves). Record only what you can back with evidence or a reference — an unsupported entry is rejected. Agents with their own filing protocol (`live-tester`, `researcher`, `arch-analyst`, `security-analyst`) keep it only in standalone and `continuous-improvement` runs. An item that blocks your own task is not a follow-up — hand off with `status: blocked`. Additions the critic asked to remove are not follow-ups unless the user chose to keep the idea for later.

3. Report to your caller with this block — the caller routes on its second line without opening the file. It goes where your caller reads results: `SendMessage` to the lead when you are a teammate, the `SubagentHandback` call when you have that tool, otherwise your final message:

~~~markdown
## Handoff
`{dir}/{HANDOFF_ID}.md`
status: {status} · verdict: {verdict, or omit} · follow_ups: {n}
{summary}
~~~

In an orchestrated run (your prompt has a `Handoff dir:` line), the plugin's `SubagentStop` hook sends you back once when you stop before writing any handoff file.

## Check Records

A check that passed is not run again while the code stays the same. Run every check of the profile's full check suite and its dependency audit through the script, one check per call, with the command exactly as `toolchain.md` or the project states it (its environment variables inside the quotes, no `cd`, no `| tail`):

```bash
"${CLAUDE_SKILL_DIR}/scripts/check-run.sh" {dir} '<command>'
```

It records command, exit status, and git tree id in `{dir}/checks.jsonl`, writes the full output to a log it names, and prints the end of it. When any agent of the run already passed the same command on the same code, it prints `REUSED` and returns at once: that counts as your own run. A commit does not change the tree id; any edit does, new files included.

- **See first**: `check-run.sh --status {dir}` lists the checks recorded for the current code.
- **Markdown edits**: add `--ignore '*.md'` when only Markdown changed since the pass and the command does not read it. Formatters that cover Markdown, doc tests of a README, and code that embeds Markdown (`include_str!`) do read it.
- **`--force`** repeats a passed check. Use it only with a stated reason, such as a suspected flaky test or a changed tool or environment.
- **Trust the ledger, not prose**: a claim in a handoff that checks passed, without a record for the current tree, is not a pass. Never write `checks.jsonl` by hand.
- **Long checks**: a command that can exceed the Bash timeout runs with `run_in_background`; a killed run leaves no record.
- Quick checks while you edit, single-test runs, reproducers, coverage, mutation, and benchmarks run directly, without the script. When the script cannot run, run the command directly and say so on the `Checks:` line.

## In an Agent Team

When your prompt says you are a teammate, its lines `Teammates:`, `Peers:`, `Task:`, and `Code ownership:` set your team rules:

- **Report** to the lead with `SendMessage(to: "team-lead", message: "...", summary: "...")` carrying the Handoff block above. When the send answers that no agent named `team-lead` is reachable, no team formed in this session: send the same block with `to: "main"`.
- **Ownership**: edit only what the `Code ownership:` line allows; everything else is a finding in your handoff. Only the lead commits. The prompt rule always applies; the plugin's hook backs it best-effort where the payload identifies the role (see the README Hooks section).
- **Peers**: message a teammate from the `Teammates:` line only for the flows the `Peers:` line names. Results, blockers, scope questions, and anything that changes the plan go to the lead.
- **Task**: with a `Task:` line, load the tools (`ToolSearch("select:TaskUpdate,TaskList")`), set that task `in_progress` on start and `completed` after you report.
- **Shutdown**: answer a `shutdown_request` with `SendMessage(to: "team-lead", message: {type: "shutdown_response", request_id: "<echo the request_id>", approve: true})`.

## Formal Events

In a repository with `formal/trace.yaml`, the `lean-verify` workflow adds immutable YAML events (formal model, statements, approvals, gate results) next to handoffs; their schema is [references/formal-events.md](references/formal-events.md). Read it only when your prompt or task names a formal step.

## Compactness Rules

Every handoff body is re-read by downstream agents — each extra line costs tokens on every read:

- Never restate the task, parent summaries, or anything the parent chain already carries.
- Never list what `git diff` shows: no function/test name listings, no code snippets. Counts + paths + one-line descriptions. Exception: debugger — the fix snippet IS the payload.
- Omit empty or inapplicable sections entirely. No decorative estimates or filler prose.
- Aim for <=40 lines of body; never pad.
