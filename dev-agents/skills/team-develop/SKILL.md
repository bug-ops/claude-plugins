---
name: team-develop
description: "Orchestrate Rust, TypeScript, Python, Go, Luau/Lua, and Lean 4 development using agent teams with peer-to-peer communication: classify the task into a chain, spawn specialist teammates, run the fix-review cycle, commit and open a PR. Requires CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1; CLAUDE_CODE_ENABLE_TODO_TOOLS=1 enables shared task-list coordination on Claude Code 2.1.233+."
when_to_use: "'create dev team', 'start team development', 'launch agent team', 'team workflow', 'collaborative development', 'implement this with the team'."
argument-hint: "[task-description]"
allowed-tools: Bash(printenv *), Bash(git branch *), Bash(git status *), Bash(test *), Bash(echo *), Bash(wc *), Bash(tr *)
---

# Team Develop Orchestration

You act as **team lead**. Coordinate specialist agents to implement the task.

**Task**: $ARGUMENTS

> You do NOT implement code yourself. ALL implementation is delegated. If you are about to write or edit a source file — STOP. Spawn the appropriate agent. The only files the lead edits are the changelog, the version field of the version manifests (release metadata), the `.local/protected-tests` marker (Step 4.6), `progress.json` (task-loop chain), formal approval events written by `trace-check.py approve` ([formal steps](references/formal.md)), and the winning best-of-N patch it applies with `git apply` ([performance chain](references/chain-performance.md#best-of-n-opt-in)), never source files or the dependency sections of a manifest.
> The lead drift warning from official docs: "Sometimes the lead starts implementing tasks itself instead of waiting for teammates." This must never happen.

## Preflight (collected automatically when this skill loads)

- Agent teams flag: !`printenv CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS || echo unset`
- Task tools flag: !`printenv CLAUDE_CODE_ENABLE_TODO_TOOLS || echo unset`
- Session kind: !`printenv CLAUDE_CODE_ENTRYPOINT || echo unknown`
- Current branch: !`git branch --show-current 2>/dev/null || echo not-a-git-repo`
- Uncommitted changes: !`git status --porcelain 2>/dev/null | wc -l | tr -d ' '`
- Cargo.toml: !`test -f Cargo.toml && echo present || echo missing`
- tsconfig.json: !`test -f tsconfig.json && echo present || echo missing`
- package.json: !`test -f package.json && echo present || echo missing`
- Python markers: !`test -f pyproject.toml -o -f setup.py -o -f setup.cfg -o -f requirements.txt -o -f Pipfile && echo present || echo missing`
- Go markers: !`test -f go.mod -o -f go.work && echo present || echo missing`
- Lean markers: !`test -f lakefile.toml -o -f lakefile.lean -o -f lean-toolchain && echo present || echo missing`
- Luau/Lua markers: !`test -f default.project.json -o -f wally.toml -o -f pesde.toml -o -f .luaurc -o -f .luarc.json -o -f selene.toml -o -f stylua.toml && echo present || echo missing`
- Formal trace: !`test -f formal/trace.yaml && echo present || echo missing`

Check the values above before spawning anything. STOP and tell the user when:

1. Agent teams flag is not `1` — without agent teams, `Agent()` calls spawn background subagents (Claude Code 2.1.232+ default), teammates never form, and every WAIT step below stalls
2. Session kind starts with `sdk` (`claude -p` reports `sdk-cli`) — a non-interactive session, where agent teams never form: a named spawn runs as an ordinary subagent and cannot reach `team-lead`
3. Current branch is `main`/`master` — create a feature branch first
4. Uncommitted changes is not `0` — the working tree must be clean (a `task-loop` resume may carry `progress.json` and the `in_progress` task's files: list them to the user and continue)
5. Cargo.toml, tsconfig.json, package.json, the Python markers, the Go markers, the Luau/Lua markers, and the Lean markers are all `missing` — no supported stack (monorepo with manifests only in subdirectories: ask the user which stack to pass)

**Stack**: derive `{stack}` from the markers — `Cargo.toml` → `rust`; `tsconfig.json` or `package.json` → `typescript`; Python markers → `python`; Go markers → `go`; Luau/Lua markers → `luau`; Lean markers → `lean`; several → all of them, comma-separated (`rust,typescript`; a PyO3/maturin project is `rust,python`; a roblox-ts project is `typescript,luau`). Narrow it when the task clearly touches one language only. State it next to the detected chain in Step 0; every spawn prompt carries it (see the Spawn Template), so teammates skip their own detection.

Agent teams never form in non-interactive sessions (`claude -p`, SDK): a named spawn there runs as an ordinary subagent. Do not run this skill headless. The session kind comes from an undocumented variable, so any other value, `unknown` included, does not prove the session is interactive.

> For complex features that need a written spec before any code: pick the `spec-driven` chain in Step 0 — team-develop runs the SDD pipeline end-to-end (architect → critic → sdd-orchestrator → reviewer → follow-up issue) and produces a versioned spec under `specs/{feature-slug}/`. Run `/dev-agents:sdd` standalone only when you want SDD outside of a team. Existing spec sources, in order: a committed package under `specs/`, a `## Specification` section in the issue body (continuous-improvement findings), a local draft under `.local/specs/` (gitignored, this machine only). In `new-feature`, Step 3 passes the matching one to every agent; in the reduced chains an issue-body spec reaches every agent with the task text.

## Step 0: Classify Task

Before any team setup, classify the task from `$ARGUMENTS` and confirm with the user. The full pipeline (Steps 1–10) is wasteful for bug fixes, refactors, and security work — pick the right chain up front.

| Signal in task text | Type | Pipeline |
|---|---|---|
| "fix", "bug", "broken", "panic", "regression", crash, stack trace, file:line reference | `bug-fix` | [chain-bug-fix.md](references/chain-bug-fix.md) |
| "refactor", "rename", "extract", "restructure", "cleanup", "move module" (behavior preserved) | `refactoring` | [chain-refactoring.md](references/chain-refactoring.md) |
| "vulnerability", "CVE", "RUSTSEC", "GHSA", "npm audit", "audit", "unsafe review", credential leak, "post-quantum", "PQC gap" | `security` | [chain-security.md](references/chain-security.md) |
| "docs", "README", "mdBook", "doc comment", "rustdoc", "TSDoc", "user guide", "API reference" | `docs` | [chain-docs.md](references/chain-docs.md) |
| "bump", "update dependency", "cargo update", "npm update", "pnpm update", "wally install", "pesde update", "upgrade {package}", lockfile changes | `dependency` | [chain-dependency.md](references/chain-dependency.md) |
| "optimize", "speed up", "reduce allocations", "profile", "benchmark", "hot path", latency/throughput numbers | `performance` | [chain-performance.md](references/chain-performance.md) |
| "CI", "GitHub Actions", "workflow", "justfile", "clippy.toml", "rustfmt.toml", `.cargo/config.toml`, `eslint.config.*`, `tsconfig.json`, `biome.json`, `selene.toml`, `stylua.toml`, `rokit.toml` | `ci-cd` | [chain-ci-cd.md](references/chain-ci-cd.md) |
| "implement", "add", "build", "design", new module/crate/package, greenfield | `new-feature` | Full pipeline (Steps 1–10 below) |
| "implement the tasks of", "task by task", "one task per session", a `tasks.md` or `specs/{slug}/` path to implement | `task-loop` | [Workflow: Task Loop](#workflow-task-loop) |
| "spec", "specification", "design doc", "RFC", "proposal", "BRD", "SRS", "NFR", "blueprint", "feasibility", "design only", "spec only", "research before implementing", "deep design", "draft a spec", "produce a spec" | `spec-driven` | [chain-spec-driven.md](references/chain-spec-driven.md) |
| Task already lists concrete required changes (file paths, exact edits) | reduce one level | Skip the lead agent (architect/debugger/security/perf) — start from developer in the matching chain |
| Ambiguous / multiple signals | see rules below | — |

State the detected type and matching chain, then **wait for confirmation** before spawning anything. Ask with the `AskUserQuestion` tool, the detected chain first:

```
Detected: bug-fix — task mentions "fix panic in parser at src/parse.rs:142".
Stack: rust (Cargo.toml present).
Pipeline: debugger → developer → tester → reviewer → commit.

AskUserQuestion(questions: [{header: "Chain", question: "Which chain should the team run?", multiSelect: false, options: [
  {label: "bug-fix (Recommended)", description: "debugger → developer → tester → reviewer"},
  {label: "refactoring", description: "Runner-up signal: \"restructure\" in the task"},
  {label: "new-feature", description: "Full pipeline, Steps 1–10"}]}])
```

Offer the detected chain, the runner-up from the [Mixed-Signal Rule](#mixed-signal-rule) when there is one, and `new-feature` unless it is already listed — at most four options. The automatic `Other` answer takes any other chain name from the table. Where `AskUserQuestion` is unavailable (headless runs), ask in text and wait for the answer.

Do NOT skip this step. Do NOT default silently to the full pipeline.

### Mixed-Signal Rule

When the task hits multiple rows of the table:

1. **Identify the goal verb** — the verb that names the *outcome*, not the means. "Refactor parser to fix panic" → goal is `fix` (bug-fix) — refactor is the technique. "Update tokio to patch RUSTSEC-2026-NNNN" → goal is patching the advisory (security), bump is the means.
2. **If two rows tie on goal verb**, pick the heavier chain — heavier here means "more validators". Order (light → heavy): `docs` < `ci-cd` < `dependency` < `bug-fix` < `refactoring` < `performance` < `security` < `new-feature`.
3. **`task-loop` sits outside this order** too: pick it only when the task names an approved spec or `tasks.md` to implement task by task.
4. **`spec-driven` sits outside this order** — it is the explicit "design first, ship spec, defer code" mode. Pick it only when the user explicitly asks for a spec/RFC/design doc, or when the scope is large enough that the architect alone cannot commit to an implementable plan in one pass. If `spec-driven` and `new-feature` both fit, ask the user — the choice is "do we want a spec now and code later, or one combined PR?".
5. **If still ambiguous**, ask the user — the candidate chains as `AskUserQuestion` options, as above.

### Escalation Rule

If during execution an agent reports a problem that breaks the assumptions of the chosen chain — e.g. the debugger in a bug-fix finds the root cause is an architectural defect, the developer in a refactoring breaks behavior in a way that needs design rethink, the perf engineer finds the hot path requires structural changes, or the architect in a `new-feature` cannot collapse the design into one implementable plan and asks for more upstream thinking — the lead **stops the chain** and:

1. Sends `shutdown_request` to all idle agents. Names of shut-down agents are not reused: the re-spawned chain follows the suffix rule of the `team-lead` protocol (Naming and Isolation).
2. Summarizes the finding to the user.
3. Proposes upgrade to a heavier or different chain (most commonly `new-feature`, `refactoring`, or `spec-driven` when the scope outgrows a single implementation pass) and waits for confirmation before re-spawning.

The reverse downgrade is also valid: if the `spec-driven` sdd-orchestrator agent reports that the scope is small enough to implement directly, the lead pauses the chain and proposes downgrading to `new-feature` (skip spec, go straight to code). Do not silently morph the chain mid-flight — the user must approve the scope change either way.

### No-Change Outcome

A `no_change_needed` handoff (the architect or the debugger found that the request is already satisfied or behaves as intended; the `## Evidence` section holds the reproduction attempt or the code that already satisfies it) stops the chain. The lead sends `shutdown_request` to every idle agent, reports the evidence to the user, and creates no branch work, commit, or PR. In `bug-fix`, `refactoring`, `new-feature`, and `spec-driven` this applies to the first handoff of the chain; a developer or validator never returns it.

### Formal Verification (conditional)

When `Formal trace` above is `present`, read [references/formal.md](references/formal.md) before Step 2; read it as soon as `{spec}` (Step 3) or the spec-driven `specify` output tags a requirement `**Formal**:`. It adds the formalize, statement-approval, and proof-gate steps to the chosen chain. Otherwise ignore it.

## Step 1: Load the Lead Protocol

Call `Skill(skill: "dev-agents:team-lead")` and follow it: tool loading and the message-based fallback, the spawn template, teammate outcomes, naming, isolation, and shutdown. Do not spawn anything before it is loaded (without the `Skill` tool, Read `${CLAUDE_PLUGIN_ROOT}/skills/team-lead/SKILL.md`).

## Step 2: Task Setup

Create all tasks upfront by name (the `team-lead` name → ID rule) and set dependencies (message-based fallback: skip the TaskCreate/TaskUpdate calls; the table stays your execution order):

| Task | Owner | Description |
|------|-------|-------------|
| plan | architect | Architecture design |
| critique | critic | **Adversarial critique of architecture (MANDATORY)** |
| approve-plan | team-lead | User approval of the plan (Step 4.5; skipped when the task lists exact changes) |
| acceptance-tests | tester | Failing acceptance tests from the criteria and contracts (Step 4.6) |
| verify-contract | live-tester | Verification contract (Step 4.6; only when the project has a runnable surface) |
| implement | developer | Implementation |
| validate-tests | tester | Test coverage |
| validate-live | live-tester | Run the verification contract against the built artifact (Step 6; only with `verify-contract`) |
| validate-perf | perf | Performance analysis |
| validate-security | security | Security audit |
| validate-critique | impl-critic | **Adversarial critique of implementation (MANDATORY)** |
| review | reviewer | Code review |
| fix-issues | developer | Fix all review issues |
| re-review | reviewer | Verify fixes |
| sync-spec | sdd-orchestrator | Write approved Deviations into the spec, mark completed tasks (Step 8.5; only with a committed `specs/` `{spec}`) |
| commit | team-lead | Commit and PR |

```
TaskUpdate(taskId: "critique",          addBlockedBy: ["plan"])
TaskUpdate(taskId: "approve-plan",      addBlockedBy: ["critique"])
TaskUpdate(taskId: "acceptance-tests",  addBlockedBy: ["approve-plan"])
TaskUpdate(taskId: "verify-contract",   addBlockedBy: ["approve-plan"])
TaskUpdate(taskId: "implement",         addBlockedBy: ["acceptance-tests"])
TaskUpdate(taskId: "validate-tests",    addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-perf",     addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-security", addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-critique", addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-live",     addBlockedBy: ["implement", "verify-contract"])
TaskUpdate(taskId: "review",            addBlockedBy: ["validate-tests","validate-perf","validate-security","validate-critique","validate-live"])
TaskUpdate(taskId: "fix-issues",        addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",         addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "sync-spec",         addBlockedBy: ["re-review"])
TaskUpdate(taskId: "commit",            addBlockedBy: ["re-review", "sync-spec"])
```

Create `approve-plan`, `acceptance-tests`, `verify-contract`, `validate-live`, and `sync-spec` only when their step applies, and leave deleted tasks out of every `addBlockedBy` list. A deleted task's dependents inherit its blockers: when `approve-plan` is skipped, `acceptance-tests` and `verify-contract` are blocked by `critique`.

## Spawn Template

Every spawn prompt starts with the `team-lead` spawn template (`{template}` below), filled for this run:

- **Teammates**: the names the chosen chain spawns (new-feature: `architect, critic, developer, tester, impl-critic, reviewer`, plus `perf` and `security` when Step 6 risk routing spawns them, plus `live-tester` when Step 4.6 creates `verify-contract`). Once the tracks are known (given in the task, or decided in Step 5), the line lists `developer-a, developer-b, ...` instead of `developer`. `sdd-orchestrator` joins the line when Step 8.5 applies; a re-spawned track developer takes the suffix on its full name (`developer-a-2`, see the `team-lead` protocol)
- **Peers**: `developer → architect: approval request for an addition beyond the plan; the architect answers, and anything that widens the scope goes to the lead`. Chains without an architect: `none — report to the lead only`. Issue numbers for filed markers, review findings, and scope decisions always travel through the lead
- **Code ownership** by chain: `only developer edits source` (new-feature, bug-fix, refactoring, security, dependency, performance; a parallel developer edits only its own track's files, and dependency manifests and lockfiles belong to the one track the lead names, see Step 5); `only writer edits docs and doc comments` (docs); `only cicd edits workflows and tooling config` (ci-cd); spec-driven has its own line in its workflow; in Step 8.5, `sdd-orchestrator` edits only the files of the spec package

**Fix routing**: a message to "the developer" (scope gate, Step 6.5, Step 8) goes to the developer that owns the file in question: `developer` in a single-developer run, `developer-{track}` by file ownership in a parallel run (a finding that spans tracks goes to each owner). In chains whose owner is `writer`, `cicd`, or `sdd-orchestrator`, the same rule routes to that agent.

On every handoff with `follow_ups` above 0, add its path to the follow-up list for Step 7. Parallel developers stay apart through module ownership; validators are report-only. The prompt rules always apply; the plugin's hooks back read-only roles, protected tests, and lead-only commits best-effort where the payload identifies the role (see the README Hooks section).

**Spawn form**: every spawn uses the `team-lead` form. The shorthand `Agent(<agent>, "<task>")` in the reduced chains means `Agent(subagent_type: "dev-agents:<agent>", name: "<name>", description: ..., prompt: "{template}\n\n<task>\n\nParents:\n{parents}")`, with the name from this table, which is also the Owner column of each chain:

| Agent | Teammate name |
|---|---|
| `architect`, `debugger`, `sdd-orchestrator` | same as the agent |
| `developer` | `developer`; `developer-a`, `developer-b`, ... for parallel tracks |
| `critic` | `critic` on a plan, `impl-critic` on an implementation |
| `testing-engineer` | `tester` |
| `performance-engineer` | `perf` |
| `security-maintenance` | `security` |
| `code-reviewer` | `reviewer` |
| `tech-writer` | `writer` |
| `cicd-devops` | `cicd` |

## Step 2.5: Clarify (new-feature and spec-driven)

Before spawning the architect, scan the task text and `{spec}` for gaps in six categories: scope boundaries, data and state, error behaviour, NFR targets, integrations, acceptance. Rank the gaps by impact × uncertainty and ask at most four in one `AskUserQuestion` call, each a multiple-choice question with a recommended option. Skip the step when no gap ranks high or the task lists exact changes. Pass the answers to the architect in a `Clarifications:` line (in spec-driven also to `sdd-orchestrator`, which writes them into the spec); when `{spec}` already exists, the architect records them in the plan as spec updates.

## Step 3: Architect

Before spawning, look for a spec that matches the task in the sources listed at the top (an issue that names `specs/{slug}/` points to it). Found → it is `{spec}`: a path, or `issue #N body`. The architect designs within it, and `{spec}` goes into every later `Requirement source:` line and developer prompt. Not found → omit the Spec line.

```
Agent(subagent_type: "dev-agents:architect", name: "architect",
  prompt: "{template}\n\nDesign architecture for: {feature-description}\n\nSpec: {spec}\n\nClarifications: {answers from Step 2.5, or none}")
TaskUpdate(taskId: "plan", owner: "architect", status: "in_progress")
```

WAIT for the architect's Handoff block. A `no_change_needed` status ends the chain (No-Change Outcome). Otherwise `TaskUpdate(taskId: "plan", status: "completed")`.

## Step 4: Critic (MANDATORY)

```
Agent(subagent_type: "dev-agents:critic", name: "critic",
  prompt: "{template}\n\nCritique the architecture, including plan scope against the request (dimension 9), and assess the Follow-ups entries in the handoffs. Report findings — do NOT write code.\n\nRequirement source: {feature-description, issue numbers, spec path}\n\nParents:\n{parents}")
TaskUpdate(taskId: "critique", owner: "critic", status: "in_progress")
```

WAIT for critic. First settle scope: every item marked `needs user approval` in the architect's Scope section or flagged `obtain user approval` in the critic's Scope Ledger goes to the user through `AskUserQuestion` (keep or drop, one question per item, up to four per call). Then check `verdict` in the critic's Handoff block:
- `critical` or `significant` → `SendMessage(to: "architect", ...)` with the critic handoff and the user's scope decisions for redesign (resume, do not re-spawn), then `SendMessage(to: "critic", ...)` to re-run the critique. At most 3 critique rounds (a round = redesign + re-run): when the third still returns `critical` or `significant`, ask the user with `AskUserQuestion` — continue for another round, accept the plan as is, or stop
- `approved` or `minor` → send the user's scope decisions, if any, to the architect to record in the plan (dropped items leave it), then proceed to Step 4.5

**Evidence check** (here, in Step 6 for the impl-critic, and in Step 8 for the reviewer): before relaying a CRITICAL or SIGNIFICANT correctness finding about existing code, check its `evidence` field. Re-run the stated command or reproducer and compare the output with the claim. A finding with no evidence, or one that does not reproduce, goes back to its author once (`SendMessage`) to supply evidence or withdraw it; if it still lacks evidence it becomes a Question for Authors. Findings about a plan or design (scope, architecture fit, plan conformance) keep reference evidence and need no run.

## Step 4.5: Plan Approval (new-feature)

After the critic gate passes and scope is settled, show the user a one-screen summary of the plan with `AskUserQuestion`: goal, approach, files, contracts, out of scope, risks, and the architect's size estimate. Options: `approve (Recommended)`, `adjust` (the answer goes to the architect for redesign and counts as a critique round: re-run the critic), `stop`. Skip the step when the task already lists the exact changes. `TaskUpdate(taskId: "approve-plan", status: "completed")` after approval.

**Size.** The architect's estimate uses the size classes and points of [triage-and-solve](../triage-and-solve/SKILL.md) (step 5, "Map the estimate to a size class"). In a run started directly (not one that carries a triage estimate from `solve-issue`), an estimate above the 4-point review budget makes the lead propose splitting the work along the plan's tasks into stacked PRs, as an extra option in the same question.

## Step 4.6: Acceptance Tests and Verification Contract (new-feature, and any developer chain started with `{spec}`)

Runs after Step 4.5 and before any developer starts (in a reduced chain started with `{spec}`, right after its lead step, or before the developer when it has none). Spawn the tester, and in parallel the live-tester when the project has a runnable surface.

**Acceptance tests (`acceptance-tests`).** A separate tester agent turns the acceptance criteria (spec or task) and the plan's Contracts into failing tests, in dedicated test files the developer never edits after this step (the profile's `testing.md` names them and the stub idiom). It lists every test with its expected failure reason in its handoff.

```
Agent(subagent_type: "dev-agents:testing-engineer", name: "tester",
  prompt: "{template}\n\nTests-first mode: write failing acceptance tests from the acceptance criteria and the plan's Contracts. Dedicated test files only, no in-module tests. Tests target the API as the plan declares it, even though it does not exist yet. Holdout: write 20-30% of the tests (at least one for each criterion that has several cases) under .local/holdout/, mirroring their tree paths, and list them separately in your handoff. Do NOT edit source.\n\nRequirement source: {feature-description, issue numbers, spec path}\nParents:\n{parents}")
```

Spawn it with the ownership line `Code ownership: tester creates and edits only the acceptance test files it lists; developers edit source. Only team-lead commits.` WAIT for its handoff. A criterion the tester cannot express as a test (no testable behaviour) is reported in the handoff and goes to the user through `AskUserQuestion`.

**Stubs.** When the tests target a new public API, they cannot compile or type-check yet. Decide the tracks first (Step 5), then resume or spawn the developer that owns the stub files (the track owner in a parallel run) with a stub-only task: add empty signature stubs for every item the tests use, in non-test source files (`todo!()`, `throw new Error("not implemented")`, or the profile's equivalent from `testing.md`), with no behaviour. Then `SendMessage` the tester to run each test and confirm it compiles and fails for its listed reason (the stub, not a typo or an unrelated error), fixing its tests where not. Skip this paragraph when the tests need no new API.

The lead then commits the test files and the stubs as one separate commit and writes the marker `.local/protected-tests` in the working tree: one path per line, relative to the repository root, dedicated test files only (stubs are not listed: the developer replaces them in Step 5). While the marker exists, the plugin's hook denies Edit, Write, and NotebookEdit on a listed path to every caller, best-effort (see the README Hooks section); the prompt rule applies in every case. Delete the marker when the chain ends (commit, stop, or escalation). Every developer prompt names the protected files and says: a test that contradicts the spec is reported with `status: blocked`, never edited. To unprotect a test the user accepts as wrong, the lead removes its line, the resumed tester fixes the test, the lead commits it, and then re-adds the line.

The acceptance-test commit is local only: it must pass format and lint, and each test must fail for its listed reason. It is never pushed red; Step 9 pushes the branch only after the full check suite passes on the final diff. This is the one exception to "full check suite before every commit".

**Holdout tests.** The tests under `.local/holdout/` are neither committed nor listed in the marker here, and no developer prompt names them: the plugin's hook denies the developer role Read, Grep, and Glob inside that directory and Bash commands that name it, best-effort (rule 5). After the developer's handoff and before Step 6, the lead copies them to their tree paths and runs them. On a failure, remove the copies again and send the owning developer a finding that names the acceptance criterion and the observed behaviour, never the test body or input; a fix round follows the Step 8 shape and counts toward its 3-round cap. Once they pass, they stay in the tree, join `.local/protected-tests`, and are committed with the implementation; delete `.local/holdout/` when the chain ends.

**Verification contract (`verify-contract`).** When the project has a runnable surface (CLI, server, web app, Roblox through Open Cloud probes), spawn the live-tester (`name: "live-tester"`) to write a verification contract from the acceptance criteria: scenarios with commands or steps and a pass criterion each, stored under `.local/testing/contracts/`. Skip for libraries without a runnable surface. Step 6 runs the contract as `validate-live`.

## Step 5: Developer(s)

Analyze the architect's plan (and `{spec}` from Step 3, if any): **can implementation be split into independent subtasks?**

Subtasks are independent when ALL hold: separate modules/crates/packages, no shared mutable state, no cross-task type dependencies, can be tested in isolation.

**Tracks given in the task** (from `/dev-agents:solve-issue` for a group of issues) are the independent subtasks in every chain that has a developer step, not only this one — one developer per track (`developer-a`, `developer-b`, ...), implementing its issues in the listed order. Each track gets its file ownership from the architect's plan, or from the debugger's diagnosis in chains without an architect; when the plan shows two tracks editing the same file or depending on each other's types, merge them into one track instead of letting their developers collide. The changelog and the version field of the version manifests stay with the team lead, edited after all tracks finish and before Step 6, so the validators and the reviewer see them. For `Cargo.toml` and `package.json` the lead changes only the version field, never the dependency sections; when no track owns the lockfile, the lead regenerates it in the same edit (`cargo update -w --offline`, `npm install --package-lock-only`), and when a track owns it, the lead asks that track's developer to regenerate it. Dependency manifests and lockfiles belong to exactly one named track (the one whose issues need the dependency, or the first track when several do): its developer adds every dependency the plan lists for any track, and the lead names that track in every spawn prompt. A developer of another track that needs a dependency reports it to the lead, who forwards it to the owning developer.

**Independent** — spawn one developer per subtask:

```
TaskCreate(subject: "implement-{a}", description: "Implement {a}")
TaskCreate(subject: "implement-{b}", description: "Implement {b}")
TaskUpdate(taskId: "implement-{a}", addBlockedBy: ["acceptance-tests"])
TaskUpdate(taskId: "implement-{b}", addBlockedBy: ["acceptance-tests"])
// delete the base task: TaskUpdate(taskId: "implement", status: "deleted")
// update validate-* to block on all implement-* tasks (validate-live also keeps verify-contract)

Agent(subagent_type: "dev-agents:developer", name: "developer-a",
  prompt: "{template}\n\nImplement only: {a description}. Do NOT touch modules owned by parallel developers. Other developers share this working tree: hand off on the quick check set, the lead runs the full suite.\n\nSpec: {spec}\n\nProtected tests: {paths from .local/protected-tests, or omit the line} — never edit them.\n\nParents:\n{parents}")
Agent(subagent_type: "dev-agents:developer", name: "developer-b",
  prompt: "{template}\n\nImplement only: {b description}. Do NOT touch modules owned by parallel developers. Other developers share this working tree: hand off on the quick check set, the lead runs the full suite.\n\nSpec: {spec}\n\nProtected tests: {paths from .local/protected-tests, or omit the line} — never edit them.\n\nParents:\n{parents}")
```

WAIT for ALL parallel developers before validation: their handoffs are the parents of every validator.

A developer already spawned for the Step 4.6 stubs is resumed with `SendMessage` (same task text, plus the protected files) instead of spawned a second time.

**Dependent** — single developer in sequence:

```
Agent(subagent_type: "dev-agents:developer", name: "developer",
  prompt: "{template}\n\nImplement based on architect's plan.\n\nSpec: {spec}\n\nProtected tests: {paths from .local/protected-tests, or omit the line} — never edit them.\n\nParents:\n{parents}")
TaskUpdate(taskId: "implement", owner: "developer", status: "in_progress")
```

WAIT for developer's handoff.

## Step 5.5: Baseline Checks

Validators and the reviewer reuse one full-suite result instead of each running their own. After the last developer handoff, the holdout tests of Step 4.6, and your changelog and version edits, and before Step 6, run every check of the full check suite on the working tree through the check records of the `agent-handoff` skill, one call per check:

```bash
"${CLAUDE_PLUGIN_ROOT}/skills/agent-handoff/scripts/check-run.sh" .local/handoff/{run-id} '<command>'
```

The commands are the project's CI-matching ones, otherwise the **Full check suite** line of `${CLAUDE_PLUGIN_ROOT}/skills/stack/references/{profile}/toolchain.md`, for each profile in `{stack}`. After a single developer whose code nobody changed since, every check answers `REUSED` at once; add `--ignore '*.md'` when only the changelog changed and the check does not read Markdown. After parallel tracks this is the first full run: their developers hand off on the quick check set.

A failure goes to the developer that owns the failing code (Fix routing) with the command and the log path; repeat the step after its handoff. After 3 failed attempts, ask the user. Do not start Step 6 on a red baseline, and do not edit the working tree while validators run: every edit invalidates the records.

Repeat this step after every fix round (Step 8), scope-gate removal, and Step 6.5 fix, before the next agent checks the code. It applies to every chain with a developer step.

## Step 6: Parallel Validation (spawn all simultaneously)

**Risk routing.** `tester` and `impl-critic` always run. Decide `perf` and `security` from `git diff --name-only` against the base, the plan, and the task:

- `perf` runs when the diff touches code with benchmarks or code the plan or task marks as a hot path, or the task states a performance target.
- `security` runs when the diff touches input parsing or deserialization, authentication or authorization, unsafe or escape-hatch code, cryptography, process, file-system, or network boundaries, or a dependency manifest or lockfile.

When in doubt, spawn. For a skipped validator, delete its `validate-*` task and give the reviewer one line saying why it was skipped. The reviewer's dependency audit (its check suite) runs either way.

```
Agent(subagent_type: "dev-agents:testing-engineer",     name: "tester",
  prompt: "{template}\n\nValidate test coverage. Report findings — do NOT edit source.\nParents:\n{parents}")
// the tester and live-tester from Step 4.6 are still alive: resume them with SendMessage instead of spawning a second one
Agent(subagent_type: "dev-agents:performance-engineer", name: "perf",
  prompt: "{template}\n\nAnalyze performance. Report findings — do NOT edit source.\nParents:\n{parents}")
Agent(subagent_type: "dev-agents:security-maintenance", name: "security",
  prompt: "{template}\n\nSecurity audit. Report findings — do NOT edit source.\nParents:\n{parents}")
Agent(subagent_type: "dev-agents:critic",               name: "impl-critic",
  prompt: "{template}\n\nCritique implementation: logical gaps, missing edge cases, and diff scope against the plan (dimension 9), and assess the Follow-ups entries in the handoffs. Report only — do NOT write code.\nRequirement source: {feature-description, issue numbers, spec path}\nFirst pass: review the diff against the requirement source only, and write your findings down before reading any handoff.\nSecond pass: read the handoffs only to filter your findings against scope and recorded deviations. Follow-ups to assess: {handoff paths with follow_ups > 0, or none}\nParents:\n{parents}")
Agent(subagent_type: "dev-agents:live-tester", name: "live-tester",   // only when verify-contract exists
  prompt: "{template}\n\nRun your verification contract under .local/testing/contracts/ against the built artifact in the working tree (do not switch branches). Report the result per criterion — do NOT edit source.\nParents:\n{parents}")
```

WAIT for ALL validator handoff messages (one per spawned validator). A failed contract criterion blocks review: send it to the owning developer like a review finding. Apply the Evidence check (Step 4) to the impl-critic handoff before the scope gate.

**Follow-up assessment.** The other validators ran in parallel with the impl-critic, so it has not seen their follow-ups: when any validator handoff has `follow_ups` above 0, `SendMessage(to: "impl-critic", ...)` with those paths for Follow-up Assessment and WAIT for its updated handoff.

**Scope gate.** Read the impl-critic's Scope Ledger. Route each entry before review: `obtain user approval` → `AskUserQuestion` (keep or remove); `obtain architect approval` → `SendMessage(to: "architect", ...)` for a decision; in a chain without an architect, take the item to the user through `AskUserQuestion` instead. Then send each owning developer (Fix routing) one message: remove every `remove` entry and every rejected item, and record every approved item under **Deviations** with its approver. WAIT for the developer's handoff. Skip the gate when the ledger says `No untraced items`.

## Step 6.5: Correctness Gate (lead-side, when available)

If the bundled `code-review` skill is listed in this session, run it yourself before spawning the reviewer. With no target it reviews the branch against the default branch, uncommitted work included, and reports only correctness bugs and CLAUDE.md violations, so `code-reviewer` can focus on idiomatic, language-specific review:

```
Skill(skill: "code-review", args: "high")
```

The skill picks its own mode. Usually it forks into a background subagent: WAIT for its task notification. When the `ReportFindings` tool is available (desktop app) it runs inline in your context and reports the findings in the same turn; pass `args: "medium"` there to keep the lead's context lean. Either way, route each finding by its label. Send the Important ones to the developer with `SendMessage` (same shape as Step 8) and WAIT for the fix handoff before Step 7. Pre-existing and Nit findings open no round: list them in the reviewer's Step 7 prompt next to the follow-up list, and its Filing path triages them. Never run this inside a teammate: teammates cannot start background work.

## Step 7: Code Review

```
Agent(subagent_type: "dev-agents:code-reviewer", name: "reviewer",
  prompt: "{template}\n\nReview implementation. Triage every follow-up and every new TODO/FIXME/HACK/XXX marker in the diff, and file the issues (your Follow-up Sources and Filing sections).\n\nRequirement source: {feature-description, issue numbers, spec path}\nFirst pass: review the diff against the requirement source only, and write your findings down before reading any handoff.\nSecond pass: read the handoffs only to filter your findings against scope and recorded deviations.\n\nFollow-ups to triage: {handoff paths with follow_ups > 0, or none}\nCritic follow-up assessments: {critic and impl-critic handoff paths}\nAlready reported (check that the fix holds; do not report again): impl-critic gaps and Step 6.5 findings, with their Dispositions in {developer handoff paths}\n\nParents:\n{parents}")
```

WAIT for reviewer's handoff. Apply the Evidence check (Step 4) to its CRITICAL and IMPORTANT correctness findings before Step 8. Security items the reviewer reports for the private advisory process go to the user; never open a public issue for them.

## Step 8: Fix-Review Cycle

Check `verdict` in the reviewer's Handoff block (no file read needed):

CRITICAL and IMPORTANT findings block approval. A SUGGESTION or NITPICK outside the change (code the diff did not touch, or a concern the task does not cover) never reaches the developer: the reviewer files it through its Filing path and it opens no round. An in-scope SUGGESTION is fixed, or declined with a one-line reason under `Declined Suggestions` in the developer handoff, and the reviewer accepts a reasoned decline. An in-scope NITPICK never opens a fix round: the formatter and linter fix it, and one they cannot fix (naming) rides along with a fix round when one happens, otherwise the reviewer files it as a follow-up issue.

If `verdict: changes_requested`, send each finding to the developer that owns its file (Fix routing):

```
SendMessage(to: "developer", summary: "Fix review issues",
  message: "Fix every CRITICAL and IMPORTANT issue from review. For each in-scope SUGGESTION, fix it or decline it with a one-line reason under Declined Suggestions in your handoff. Run the formatter and linter for NITPICKs; fix the rest only if listed here. Fix each bug class at every location the finding lists. Record a Disposition for every finding.{rethink}\n\nParents:\n{reviewer handoff path}\nIssue numbers for markers the reviewer filed: {list, rewrite each marker as TODO(#N)}")
```

`{rethink}` is empty in round 1. From round 2 on, when the reviewer reports again a bug class it reported in an earlier round, it is: ` Bug class {class} came back after a fix: before patching, reconsider the approach, record the alternative under Approach Rethink, and implement the better design.`

WAIT for the developer's new handoff and repeat the Baseline Checks (Step 5.5). When the fix diff changes logic (not only names, comments, or formatting), `SendMessage` the fix diff to `impl-critic` and `tester` (where the chain has them) to re-check it, and to `live-tester` when it ran in Step 6, and WAIT for all of them. Apply the Evidence check (Step 4) to what they report. Run the Scope gate (Step 6) again on every new Scope Ledger entry from the impl-critic re-check, and settle each before the reviewer re-review. Then pass to the reviewer:

```
SendMessage(to: "reviewer", summary: "Re-review after fixes",
  message: "Re-review after fixes. Check only your previous findings and the fix diff; report no new SUGGESTION or NITPICK on code the fix did not change. Accept a reasoned decline of a SUGGESTION and list it under Declined Suggestions; file every NITPICK the fix left unresolved as a follow-up issue.\n\nParents:\n{developer handoff path, and the re-check handoffs of this round}")
```

WAIT for the reviewer. Repeat until `verdict: approved`, at most 3 rounds (a round = fix + re-review). When the third re-review still returns `changes_requested`, ask the user with `AskUserQuestion` — continue for another round, accept the current state, or stop.

## Step 8.5: Spec Sync (when `{spec}` is a committed `specs/` package)

After the reviewer approves and before Step 9, spawn `sdd-orchestrator` (`name: "sdd-orchestrator"`; spec-driven runs reuse theirs) with the Deviations of every developer handoff, the approved Scope Ledger entries, and the completed tasks. It follows the delta model of the `sdd` skill (Delta Model): it writes the approved Deviations into the spec package as a delta, merges the delta into the capability spec, archives it, and marks the completed tasks in `tasks.md`. It edits only files under the spec package and reports in a handoff. Its prompt says the task is a spec sync only, so it loads neither the BRD nor the knowledge-base skill. `TaskUpdate(taskId: "sync-spec", status: "completed")`. Skip the step when `{spec}` is an issue body or a `.local/specs/` draft.

## Step 9: Commit and PR

Only after reviewer approves and Step 8.5 is done. Delete `.local/protected-tests` if it still exists; the commit includes the spec files Step 8.5 changed. When the approved handoff lists NITPICKs the formatter fixes, have the developer run the profile's formatter and linter first, with no re-review. Read `.claude/rules/commits-and-issues.md` if it exists.

Claude Code tells you to run the project `verify` skill before committing. The check records of the final diff (plus `live-tester`, if it ran on it) cover it: repeat the Baseline Checks (Step 5.5) right before the commit. Unchanged code answers `REUSED`, and a formatter pass, a spec sync, or a rebase since the review runs again exactly what it invalidated. The commit itself does not change the tree id, so the push needs no new run.

```bash
git add <explicit paths>   # never `git add -p`: interactive
git commit -m "$(cat <<'EOF'
type(scope): description

Body if needed.
EOF
)"
git push -u origin {branch}
gh pr create --title "..." --body "..."
```

When the task came from GitHub issues, the PR body closes each one with its own `Closes #{number}` line.

The PR body ends with a `Token usage` line: the total row of the `team-lead` protocol's usage table (Token Usage) at the time of the PR, or `not recorded` when the run has no `usage.jsonl`.

The PR body lists every issue from the reviewer's Follow-up Issues section under a `Follow-up issues` heading (one per line, `#N — title`). After the PR exists, link each one back: `gh issue comment N --body "Found while working on #<PR>"`. Report the follow-up issue numbers to the user with the PR URL.

## Step 10: Shutdown

Per the `team-lead` protocol (Shutdown), shut down an agent once no later step will message it. These stay alive until the commit, because the scope gate, Step 6.5, the critique re-run, and the fix cycle address them: the architect (when the chain has one), every developer or chain owner (`writer`, `cicd`, `sdd-orchestrator`), `impl-critic`, `tester`, `live-tester` (when it ran), and `reviewer`. The plan `critic` also stays until the Step 4.5 approval, because its `adjust` option re-runs the critique. Shut down the rest after their handoff. After the commit, shut down everyone left.

## Handoff Parents

`{parents}` in a prompt is the `Parents:` list of the `team-lead` spawn form: one path per line, the latest handoff of each role the agent builds on directly. The agent reaches older handoffs through their `parent` ids, so the lead never passes the whole chain.

```
architect:            none (the task, issue, or spec)
critic:               architect
architect (redesign): critic
tester, live-tester:  architect, critic (Step 4.6)
developer(s):         architect, critic; plus tester when Step 4.6 ran
validators:           every developer handoff
reviewer:             every validator handoff
developer (fix):      reviewer
reviewer (re-review): developer, plus this round's re-check handoffs
sdd-orchestrator:     reviewer (Step 8.5)
```

Reduced chains apply the same rule: an agent's parents are the handoffs its step consumes. When parallel developers are used, wait for all of them before spawning any validator.

## Workflow Templates

Pick one based on Step 0 classification. Steps 2–10 above describe the **New Feature** chain. The reduced chains reuse the same team setup, spawn template, handoff protocol, follow-up routing (Step 7), fix-review cycle (Step 8), commit rules (Step 9), and shutdown (Step 10) — only the task graph and spawned agents differ. A reduced chain with a developer step runs the Step 3 `{spec}` lookup; when it finds a `{spec}`, the chain gains an `acceptance-tests` task (Step 4.6) between its lead step and `implement`.

**Mandatory critic gate**: every chain in which `developer` writes code (New Feature, Bug Fix, Refactoring, Security, Dependency Bump, Performance, Task Loop (per group)) MUST run an `impl-critic` (`critic`, report-only) on the validation step after the developer and before code review — adversarial critique of the implementation is never skipped. Chains with no `developer` phase (Documentation, CI/CD, Spec-Driven) are exempt because no implementation code is produced. Every `critic` and `impl-critic` spawn prompt, in every chain, carries a `Requirement source:` line (the task text, issue numbers, spec path) and asks for scope conformance (dimension 9) and an assessment of the Follow-ups entries in the handoffs it receives; the follow-up assessment and scope gate after the validators apply to every chain with an `impl-critic`. In chains without a critic the reviewer checks follow-ups itself.

**Reduced chains.** After Step 0 confirms a reduced chain, Read the chain file its Step 0 row links (`references/chain-<type>.md`) before Step 2: it holds that chain's task graph and spawns. Only that file is read; the other chains stay unloaded.

### Workflow: Task Loop

`lead (smoke test) → tester (acceptance tests) → developer-t{NNN} → lead (checks, commit, progress) → per group: (tester, impl-critic, reviewer)`. Implements an approved spec's `tasks.md` one task per fresh developer session, one commit per task, with a machine-readable `progress.json`. The loop, its resume rule, and the validator set are in [task-loop.md](references/task-loop.md): read it before spawning anything in this chain.
