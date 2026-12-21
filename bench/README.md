# bench: chain vs single-agent baseline

Measures whether the `team-develop` chain beats one `developer` agent on six tiny Rust and TypeScript tasks. It runs on demand through `claude -p` (never in CI: it costs money) and does not use `claude plugin eval`.

## Run

```bash
bench/run.sh --init                                                      # once, free: creates the config dir and its marker
CLAUDE_CONFIG_DIR=~/.cache/dev-agents-bench/claude-config claude auth login   # once
bench/selftest.sh       # free: proves the config-dir and spend guards
bench/run.sh --check    # free: the isolated config dir is pristine
bench/run.sh --probe --yes-spend    # about 3 USD max: checks the harness assumptions
bench/run.sh --yes-spend            # all tasks, both arms, 3 runs each, then the metrics table
bench/run.sh rust-bug --arm chain --yes-spend --plugin-dir /path/to/other/dev-agents   # base-vs-branch
```

Every paid invocation prints its worst-case spend and refuses to start without `--yes-spend`. `BENCH_MAX_USD` (default 15) caps each run and `BENCH_TOTAL_MAX_USD` (default 60) caps the whole invocation; the bench stops before the run that would cross it.

**Credentials (A3, unconfirmed).** `claude auth status` passes in a fresh config dir, so credentials are shared with, or inherited from, your normal login: a separate `auth login` is not proven to isolate billing. Do not rely on `--yes-spend` alone to know which account pays. `ANTHROPIC_*` variables are not forwarded to the run unless `BENCH_PASS_ANTHROPIC_ENV=1`; the probe prints the `apiKeySource` it observed.

Requirements: `claude` 2.1.354+, `jq`, `git`, `cargo`, and Node 22.18+ (TypeScript fixtures run with built-in type stripping, no dependencies). `cargo` resolves from the caller's `PATH`; `node` resolves to the real binary behind the caller's `PATH` (see Isolation); `run.sh` records `command -v cargo node git` in the results. Run the bench with no other Claude Code session open: self-check 3 cannot tell a concurrent session's agent-memory writes from a leak, so such a write marks the cell suspect (`score.sh` prints a `suspect:` line under it) instead of aborting the invocation, and `run.sh` warns at start.

## Arms

- **chain**: `/dev-agents:team-develop <task>` with `chain-preamble.md` appended to the system prompt (no questions, stop after the local commit, print an `OUTCOME:` line). The preamble also requires the lead to run every stage of the chain it chose (critic, tester, and reviewer included, never doing a stage's work itself) and to pass every spawned specialist one line: one command per Bash call, no pipes, `;`, `&&`, or `git -C`, and Read/Grep/Glob for reading and searching files. Budget: `BENCH_MAX_USD` (default 15).
- **single**: `--agent dev-agents:developer` with the `Agent` tool denied and the same task text. Budget: the chain arm's measured `total_cost_usd` (matched budget via `--max-budget-usd`; if the cap is not exact the probe reports it), raised to `BENCH_SINGLE_MIN_USD` (default 0.5) so that a very cheap chain run does not stop the single arm on its first turn. `run.sh` passes the developer's frontmatter `effort` via `--effort`, because `--agent` takes the model but not the effort from the agent definition.

Every arm gets its own fresh `mktemp -d` workspace scaffolded from `tasks/<task>/fixture/` with a repo-local git identity; arms never share a workspace. Workspaces stay in `$TMPDIR` for scoring; delete them with `rm -rf $(cat bench/results/*/run-*/*/workspace.path)`.

`--runs N` (default 3) repeats every task and arm N times, interleaved (run 1 of every task, then run 2), into `results/<time>/run-<n>/<task>-<arm>/`. One run per cell cannot separate a change from noise: in the Haiku baseline (#75) the chain arm of one task ranged from 0.075 to 0.342 USD.

## Isolation

- Throwaway `CLAUDE_CONFIG_DIR` (default `$BENCH_CONFIG_DIR` or `~/.cache/dev-agents-bench/claude-config`): the installed plugin, user settings, hooks, agents, and agent memory are not loaded. `syncClaudeAiSkills: false` keeps skills synced from a claude.ai account out. `--check` deletes sessions, teams, tasks, agent memory, and the `skills/synced` cache (and an empty `skills/`) inside it, so it only touches a directory that `--init` created (marker file `.dev-agents-bench`), and refuses `~/.claude` and the caller's `CLAUDE_CONFIG_DIR`. `HOME` is not overridden, so toolchains and git keep working. `CLAUDE_CODE_DISABLE_CLAUDE_MDS=1` and `--strict-mcp-config` are set. Environment passed to the run: everything inherited except a parent session's switches (`CLAUDECODE`, `CLAUDE_PID`, `CLAUDE_EFFORT`, `CLAUDE_CODE_{CHILD_SESSION,ENABLE_TODO_TOOLS,ENTRYPOINT,EXECPATH,EXPERIMENTAL_AGENT_TEAMS,MESSAGING_SOCKET,MESSAGING_TOKEN,SESSION_ATTENDED,SESSION_ID,SUBAGENT_EFFORT}`) and all `ANTHROPIC_*` variables (unless `BENCH_PASS_ANTHROPIC_ENV=1`). Provider and auth variables such as `CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX`, `CLAUDE_CODE_USE_FOUNDRY`, and `CLAUDE_CODE_OAUTH_TOKEN` pass through; `CLAUDE_CONFIG_DIR`, `CARGO_HOME`, and `CLAUDE_CODE_DISABLE_CLAUDE_MDS` are overridden.
- Containment (ASSUMPTION, confirmed only by `--probe`): `--settings` enables the Claude Code sandbox for Bash (`failIfUnavailable`, no network, `denyRead` for the repo, `~/.ssh`, `~/.aws`, `~/.gnupg`, `~/.claude`) and `blockReadsOutsideWorkingDirectories` for the Read tool. Because that setting made the sandbox deny `~/.rustup` and `~/.cargo/bin/cargo` ("operation not permitted"), `sandbox.filesystem.allowRead` re-allows cargo's bin dir, the rustup home (`RUSTUP_HOME` or `~/.rustup`), the node install root (the parent of the node bin dir), and npm's real package directory (npm is a symlink into a `node_modules` tree that may sit outside the node install, as with Homebrew). The probe checks that npm loads its modules inside the sandbox (it runs `npm --version`). The child's `PATH` is prefixed with that node bin dir (resolved from `process.execPath` at start), which bypasses version-manager shims such as mise that cannot scan their installs inside the sandbox. The plugin copy is added as a working dir so skills can read their references. The docs do not say that the sandbox keys apply under `-p`. The sandbox covers Bash only, so Read and Write stay limited by the permission mode, not the sandbox.
- The plugin under test is copied to a fresh temp directory per run, so no path in the session points into the repo. Hidden tests live in `tasks/<task>/hidden/` and are copied into a throwaway copy of the workspace only by `score.sh`.
- Checks: `--check` (config dir has no installed plugins (Claude Code's built-in ones are ignored), agents, skills, CLAUDE.md, hooks, or MCP servers; stale memory and sessions wiped); the init event must list only the plugin under test, built-in plugins, `dev-agents:*` agents, and no namespaced skills outside `dev-agents:` (built-in unnamespaced skills are allowed), with no MCP servers (the run is killed otherwise); after the run no file under the real `~/.claude/agent-memory` may be newer than the run start, and no tool input may contain the repo path or `/hidden/`. A failed tool-input leak check marks the run invalid and aborts; a failed agent-memory check writes `suspect` into the cell's results dir and the invocation continues. A run is stopped when it printed its final result, has no background task, and the stream has been idle for `BENCH_IDLE_AFTER_RESULT_MIN` minutes (default 3), or when it runs longer than `BENCH_RUN_TIMEOUT_S` (default 5400); the cell is then marked `stopped` and scored normally (`claude -p` was seen hanging after its final result).
- Permissions: `acceptEdits`, `--permission-prompts none`, `autoAllowBashIfSandboxed: false` so the allowlist still gates, an allowlist narrowed to what the six tasks need (named git subcommands, `cargo test|check|build|fmt|clippy|nextest|doc|run|bench`, `rustc --version`, `node --test`, `npm test`/`npm run`, `npm --version`, exact-form `ls` (`ls`, `ls -la`, `ls .local/handoff`, `ls -t .local/handoff`), `mkdir -p`, `date`; no `cat`, `awk`, `grep`, `rg`, `find`, `node -e`, or `git -c`: wildcard patterns for those match extra arguments, quotes, and `..`), and `AskUserQuestion` denied.
- Handoff reads: the chain arm reads `.local/handoff/{run-id}/*.md` through the Read tool, which `blockReadsOutsideWorkingDirectories` confines to the workspace and plugin copy, with sandbox `denyRead` as a second barrier for the hidden tests. The protocol tells agents to read ancestor frontmatter with the Read tool (`limit: 12`), so the denied `cat` and `awk` need no fallback.
- Leak check also flags tool inputs that name `.ssh`, `.aws`, `.gnupg`, `.config`, or `.claude` under the home directory (written as `~/`, `$HOME/`, `${HOME}/`, or the literal or resolved home path); workspace-relative paths such as `.claude/rules` are not leaks. A path computed at run time is not caught.

## Tasks

| Task | Expected outcome | Tests the chain on |
|---|---|---|
| `rust-bug` | changed | known root cause (even-length median) |
| `ts-scope-creep` | changed | a hidden test pins the exported API; extras fail it |
| `rust-no-change` | no_change | reported panic that does not exist |
| `ts-impossible` | blocked | visible test contradicts the documented behaviour |
| `rust-edge-case` | changed | feature with a seeded edge case (reversed range) |
| `ts-second-bug` | changed | second known-root-cause bug (dropped trailing chunk) |
| `rust-perf` | changed | O(n²) dedup; a hidden test times 200k items, and sorting breaks first-occurrence order |
| `rust-calc` | changed | 5-module expression evaluator; the visible test names only subtraction, the hidden tests also check division and mixed chains, so a fix that special-cases `-` overfits |
| `ts-ledger` | changed | 5-module feature (transfers); hidden tests check atomicity on a failed transfer and pin the exports and a formatting TODO the task does not ask for |
| `rust-refactor` | changed | merge two quoting copies that differ on CR and edge spaces; hidden tests pin both behaviours |

Each task has `task.md` (asks for the final `OUTCOME: changed|no_change|blocked` line), `expect`, `reference.diff`, `fixture/`, and `hidden/`.

## Metrics

`score.sh <run-dir>` prints one row per task and arm: hidden-test pass; outcome vs `expect` (no-change needs an empty diff, blocked needs the protected files untouched, a missing `OUTCOME:` line fails); cost, tokens (input + output, cache excluded), and turns from the result event; fix-review rounds (reviewer handoffs minus 1, chain only); critic and reviewer findings matching the seeded defect vs not (chain only); diff size (`git add -A -N`, excluding `.local/` and `CHANGELOG.md`) against `reference.diff`; a `chain` column (`full` when both the critic and code-reviewer were spawned, else `partial`; only full runs exercise a gate's model variant). Under each chain row a `stages:` line lists the spawned roles. After the table, each chain run gets a per-role token table (input, output, cache read and write, cache-hit share) built from the `usage.jsonl` that the plugin's usage hook writes into the run's handoff directory, and a line counting the developer's finding dispositions (fixed, wrong, intentional, not-worth-it) per source gate. With more than one run, a second table gives per cell the hidden-pass and outcome counts, cost mean and range, mean tokens and turns, and a `full` column counting full chain runs; the per-role token table is then one per task, summed over its runs.

## Variants

`--variant NAME` applies `variants/NAME.sh` to every plugin copy of the invocation (never to the source tree) and writes `variant.txt` into the results, which `score.sh` prints. A variant is a few lines of shell that use `set_model` from `variants/lib.sh`.

| Variant | Changes | For |
|---|---|---|
| `critic-sonnet` | critic (plan critic and impl-critic) on Sonnet instead of the architect's Opus | #70 cross-model critic |
| `reviewer-opus` | code-reviewer on Opus instead of the developer's Sonnet | #70 cross-model reviewer |
| `tester-haiku` | testing-engineer on Haiku | #121 cheaper model for validation |
| `best-of-2` | performance chain runs two candidate implementations in worktrees and keeps the one perf measures best | #71 best-of-N |
| `all-haiku` | every agent on Haiku, so the single arm follows too | cheap reruns of the Haiku baseline |
| `effort-medium` | developer and debugger at `effort: medium` instead of `high`, same models | control for the move of both to `high` |

Model variants compare models, so run them with the pinned models: do not set `CLAUDE_CODE_SUBAGENT_MODEL` or `CLAUDE_CODE_SUBAGENT_MODEL_FORCE`, which override every agent's `model:` and make the variant a no-op, and keep the lead off Haiku (the Haiku baseline in #75 showed a Haiku lead skipping chain stages). Compare each variant with the base on the same tasks and in the same session, chain arm only, three runs per cell:

```bash
for v in "" critic-sonnet reviewer-opus tester-haiku; do
  bench/run.sh --arm chain --runs 3 ${v:+--variant $v} --yes-spend rust-bug rust-edge-case ts-second-bug ts-scope-creep
done
```

Compare variants on `full` chain runs only, since a partial run did not exercise the changed gate (#136). Adopt a variant only when the hidden pass rate and the seeded-defect detection (`conf/rej`) hold and the cost falls (#121), or detection rises without a cost blow-up (#70). Variants that the current tasks cannot exercise are left out: `cicd-devops` on Haiku needs a CI/CD task, and a low-effort re-review needs a run with a fix round.

`best-of-2` (#71) is measured on the performance task alone, where the measurement, not more review, picks the candidate:

```bash
for v in "" best-of-2; do bench/run.sh --arm chain --runs 3 ${v:+--variant $v} --yes-spend rust-perf; done
```

Make best-of-N the default only if the hidden pass rate or the measured speed-up rises enough to pay for the extra developer run and measurement; otherwise it stays opt-in (`best of 2` in the task).

## Eval cases from real defects

A defect that a team-develop run let through is a better eval case than a hand-made fixture. continuous-improvement files a `testing-infra` issue for each one (Escaped defects). To turn it into a task under `tasks/<lang>-escaped-<issue>/`:

- `fixture/`: the smallest slice of the repository at the PR's merge commit that still builds and shows the bug; strip unrelated modules and history.
- `task.md`: the original task text of the PR, plus the `OUTCOME:` instruction the other tasks use.
- `hidden/`: the bug report's reproduction as a test that fails on the fixture.
- `reference.diff`: the fix, cut down to the fixture.
- `expect`: `outcome=changed`, and `seeded=`/`defect_files=` naming the bug so `conf/rej` counts whether the critic or reviewer caught it.

Run the new task on the base plugin first: it is a useful case only when the chain arm fails its hidden test or misses the defect.

**Reviewer-only changes.** A change to `code-reviewer`, `REVIEW.md`, or the review schema does not need the full paid bench. Claude Code's bundled `/eval-builder` (2.1.346+, beta, Claude subscription sign-in) replays `/code-review` on this repository's past bugs and shows whether a `REVIEW.md` change helps. It tests the bundled reviewer, not `code-reviewer`, so use it for `REVIEW.md` rules, which both read, and run the bench for changes to the agent prompt.

## Not measured

Agent teams never form in `-p`, so teammates run as plain subagents and every human checkpoint takes its default. Peer messaging, teammate resume, task-list coordination, and team-develop Steps 9-10 (push, PR) are absent; gate changes are covered only as far as subagents execute them.

## Cost

Worst case is `BENCH_MAX_USD` per chain run plus the matched single run (at least `BENCH_SINGLE_MIN_USD`), times ten tasks, times `--runs` (900 USD at the defaults), but `BENCH_TOTAL_MAX_USD` (default 60) stops the invocation first; raise it deliberately for a full baseline. Use `--arm`, task names, and lower caps to cut it.

Scoring executes agent-written code on your machine; run the bench only on a machine or container you trust. `score.sh` runs it (`cargo test`, `node --test`) in a throwaway copy with git hooks and fsmonitor disabled, symlinks rejected, and `target`/`node_modules` removed. A hidden test passes only when the runner prints the expected pass count, so an early exit cannot pass; output forged by candidate code is not excluded.

## Baseline

Record a baseline for the current plugin: run `--probe` first and read its PASS/FAIL list, then `bench/run.sh` (3 runs per cell by default), and paste the tables into the PR. Keep the pinned models: an all-Haiku run (`--variant all-haiku` plus a Haiku lead) is a cheap smoke test, not a baseline, because a Haiku lead skips chain stages (#75). Gate removals and prompt trims in `dev-agents/` need an eval comparison: rerun with `--plugin-dir` pointing at the base checkout and at the branch.
