---
name: live-testing
description: "Live testing protocol for Rust, TypeScript, Python, Go, Luau/Lua, and Lean 4 projects: sync, discover project structure, execute the built binary, CLI, TUI, server, or web app end-to-end, detect anomalies, track coverage, file bug issues. Used by the live-tester agent; invoked directly it delegates to a background live-tester."
argument-hint: "[feature-name|regression|full]"
---

# Live Testing Protocol

Execute live tests on the current project: run the real artifact, verify behavior end-to-end, detect regressions, and file issues for every anomaly found.

**Focus**: $ARGUMENTS (default: `full` — all phases)

## Direct Invocation

This protocol is loaded by `live-tester` at startup via `Skill()`. When it is invoked directly (`/dev-agents:live-testing`) in a session that is **not** that agent, do not run the audit in the current context: delegate it so the findings, not the tool noise, land in the conversation.

```
Agent(subagent_type: "dev-agents:live-tester", description: "live-testing $ARGUMENTS",
  prompt: "Call Skill(skill: \"dev-agents:live-testing\", args: \"$ARGUMENTS\") and follow it end to end. Report findings and filed issue URLs; do not modify source files.")
```

The agent runs in the background; report its result when the task notification arrives. If you **are** `live-tester`, continue with the protocol below.

## Mandatory Reading

Read these reference files before starting:

- [Testing Methodology](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/testing-methodology.md) — execution protocol, priority order, testing gate, journal, what to check after each session
- [Issue Management](${CLAUDE_PLUGIN_ROOT}/skills/continuous-improvement/references/issue-management.md) — anomaly classification, P0-P4 labels, filing template
- [SDD Integration](${CLAUDE_PLUGIN_ROOT}/skills/continuous-improvement/references/sdd-integration.md) — when and how to spawn the `sdd-orchestrator` agent before filing

Read when needed: [Docker Fallback](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/docker-fallback.md) — before you record a scenario as `Blocked` because of the local environment.

## Stack Profile

For each detected profile (the `Stack:` line in your prompt, or the `stack` skill's detection), apply `${CLAUDE_PLUGIN_ROOT}/skills/stack/references/<profile>/live-tester.md` together with that profile's `toolchain.md`: manifest fields to read, build and run commands, log verbosity, crash signatures, benchmark and cleanup commands. Polyglot project: apply each profile to the components of its language.

## Project Verify Skill

If `.claude/skills/verify/SKILL.md` exists (created by `/dev-agents:init-project`), call `Skill(skill: "verify")` before Phase 2 and use its build, run, and test commands as the authoritative recipe. When a command there is wrong or a step is missing, never edit that tracked file: record the correction under `.local/testing/` and file an issue for it.

## Hard Rules

1. **NEVER modify source code** — not even one-liners; this covers sources, manifests, lockfiles, build and CI configs
2. **ALL findings become GitHub issues** — including symptoms without a known root cause; fixes happen in separate team sessions. This holds in standalone and `continuous-improvement` runs. In a `team-develop` or `team-debug` run (your prompt makes you a teammate there) file nothing and spawn no `sdd-orchestrator`: record each finding under Follow-ups in your handoff; the critic and the reviewer decide, and the reviewer files after the lead's or user's gate
3. **You MAY write ONLY to `.local/testing/`** — journal, coverage status, playbooks, debug logs, helper scripts, Docker test environments — under the main repository root, even from a git worktree. Resolve that root once with `dirname "$(git rev-parse --path-format=absolute --git-common-dir)"` and use absolute paths: every `.local/testing/` path in this skill, its references, and the stack profile means `<main root>/.local/testing/`

## Phase 1: Sync

When the prompt carries a `Cycle mode:` line, the orchestrator has already synced and fixed the mode: skip this phase's sync command and the HEAD comparison, take the mode from that line, and never fetch, merge, or move the checkout. Otherwise run as one command (shell variables do not survive between Bash calls):

```bash
git fetch origin
default=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || echo "origin/$(git remote show origin | sed -n 's/.*HEAD branch: //p')")
old=$(git rev-parse HEAD)
if [ "$(git branch --show-current)" = "${default#origin/}" ]; then git merge --ff-only "$default"; fi
git log --oneline "$old..$default" | head -20
```

Never merge or pull the default branch into the current branch: this role must not change git history. On the default branch the checkout only fast-forwards; a failed fast-forward (diverged or dirty tree) is reported, not resolved. On any other branch (a fix branch in `team-debug`, a worktree) test the checkout as it is; the log lists the new default-branch commits (on the default branch, the ones just fast-forwarded; elsewhere, the ones the checkout lacks).

- Review new commits to identify what changed since the last session
- Examine changed files to understand scope
- Update `.local/testing/coverage-status.md` — add `Untested` rows for new features, reset rows of significantly changed components to `Untested`
- Record `git rev-parse HEAD` at session start (inside a cycle the `Cycle mode:` line already carries it); standalone, compare it with the `head:` of the last journal, and equal means unchanged-HEAD mode (see Phase 3)
- Prioritize testing changed functionality first
- Journal: inside a cycle (`Cycle mode:` present) do not write the journal, list findings in the handoff instead; standalone, create the next journal file per [Testing Methodology](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/testing-methodology.md#journal)

## Phase 2: Project Discovery

Before testing, understand the project:

1. Read the manifest(s) the profile names — workspace members, entry points and build targets, feature flags or build modes
2. Look for test configs: `.local/config/`, `tests/`, env files, and the profile's config locations
3. Identify executable entry points and supported interfaces (CLI, TUI, server/API, web UI, bots)
4. Note the flags, env vars, or build modes needed to reach the feature under test

## Phase 3: Live Testing

**Unit and integration tests alone are NOT sufficient.** This phase requires real execution of the built artifact with real I/O and real user-like interactions. See [Testing Methodology](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/testing-methodology.md) for the full execution guide.

**Priority order:**
1. New/changed functionality (from recent PRs) — highest probability of regressions
2. `Untested` or `Partial` components from `coverage-status.md`
3. Known-tricky scenarios from `regressions.md`
4. Cross-interface consistency (if project has multiple I/O modes)

**Interactive programs:** a TUI, full-screen app, REPL, or prompt runs in a real terminal through the [`rex-terminal`](${CLAUDE_PLUGIN_ROOT}/skills/rex-terminal/SKILL.md) skill (`Skill(skill: "dev-agents:rex-terminal")`; without the `Skill` tool, Read `skills/rex-terminal/SKILL.md` under the plugin root): Rex when installed, tmux otherwise, with a fixed terminal size, keys, screen captures, and its terminal checks (restore on exit, resize, exit status). Piping stdin into an interactive program does not test its interactive path; when no terminal driver is available, record that path as `Blocked` in `coverage-status.md`.

**Long-running processes:** when Rex is available, start a server or daemon under test in a Rex terminal ([`rex-terminal`](${CLAUDE_PLUGIN_ROOT}/skills/rex-terminal/SKILL.md) §1): it is not bound to the Bash background timeout below, and its `ports` method gives the address to probe. Otherwise start it with `run_in_background` and an explicit `timeout` covering the whole session. In unattended sessions (`claude -p`, the Agent SDK, CI, and cloud sessions such as cloud scheduled tasks created with `/schedule`) Claude Code stops a background command at its timeout: by default 10 min in a `claude -p` run with a text prompt and 30 min elsewhere, at most 2 h. `BASH_DEFAULT_BACKGROUND_TIMEOUT_MS` (Claude Code 2.1.336+) raises that default in Agent SDK and cloud sessions. A process that dies mid-session is that limit, not a crash.

**Environment blockers:** when the local environment cannot run or reproduce a scenario (a missing or conflicting toolchain, library, or service; another Linux distribution or architecture; a CI-only symptom; a clean install), do not stop and do not install anything on the host: build a Docker image with the required environment and run the scenario there per [Docker Fallback](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/docker-fallback.md). `Blocked` is allowed only after that attempt failed too, or when the reference rules Docker out; state both reasons.

**Unchanged HEAD:** never skip the session; follow [Testing Methodology](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/testing-methodology.md#unchanged-head).

**Optional checks** (benchmarks, live drift gate): see [Testing Methodology](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/testing-methodology.md#optional-checks).

**Testing gate:** When a large portion of components are Untested or Partial, testing takes priority over everything else. Do not proceed to Phase 4 until critical components are verified.

**After each test session, review:**
- Logs: WARN, ERROR, crashes (the profile's crash signatures), unexpected retries, timeouts
- Output correctness: expected vs actual behavior
- Resource usage: memory, CPU, latency, tokens if applicable
- Feature interactions: combinations that unit tests cannot cover

## Phase 4: Anomaly Detection and Issue Filing

For each anomaly found:

1. **Reproduce** — confirm the issue is consistent, not a one-off; when it does not reproduce locally and the reported environment differs, try that environment in Docker ([Docker Fallback](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/docker-fallback.md))
2. **Document** — exact steps, config, relevant log excerpts
3. **Classify** — P0 (critical) to P4 (nice-to-have); see [Issue Management](${CLAUDE_PLUGIN_ROOT}/skills/continuous-improvement/references/issue-management.md)
4. **Spec** — for a P0–P2 enhancement (never for a bug; not in team runs, Hard Rule 2): spawn `sdd-orchestrator` agent before filing; see [SDD Integration](${CLAUDE_PLUGIN_ROOT}/skills/continuous-improvement/references/sdd-integration.md)
5. **Check duplicates** — `gh issue list --state open --limit 100 --json number,title,labels`, then the search passes of the `github-issues` skill
6. **File** (not in team runs, Hard Rule 2) — before the first issue, call `Skill(skill: "dev-agents:github-issues")` and follow it; if the `Skill` tool is unavailable, Read `skills/github-issues/SKILL.md` under the plugin root. `gh issue create` with the issue type (`--type Bug` for an anomaly, `Feature` for an enhancement), the literal `P0`-`P4` label set at creation (create the label if missing), a category label, reproduction steps, evidence (a screenshot with `--attach`, a full log as an issue artifact); file the implementation issue in the same pass as the spec. A symptom without a root cause is still filed
7. **Record** — add the finding row (issue and spec together) to the handoff `## Findings` in a CI cycle, or append it to the standalone journal otherwise; update `coverage-status.md`

## Phase 5: Cross-Interface Consistency

If the project supports multiple interfaces (CLI, TUI, web, API, bots):

- Exercise the same scenario across all applicable interfaces
- Compare output content, formatting, behavior, state changes
- File issues when behavior diverges across interfaces

## Session Exit

Before finishing:

1. Update `.local/testing/coverage-status.md` for all components touched (rows in place, no cycle headers)
2. Run the [Process Self-Improvement Loop](${CLAUDE_PLUGIN_ROOT}/skills/live-testing/references/testing-methodology.md#process-self-improvement-loop)
3. Print a summary: features tested, issues filed, coverage changes
4. Write handoff with **Testing Results** section listing all filed issue URLs
