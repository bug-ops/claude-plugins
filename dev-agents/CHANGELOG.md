# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [4.5.0] - 2026-12-25

### Added

- `agent-handoff`: check records — `check-run.sh` stores each check with the git tree id, and later agents reuse a pass on unchanged code; handoffs carry a `Checks:` line. (#147)
- `team-develop`: Baseline Checks step — one full-suite run before validation, after each fix round, and before the commit. (#147)
- `stack`: quick check set in every profile for use while editing. (#147)

### Changed

- `developer`: runs the quick check set while editing and the full suite once before handoff; parallel developers leave the full suite to the lead. (#147)
- `code-reviewer`, `testing-engineer`: reuse recorded check results instead of repeating the suite. (#147)

## [4.4.0] - 2026-12-25

### Added

- `research-protocol`: environment survey — end-of-life and new versions of languages, runtimes, toolchains, base images, and tooling, and version-floor raises justified by the APIs they unlock in the code. (#146)
- `research-protocol`: new API adoption — dependency releases are reviewed for new APIs and matched to call sites in the project. (#146)
- `continuous-improvement`: `environment` focus; both checks also run in `full`, and the cycle journal records them. (#146)
- `stack`: every profile's researcher rules gain an Environment Survey section and sources for dependency API changes. (#146)
- `init-project`: Version Support Policy section in the continuous improvement rules template. (#146)

### Changed

- `continuous-improvement`: in `full`, `researcher` alone files end-of-life versions and floor raises; `arch-analyst` and `security-analyst` pass theirs on. (#146)

## [4.3.0] - 2026-12-24

### Added

- `rust-modern-apis`: Rust 1.101 coverage — `SyncView`, `Vec::try_remove`, `String::into_chars`, slice `split_once`, `Debug` builder closures, `CStr::display`, funnel shifts, `NonZero` conversions, and pointer casts. (#145)
- `rust-modern-apis`: Rust 1.101 compiler and Cargo changes — `#[optimize]`, `trim-paths`, `build.profile`, git CLI fetches, new rustc and Clippy lints. (#145)

### Changed

- Skill coverage range extended to 1.89–1.101 across READMEs, the Rust stack profile, plugin and marketplace manifests. (#145)

## [4.2.0] - 2026-12-24

### Added

- `triage-and-solve`: draft security advisories are triaged together with issues, ranked by severity, and kept out of public issues and PRs. (#144)
- `solve-issue`: accepts a `GHSA-` id and develops the fix in the advisory's temporary private fork. (#144)

## [4.1.0] - 2026-12-23

### Added

- `live-tester`: when the local environment cannot run or reproduce a scenario, it builds a Docker image with the required environment and runs the scenario there before recording it as blocked. (#143)

## [4.0.0] - 2026-12-21

### Changed

- **Breaking**: the plugin requires Claude Code 2.1.354+ (`engines` was `>=2.1.288`), the minimum recommended for Opus 5.6 and Sonnet 5.6. (#142)
- Opus agents (architect, critic, security-maintenance, arch-analyst, security-analyst): model `claude-opus-5-5` → `claude-opus-5-6`. Opus 5.6 requires 30-day data retention, so zero-data-retention organizations need Anthropic's approval or a model override. (#142)
- Sonnet agents (the other 10): model `claude-sonnet-5-5` → `claude-sonnet-5-6`. (#142)
- `developer` and `debugger`: `effort` `medium` → `high`; `arch-analyst`: `high` → `medium`, following Anthropic's published effort measurements on the 5.5 models. (#142)
- `bench` variants `critic-sonnet` and `reviewer-opus` use the 5.6 models. (#142)
- `bench` variant `effort-medium` runs developer and debugger at `medium` as the control for their move to `high`. (#142)
- CI validates with Claude Code 2.1.354, the new floor. (#142)

### Fixed

- `bench/run.sh`: the single arm passes the developer's `effort` to `--agent`, which ignores the one in the agent definition and ran at the model default. (#142)
- `bench`: the chain preamble requires every stage of the chosen chain and one command per Bash call, `score.sh` marks chain runs `full` or `partial` and lists the spawned roles, runs hung after their final result are stopped, other sessions' agent-memory writes mark a cell suspect instead of aborting, the allowlist gains cargo check commands, and npm's package dir is readable in the sandbox. (#141)

## [3.16.0] - 2026-12-20

### Added

- `team-develop` performance chain: opt-in best-of-N (`best of 2` or `best of 3` in the task). perf proposes N approaches, one developer per approach implements it as a plain subagent in its own worktree, perf measures every candidate and runs its tests, and the lead applies the best one (smaller diff on a tie within noise) before the usual validators and review; the commit body keeps the selection table. (#71)
- `bench/run.sh --runs N` (default 3) runs every task and arm N times, interleaved; `score.sh` adds a per-cell table with pass counts and cost mean and range, and sums the per-role token tables per task over the runs. (#75)
- Four bench tasks: `rust-perf` (timed hidden test), `rust-calc` (5-module evaluator where a subtraction-only fix overfits the visible test), `ts-ledger` (5-module feature with an atomicity check and scope traps), and `rust-refactor` (merging two quoting copies that differ on purpose). Variant `best-of-2` for the #71 experiment. (#71, #75)

### Changed

- `bench/run.sh`: the single arm's budget has a floor, `BENCH_SINGLE_MIN_USD` (default 0.5), so a very cheap chain run no longer stops it on the first turn; `--check` on a dir without the bench marker says how to init a fresh `BENCH_CONFIG_DIR`. Results move to `results/<time>/run-<n>/<task>-<arm>/`; `score.sh` still reads the old layout. (#75)

### Fixed

- The usage hook logs a subagent that stops inside a linked worktree into the main tree's run directory, where `.local/` exists, instead of dropping the record.

## [3.15.0] - 2026-12-20

### Added

- `bench/run.sh --variant NAME` applies `bench/variants/NAME.sh` to each plugin copy: `critic-sonnet` and `reviewer-opus` for the cross-model review experiment (#70), `tester-haiku` for the cheaper-model experiment (#121), and `all-haiku` for reproducible cheap runs where the single arm follows too (#75); `bench/README.md` has the run plan and the adoption rule.

### Changed

- `sdd` skill: the five artifact templates moved to `references/templates/` and each phase reads only the one it writes; the skill body drops from 24 KB to 14 KB, and the boundary example that repeated spec template section 8 is gone. (#69)
- `init-project` rule templates: `continuous-improvement.md` gets `paths: .local/testing/**` frontmatter, so Claude Code no longer loads it into every session of the project (rules without `paths` load at launch; the CI agents read it directly). Existing projects keep their copy; add the four frontmatter lines by hand (`--force` would overwrite their customizations). `commits-and-issues.md` drops the restated Conventional Commits rules and duplicate examples (5.2 KB to 4.1 KB). (#69)

## [3.14.0] - 2026-12-20

### Changed

- team-develop Step 6 risk routing: `perf` runs only when the diff touches benchmarked or hot code or the task sets a performance target, and `security` only when it touches parsing, auth, unsafe code, cryptography, process, file, or network boundaries, or dependencies; task-loop groups follow the same rule (#65, #129).
- `code-reviewer` runs the profile's dependency audit in every chain, so bug-fix and refactoring changes get a security check too (#65, #129).
- continuous-improvement turns a bug that a team-develop PR let through into a `testing-infra` issue for a bench case; `bench/README.md` describes how to build that case and when `/eval-builder` can replace the full bench for review-rule changes (#123, #130).
- Agent prompts drop generic guidance the model follows anyway: the code-reviewer philosophy and logic checklist, the security-maintenance principles, the testing-engineer expertise list, the developer's marker table, and the per-agent "when called after" tables (critic and testing-engineer keep theirs, which carry rules) (#69, #130).
- Skills a role rarely needs load on demand instead of through `skills:` preload: `security-audit` (security-maintenance), `github-issues` (code-reviewer, live-tester), `rex-terminal` (live-tester, debugger), `spec-from-stream` and `obsidian-zettelkasten` (sdd-orchestrator, which loads neither for a team-develop spec sync) (#114, #129).

### Fixed

- `bench`: cargo and node run inside the sandbox again (toolchain dirs re-allowed, real node binary instead of version-manager shims), claude.ai-synced skills are no longer loaded or left in the config dir, and the leak checks no longer flag workspace-relative `.claude/` paths or a Finder `.DS_Store` (#128).

## [3.13.0] - 2026-12-20

### Added

- Holdout acceptance tests: the tests-first tester writes 20-30% of its tests under `.local/holdout/`; the lead runs them after the developer's handoff and before validation, and a failure goes back as a finding that names the criterion, not the test. Guard rule 5 denies the developer role `Read`, `Grep`, `Glob`, and `Bash` access to that directory, best-effort (#118, #125).
- `code-reviewer` and `critic` follow a project `REVIEW.md` at the repository root, the file `/code-review` already reads; `init-project` scaffolds one (#119, #125).
- Developer handoffs record a disposition per received finding (`fixed`, `wrong`, `intentional`, `not-worth-it`), and `bench/score.sh` counts them per source gate (#117, #125).

### Changed

- Correctness findings of `code-reviewer` and `critic` name their bug class and list every location of it, so one fix round covers all of them (#117, #125).
- The Step 7 reviewer prompt lists the impl-critic and `/code-review` findings as already reported, so the reviewer only checks their fixes (#117, #125).
- From fix round 2, a bug class the reviewer reports again makes the developer reconsider the approach before patching (#117, #125).
- team-develop keeps only the new-feature chain in `SKILL.md` (731 to about 400 lines); each reduced chain moved to `references/chain-<type>.md`, which the lead reads only after Step 0 confirms that chain. `check-consistency.sh` checks that every chain file is linked from Step 0 (#115, #126).
- `critic`, `testing-engineer`, `code-reviewer`, and `performance-engineer` use the 1-hour prompt cache, since they wait through fix rounds before they are resumed (#116, #126).
- `developer`, `testing-engineer`, `code-reviewer`, and `critic` keep repository-local agent memory (`local`) instead of user-wide; the stack skill caps each agent's memory at 4 KB, and the README has an Agent memory section (#120, #126).

### Fixed

- `test-handoff-gate.sh` and `test-usage-log.sh` could fail at random: a hook disabled by its env switch exits before reading stdin, and the piped payload writer died of SIGPIPE under `pipefail` (#125).

## [3.12.0] - 2026-12-20

### Added

- `SubagentStop` usage log (`hooks/usage-log.sh`): each stop of a dev-agents agent in an orchestrated run appends its token usage since its previous stop to `.local/handoff/{run-id}/usage.jsonl`; `DEV_AGENTS_USAGE_LOG=0` turns it off (#112).
- `hooks/usage-summary.sh` prints a per-role table (tokens, cache-hit share, stops); the team-lead protocol prints it when a run ends, team-develop adds the total to the PR body, and `bench/score.sh` prints it for each chain run (#112).

### Changed

- The handoff gate passes without reading the transcript when the agent's final message names an existing handoff file (#122).
- README states that the handoff gate blocks agents that report through `SubagentHandback` only on Claude Code 2.1.353+ (#122).

### Fixed

- `test-handoff-gate.sh` wrote every transcript fixture to the same file, so a later fixture could overwrite one a test still used (#122).

## [3.11.0] - 2026-12-20

### Added

- `lean` stack profile for Lean 4 packages (core, Mathlib, and `lean-verify` formal packages): Lakefile baseline with `--wfail`, axiom audit, and per-role rules for all agents (#110).
- Lean language server through `scripts/lean-lsp.sh` (`lake serve` from the package directory, `formal/` included) (#110).
- `init-project` scaffolds Lean packages: units, Mathlib cache, test and lint drivers, axiom audit, and `lean_exe` run commands in the verify skill (#110).
- Dependency guard checks hand-edited `lakefile.toml` and `lakefile.lean` requires against Reservoir (#110).
- Devcontainer installs elan and Lean 4.37.1 (#110).

### Fixed

- `lean-verify` recommended `lake env lean` for single files, which ignores the lakefile options and re-enables `autoImplicit`; it now uses `lake lean` (#110).

## [3.10.1] - 2026-12-17

### Changed

- `performance-engineer` scaling sweep records output size and peak memory next to time. (#109)

## [3.10.0] - 2026-12-16

### Added

- `continuous-improvement` focus `perf`: a performance audit by `performance-engineer` whose findings the orchestrator files. `full` runs it last, after the other agents finish, when HEAD has changed. (#108)

## [3.9.0] - 2026-12-16

### Added

- `performance-engineer` audit mode: read-only, with a profile on large input, a scaling sweep at `n` and `4n`, and findings backed by measurements. (#107)
- Mandatory machine-code analysis of critical hot paths in `performance-engineer` (instructions, cache, alignment, SIMD, allocations), with the commands for each language in the `performance.md` profiles. (#107)

## [3.8.0] - 2026-12-14

### Added

- `lean-verify` skill (experimental): opt-in Lean 4 verification of spec requirements with an executable model as a differential-testing oracle (L0), human-approved statements (L1), proofs (L2), and a mechanical gate (`check-gate.sh`, `trace-check.py`) with negative tests, `formal/` templates, a Rust proptest harness, and CI workflow templates. (#106)
- Formal verification events in the handoff protocol: model, statements, approval, divergence, and gate events bound to the statements digest. (#106)
- `init-project --formal` scaffolds the `formal/` Lean package, vendors the gate scripts, and adds the `formal-build` and `formal-diff` CI jobs. (#106)

### Changed

- `sdd` tags requirements `Formal` and `Formal target`, checks formalizability, and plans formalize tasks; `team-develop` adds formalize, statement-approval, and proof-gate steps to its chains when the spec or the change is formal; no change without `formal/trace.yaml` or `Formal` tags. (#106)
- sdd-orchestrator, architect, critic (dimension `spec_strength`), testing-engineer, code-reviewer, and cicd-devops gain formal verification duties, loaded only on a formal trigger. (#106)

## [3.7.0] - 2026-12-14

### Added

- `rex-terminal` skill: live-tester and debugger drive TUI apps, REPLs, prompts, interactive debuggers, and long-running servers in a real terminal through the Rex CLI (fixed size, keys, screen capture, exit status, terminal modes, ports), with a tmux fallback and the `rexterm.sh` helper for waiting on screen text. (#105)

### Changed

- `live-testing` runs interactive interfaces in a real terminal, checks terminal restore, resize, and exit status, and prefers a Rex terminal over a background Bash command for long-running servers. (#105)

## [3.6.0] - 2026-12-13

### Added

- `go` stack profile: toolchain, per-role rules, audit checklists, CI/CD, release, and init references for Go modules and `go.work` workspaces. (#104)
- Go type safety: a golangci-lint v2 baseline that closes Go's escape hatches (unchecked type assertions, non-exhaustive enum and sum-type switches, ignored errors, `nil, nil` returns) and accepts only `//nolint:<linter> // <reason>`. (#104)
- Go language server through `scripts/go-lsp.sh`: gopls pinned by the `tool` directive, on `PATH`, or in `GOBIN`/`GOPATH/bin`, with staticcheck checks on. (#104)
- Stack detection, orchestration preflights, and `init-project` recognize Go projects (`go.mod`, `go.work`); the scaffolded `verify` skill runs vet, golangci-lint, and `go test -race`. (#104)
- Guard hook rule 4 checks Go module paths in `go get` and `go install <pkg>@<version>` against the Go module proxy and warns on `require` lines added by hand to `go.mod`. (#104)
- Devcontainer: Go toolchain, gopls, govulncheck, and golangci-lint. (#104)

### Changed

- Agent and skill descriptions name Go next to Rust, TypeScript, Python, and Luau/Lua. (#104)
- `plugin.json`: `proxy.golang.org` joins `network.hosts` for the guard hook's lookups. (#104)

## [3.5.0] - 2026-12-13

### Added

- `SubagentStop` handoff gate (`hooks/handoff-gate.sh`): an agent spawned by an orchestrator that stops without writing any handoff is sent back once; `DEV_AGENTS_HANDOFF_GATE=0` disables it. (#103)

### Changed

- **Breaking (handoff format):** `next_agent`, `next_task`, and the `## Acceptance Criteria` section leave the handoff; `parent` chains the files, and agents read older handoffs through it. (#103)
- Orchestrators pass each agent only its direct parent handoff paths under `Parents:` instead of all accumulated frontmatter, and agents report a three-line Handoff block. (#103)
- Each `team-develop`, `team-debug`, and `continuous-improvement` run keeps its handoffs in its own `.local/handoff/{run-id}/` directory. (#103)

## [3.4.0] - 2026-12-08

### Added

- `python` stack profile: toolchain, per-role rules, audit checklists, CI/CD, release, and init references for uv, Poetry, PDM, Pipenv, Hatch, and pip projects. (#102)
- Python type safety: the configured checker (basedpyright, pyright, mypy, ty, or pyrefly) is a gate of the same rank as the tests; a project without one gets a touched-files type check and a finding. (#102)
- Python language server through `scripts/python-lsp.sh`: the server of the configured checker (basedpyright, pyright, ty, or pyrefly) runs against the project's virtual environment; `DEV_AGENTS_PYTHON_LSP` overrides the choice. (#102)
- Language-server rule for every agent (`stack/SKILL.md` §7) and a `Language Server` section in the `rust`, `typescript`, `python`, and `luau` `toolchain.md`. (#102)
- Stack detection, orchestration preflights, and `init-project` recognize Python projects (`pyproject.toml`, `setup.py`, `setup.cfg`, `requirements.txt`, `Pipfile`); the scaffolded `verify` skill runs the type check before each commit. (#102)
- Guard hook rule 4 checks PyPI names in `uv add`, `uv pip install`, `uv tool install`, `pip install`, `python -m pip install`, `poetry add`, `pdm add`, `pipenv install`, and `pipx install`, and warns on requirements added by hand to `pyproject.toml` and requirements files. (#102)
- Devcontainer: uv, basedpyright, and ruff. (#102)

### Changed

- Agent and skill descriptions name Python next to Rust, TypeScript, and Luau/Lua. (#102)
- `plugin.json`: `pypi.org` and `pypistats.org` join `network.hosts` for the guard hook's lookups. (#102)

## [3.3.1] - 2026-12-07

### Fixed

- `rust-modern-apis`: the never-type row had a `!` directly before a backtick, which made `claude plugin validate` drop the `Runs` list of the whole plugin. (#101)
- `team-develop` and `team-debug` stop at preflight in a non-interactive session (`claude -p`, Agent SDK) even when the agent teams flag is set in `settings.json`; `continuous-improvement` picks the subagents engine there. (#101)
- `agent-handoff`: the report falls back to `SendMessage(to: "main")` when no team formed and `team-lead` is not reachable. (#101)
- `bench`: `--check` ignores Claude Code's built-in plugins, which 2.1.337+ lists in every config dir, so the bench and its selftest run again. (#101)

### Changed

- `live-testing`: "cloud scheduled tasks" replaces "routines", and `BASH_DEFAULT_BACKGROUND_TIMEOUT_MS` is named for background-command limits in Agent SDK and cloud sessions. (#101)
- CI validates with Claude Code 2.1.339 and fails when `claude plugin validate` cannot list what the plugin runs. (#101)
- README: `--add-dir` for a `--plugin-dir` outside the project, allow rules for model-invoked orchestration skills, unattended-run notes for Claude Code 2.1.335-2.1.339, and the pinned-model requirement on third-party providers. (#101)

## [3.3.0] - 2026-12-06

### Added

- Post-quantum cryptography rule for every agent in `stack/SKILL.md`: require the NIST standards, search for cryptography without them, report each `PQC gap`, keep a `pqc` risk issue open with the researched way out. (#100)
- `Post-Quantum Cryptography` section in the `rust`, `typescript`, and `luau` `toolchain.md` (libraries, versions, check commands), linked from the security, security-audit, researcher, reviewer, developer, critic, and architect profile files. (#100)
- `security-audit`: cryptographic boundaries in the attack surface map, a post-quantum readiness vector with `P1`/`P2` triage, a dependency gate, and a `PQC gaps` line in the handoff. (#100)
- `research-protocol`: post-quantum readiness procedure for cryptographic dependencies, run in every session and in the unchanged-HEAD delta check. (#100)
- Rust profile: `ring` ban in the `deny.toml` policy as the CI gate for post-quantum providers. (#100)

### Changed

- Rust profile: `#[allow]` and `#![allow]` are forbidden in every position, `#[expect(lint, reason = "...")]` with a mandatory `reason` is the only suppression; the lint baseline raises `allow_attributes` and `allow_attributes_without_reason` from `warn` to `deny`. (#100)
- Rust `reviewer`, `arch-inspect`, and `init` search for the inner `#![allow]` form that the clippy lints do not catch. (#100)
- `code-reviewer`, `security-maintenance`, `architect`, `critic`, `researcher`, `cicd-devops`, and `team-develop` apply the post-quantum rule; the `security` and `researcher` handoff schemas report `PQC gap`s. (#100)
- `spec-from-stream`: the NFR template asks for hybrid post-quantum key exchange in transit and adds a post-quantum cryptography requirement. (#100)

## [3.2.0] - 2026-11-24

### Added

- `github-issues` skill: capability detection, issue types, parent and blocked-by relations at creation, relates-to, statuses, duplicate search and closing, attachments and issue artifacts, issue fields, and a REST fallback for `gh` older than 2.94. (#98)

### Changed

- `triage-and-solve` and `solve-issue` read relations and the issue type from `gh issue --json` and create relations with `gh issue edit` flags instead of raw REST calls; `solve-issue` sets `In progress` and treats the `Bug` type as a bug label. (#98)
- `code-reviewer`, `arch-inspect`, `security-audit`, `live-testing`, `research-protocol`, `team-develop`, `issue-management.md`, and the `commits-and-issues.md` rule template file issues with an issue type and real relations, and load `github-issues` before filing. (#98)
- `code-reviewer`, `live-tester`, `researcher`, `arch-analyst`, and `security-analyst` preload `github-issues` through `skills:` frontmatter. (#98)

## [3.1.0] - 2026-11-22

### Added

- Rust profile: `init.md` Lint Baseline (single `[workspace.lints]`, `clippy.toml`, `build.warnings` baseline that init-project audits) and `toolchain.md` Lint Policy (`#[expect]` with reason, nearest `clippy.toml`, `disallowed-methods` API bans); `architect`, `arch-inspect`, `security-audit`, and `security` link to the baseline. (#91)
- `continuous-improvement`: recurring API-misuse bug classes get a `disallowed-methods/types` entry as the first-choice structural fix. (#91)
- Guard hook rule 4 warns on recently published or low-download packages and checks `yarn workspace <name> add`. (#91)
- CI runs the hook tests, the new guard and doc acceptance scripts, and the bench selftest. (#91)
- `init-project`: the scaffolded `verify` skill gets a Rust Lint step (`cargo clippy ... -D warnings`), and its pre-commit check now runs the lint and type-check steps of every stack. (#91)

### Changed

- Guard hook rules 3 and 4 share one shell-aware tokenizer: it denies the previously bypassed `git commit`/`git push` shapes and no longer reacts to command text inside quoted arguments or inert heredocs. (#91)
- Guard hook rule 3 and 4 tokenizer also strips `timeout`, `nohup`, `stdbuf`, `builtin`, and `noglob`, matching the wrappers Claude Code's permission matcher strips; hook timeout raised to 60 seconds, and `api.npmjs.org` declared in `network.hosts`. (#91)
- Guard hook warns once per session when `jq` is missing, lets read-only roles edit only files they created, and documents role-name resolution. (#91)
- `code-reviewer`, `critic`, `arch-analyst`, and `security-analyst` state the read-only rule as in the hook; `team-develop` task graph and `task-loop` fix routing corrected; Stryker-missing handling added to the TypeScript, Luau, and Rust testing profiles; bench leak check scans tool results through a canary token. (#91)

## [3.0.3] - 2026-11-22

### Fixed

- `continuous-improvement`: README adds the `Skill(...)` allow rule that unattended `/loop` and scheduled runs need since Claude Code 2.1.325, and lifts the 10-minute background wait in the headless example. (#86)
- `live-testing`: background command time limits match Claude Code (10 min default in text-prompt `claude -p` runs, no limit in a local `/loop`). (#86)
- `bench`: runs wait up to an hour for background subagents instead of dropping them after 10 idle minutes. (#86)

### Changed

- `team-develop` Step 6.5: `/code-review` findings are routed by their Important, Pre-existing, and Nit labels, and the step states the review's branch-wide scope. (#86)
- `plugin.json` declares `engines` (`claude-code >=2.1.288`) and `network.hosts`; the README requirements match. (#86)
- CI validates with Claude Code 2.1.330, since the `network` key needs 2.1.328+. (#86)

### Added

- README: Code Mode compatibility section and settings rows for `CLAUDE_CODE_EXPERIMENTAL_CODE_MODE`, `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS`, and `CLAUDE_CODE_DISABLE_AGENT_PROGRESS_SUMMARIES`. (#86)

## [3.0.2] - 2026-11-18

### Fixed

- Rust LSP: no crash loop in projects whose `rust-toolchain.toml` lacks the `rust-analyzer` component; `scripts/rust-lsp.sh` falls back to the default toolchain, and the obsolete `checkOnSave` object is replaced by `check`. (#83)

## [3.0.1] - 2026-11-18

### Changed

- `testing-engineer`: no tests for inputs the type system already excludes, one test per behaviour instead of per enum variant, runtime tests kept at trust boundaries; each `testing.md` profile gains a Type-Guaranteed Inputs section, and `code-reviewer` checks for type-guaranteed tests. (#81)

## [3.0.0] - 2026-11-14

### Changed

- **Breaking:** the `sdd` agent is renamed `sdd-orchestrator` (handoff suffix, agent memory directory `dev-agents-sdd-orchestrator`, `agent-handoff` reference); existing agent memory is not migrated, the `/dev-agents:sdd` skill keeps its name (#48). (#80)
- `sdd`: sync specs with the code at the end of an implementing chain (Step 8.5), a delta model for changes to existing capabilities, and a lighter default package of spec, plan, and tasks (#67). (#80)
- `code-reviewer`: SUGGESTION and NITPICK findings outside the current fix are filed as follow-up issues, in-scope SUGGESTIONs can be declined with a one-line reason, and a NITPICK never opens a fix round (#64). (#80)
- `critic` and `code-reviewer`: correctness findings need executable evidence, and the reviewer reads the diff before the authors' handoffs (#61). (#80)
- `team-develop`: the Step 8 scope-gate re-runs after the impl-critic re-check, and lead-edited version manifests no longer overlap the dependency-manifest owner (#52, #53). (#80)
- `team-lead`: the re-spawn suffix is appended to the full teammate name, so parallel developer tracks stay unambiguous (#54). (#80)
- `sdd` in CI: spec-number claim directories are removed once the spec exists, and caller-named roots under `.local/specs/` keep a MOC entry (#50). (#80)
- Luau profile: `roblox-std-source` wording and offline-CI guidance match the selene documentation (#56). (#80)
- Devcontainer: no host `.gitconfig` mount or `initializeCommand`, so it starts on Windows hosts without WSL (#51). (#80)

### Added

- `team-develop`: Clarify (2.5) and Plan Approval (4.5) steps, a no-change outcome, and a size budget for direct runs (#62, #63). (#80)
- `team-develop`: Step 4.6 writes acceptance tests before implementation (signature stubs first, protected-tests marker, local-only red commit) and a verification contract run by the live-tester before review; plans gain a Contracts section (#60, #66). (#80)
- `team-develop`: `task-loop` chain that implements `tasks.md` one task per fresh session (#68). (#80)
- `hooks/guard.sh`: PreToolUse guard that backs the read-only roles, protected tests, lead-only commits, and nonexistent-package checks where the payload identifies the role; best effort, teammate payloads unverified (#59). (#80)
- `bench/`: isolated harness on `claude -p` that compares the chain against a single developer agent on six fixture tasks with hidden tests; the baseline is not recorded yet (#58). (#80)
- Stack profiles: mutation-testing sections and acceptance-test file layout with stub-first guidance in each `testing.md` (#72). (#80)
- Devcontainer: rokit, luau-lsp, and lua-language-server from sha256-pinned releases (#49). (#80)
- `dev-agents/LICENSE` (MIT), the file both READMEs link to (#55). (#80)

### Fixed

- Devcontainer image: `cargo-flamegraph` is installed as the `flamegraph` crate, so the image builds again (#51). (#80)

## [2.7.0] - 2026-11-13

### Added

- `.github/scripts/check-consistency.sh`: CI check for `dev-agents:` references, orphaned reference files, and handoff suffix files; `validate.yml` gets `permissions`, `timeout-minutes`, and a pinned Claude Code (#46). (#57)
- `agent-handoff`: `sdd` and `tech-writer` handoff schemas; both agents load the protocol at startup (#29). (#57)
- Rust profile: command-injection section in `security.md`; Luau profile gains the missing security, testing, architect, and performance sections (#41). (#57)
- Devcontainer: current Rust base, nightly rustfmt, the missing cargo, `fy`, stylua, and selene tools, and a plugin install from the actual workspace path (#45). (#57)

### Changed

- `team-develop`: critic and fix-review loops stop after a round cap and ask the user; re-review checks only the previous findings and the fix diff (#22). (#57)
- `team-develop`: parallel tracks route scope and fix messages to `developer-{track}`; dependency manifests and lockfiles have one named owner (#23). (#57)
- `team-develop`: shutdown timing and name reuse follow `team-lead`; scope-gate items go to the user in chains without an architect; Step 9 pushes before opening the PR and closes single issues (#24, #25, #26). (#57)
- `agent-handoff`: handoff file names carry the real time and the teammate name, so parallel agents no longer collide (#27). (#57)
- Agents: stale chains, peer-messaging text, and the comment and marker rules are aligned with `team-develop` (#28, #42). (#57)
- `continuous-improvement`: the orchestrator alone writes the journal; spec numbers are allocated atomically; advisories belong to `security-analyst` in a full cycle (#30, #31). (#57)
- Read-only CI roles no longer edit tracked files; issue-filing protocols create missing labels (#32, #33). (#57)
- `sdd` in CI: specs only for P0-P2 enhancements, P1-P2 research, and security advisories; requirement IDs resolve and the review rules match the templates; the `sdd` agent triggers are narrowed, with one source each for the language policy and vault layout (#34, #35, #36). (#57)
- `tech-writer` gets a README and doc-comment path alongside mdBook (#37). (#57)
- `release`: branch from the fetched default branch, one tag owner per release tool, tag filters match the tag form (#38). (#57)
- `init-project` templates and the Rust, TypeScript, and Luau profiles are aligned (#39, #40, #41, #46). (#57)
- `code-reviewer` runs at `effort: high`; memory is tagged by the main checkout name (#47). (#57)

### Fixed

- `fast-yaml` CLI reference no longer lists flags, env vars, and exit codes that `fy` lacks (#43). (#57)
- `readme-generator`: PyPI and npm templates use plain bold text instead of GitHub callouts (#44). (#57)

### Removed

- `init-project` no longer scaffolds `.local/plan/` and `.local/team-results/` (#39). (#57)
- `architect` and `developer` no longer preload `readme-generator` (#44). (#57)

## [2.6.0] - 2026-11-13

### Added

- `team-lead` skill: lead mechanics shared by `team-develop`, `team-debug`, and `continuous-improvement` — tool loading, canonical spawn form and template, teammate outcomes, naming, isolation, shutdown. (#21)
- `agent-handoff`: "In an Agent Team" section with the teammate rules — reporting, code ownership, allowed peer messages, task updates, shutdown. (#21)

### Changed

- Orchestrators load `team-lead` in Step 1 and keep only their own roster, per-chain ownership line, and allowed peer flows; the spawn template gains `Teammates:`, `Peers:`, and `Task:` lines. (#21)

### Fixed

- Continuous-improvement findings embed their spec in the issue body instead of pointing at the gitignored `.local/specs/`. (#21)
- `team-develop`: Step 3 passes a matching spec (`specs/`, issue body, `.local/specs/`) to every agent; the spec-driven chain opens a spec PR that the implementation run waits for. (#21)
- `live-testing`, `continuous-improvement`: sync fast-forwards only on the default branch instead of merging `main` into the current branch; `solve-issue` resolves the default branch instead of assuming `main`. (#21)
- Rust profile: the test gate includes `tests/` integration targets. (#21)
- `team-debug`: every teammate is report-only; the spawn template no longer lets the debugger edit source. (#21)
- `team-develop`: reduced-chain shorthand spawns such as `Agent(developer)` now expand to the canonical form with a mandatory `name`, so fix-cycle messages reach the teammate. (#21)
- Rust profile: the `deny.toml` template parses on current cargo-deny (0.16+); `cicd.md` reuses it instead of a second copy. (#21)
- `sdd`: non-interactive mode for team and CI spawns, `Skill()` startup for its three skills, and a caller-named spec root, so the spec-driven chain no longer stalls on questions or writes outside `specs/{feature-slug}/`. (#21)
- `init-project`: an existing `.local/` no longer stops the scaffold, `--force` never overwrites knowledge-base files, and Luau projects pass the pre-flight. (#21)
- `live-testing`: team-develop and team-debug runs record findings as Follow-ups instead of filing issues. (#21)
- `continuous-improvement`, `live-testing`, `research-protocol`: the journal and `.local/testing/` paths resolve to the main repository root, so runs from a worktree no longer lose them. (#21)
- `fast-yaml`: formats one file per call and forbids batch `fy format -i`, which strips every YAML comment silently; the non-existent `--check` CI step is replaced by `fy lint`. (#21)
- Team skills: tasks are created by `subject` and tracked through a name → ID map, since `TaskCreate` takes no ID. (#21)
- `agent-handoff`: reviewer and critic report their verdict in a `verdict:` frontmatter field, which the fix-review loop and the critic gate route on. (#21)

### Removed

- `team-develop` and `team-debug` `references/` files that duplicated SKILL.md and contradicted it. (#21)

## [2.5.0] - 2026-11-13

### Added

- `rust-modern-apis`: Rust 1.100 coverage — changelog section, trigger-table and MSRV-gate entries, and reference entries for the never type, `DropGuard`, `trim_prefix`/`trim_suffix`, `Vec::from_fn`, `Box::take`/`Box::map`, `bool::toggle`, `conjure_zst`, and `UnsafeCell` accessors. (#20)
- `rust-modern-apis`: new `allocators.md` reference for the stabilized `Allocator` trait and allocator-aware `Box`/`Vec`, including what remains unstable. (#20)
- `rust-modern-apis`: Cargo 1.100 changes (`[lints.cargo]` and `unused_dependencies`, `min-publish-age` cooldowns, new build-dir layout), new rustc and Clippy 1.100 lints, `extern "custom"`, and `-Cprofile-sample-use` in `compiler-cargo.md`. (#20)

### Changed

- Skill coverage range extended to 1.89–1.100 across READMEs, the Rust stack profile, plugin and marketplace manifests. (#20)

## [2.4.0] - 2026-11-08

### Added

- `agent-handoff`: `follow_ups` frontmatter field and a `## Follow-ups` section for out-of-scope defects, needed work, and new TODO markers. (#19)
- `code-reviewer`: triages every chain follow-up and every new `TODO`/`FIXME`/`HACK`/`XXX` in the diff and files self-contained follow-up issues; the review handoff lists them. (#19)
- `critic`: assesses every agent follow-up for evidence and fit with the declared architecture, plan, and spec; the reviewer files only confirmed ones. (#19)
- `team-develop`: routes handoffs with follow-ups through the critic to the reviewer and lists the filed issues in the PR body. (#19)

### Changed

- `developer`, `critic`, `live-tester`: out-of-scope findings and deferrals move to the shared Follow-ups section; in team runs only the reviewer files issues. (#19)
- `team-debug`: the reviewer files the consolidated follow-ups after the user approves filing. (#19)

## [2.3.0] - 2026-11-08

### Added

- `critic`: scope conformance dimension that flags deviations from the plan or spec, unrequested functionality, and unjustified code growth in a Scope Ledger. (#18)
- `critic` stack profiles: per-language scope and bloat signals for Rust, TypeScript, and Luau. (#18)
- `team-develop`: scope gates before the developer starts and before code review route unapproved additions to the architect or the user. (#18)

### Changed

- `developer`: implements only what the plan, spec, and task require; additions need architect or user approval and are recorded under Deviations. (#18)
- `architect`: plan items beyond the request are marked for user approval in a new Scope section. (#18)
- `team-develop`: every critic spawn prompt carries a `Requirement source:` line. (#18)

## [2.2.1] - 2026-11-08

### Changed

- `team-develop`, `team-debug`, `continuous-improvement` (teams engine): documented minimum Claude Code 2.1.288, the first version that applies agent definitions to teammates. (#17)
- `init-project`: the scaffolded `verify` skill gains a "Before a commit" fast path for Claude Code's pre-commit check. (#17)
- `team-develop`: Step 9 counts the reviewer's check-suite run as the pre-commit `verify` check. (#17)
- `sdd` agent: explicit `effort: medium`. (#17)
- `live-testing`: background servers get an explicit `timeout` covering the session in unattended runs. (#17)
- README: `CLAUDE_CODE_SUBAGENT_EFFORT` and `permissions.denyInsteadOfPrompting` in the settings table. (#17)

## [2.2.0] - 2026-10-24

### Changed

- `triage-and-solve`: groups follow GitHub blocked-by and sub-issue relations, keeping prerequisite chains together. (#16)
- `triage-and-solve`: group size is bounded by estimated change volume against the current code instead of a 3-issue cap. (#16)
- `triage-and-solve`: splits a group into non-overlapping tracks for parallel developers. (#16)
- `solve-issue`: accepts a list of issues in solve order, split into tracks, and passes all of them to `team-develop` for one PR. (#16)
- `team-develop`: tracks given in the task get one developer each, in every chain with a developer step. (#16)
- `triage-and-solve`, `team-develop`: confirmations use `AskUserQuestion` options instead of free-text `y`. (#16)

## [2.1.0] - 2026-10-24

### Added

- `luau` stack profile for Luau on Roblox (Rojo, Wally/pesde, Rokit), standalone Luau (Lune), and Lua 5.1–5.5/LuaJIT: toolchain, per-role rules, audit checklists, CI/CD, release, and init references. (#15)
- Stack detection, orchestration preflights, and `init-project` scaffolding recognize Luau/Lua projects (Rojo, Wally, pesde, `.luaurc`, rockspec markers). (#15)
- luau-lsp and lua-language-server LSP entries via `scripts/lua-lsp.sh`, which loads Roblox type definitions for Rojo projects. (#15)

## [2.0.0] - 2026-10-08

### Added

- `stack` skill: stack detection and per-role language references for Rust and TypeScript/JavaScript, loaded by every agent at startup. (#14)
- TypeScript/JavaScript profile: toolchain, per-role rules, audit checklists, release and init references. (#14)
- `typescript-language-server` LSP configuration for `.ts`/`.tsx`/`.mts`/`.cts`/`.js`/`.jsx`/`.mjs`/`.cjs`. (#14)
- Orchestration skills derive the stack from `Cargo.toml`/`tsconfig.json`/`package.json` and pass `Stack:` to every agent; handoffs record it. (#14)
- `code-reviewer`: mandatory check-suite run before a verdict. (#14)

### Changed

- **Breaking**: plugin `rust-agents` → `dev-agents`, directory `rust-code/` → `dev-agents/`, marketplace `claude-rust-agents` → `claude-dev-agents`. (#14)
- **Breaking**: agents lose the `rust-` prefix (`rust-developer` → `developer`, ...); skills `rust-agent-handoff` → `agent-handoff`, `rust-release` → `release`. (#14)
- Agents are language-agnostic; Rust rules moved verbatim into `skills/stack/references/rust/`. (#14)
- `init-project`, `release`, `triage-and-solve`, `continuous-improvement`: support TypeScript and polyglot repositories. (#14)
- `rust-modern-apis` is loaded by the Rust profile instead of being preloaded by every agent. (#14)
- Plugin version is set only in `plugin.json`, no longer duplicated in the marketplace entry. (#14)
- `validate` CI workflow targets `dev-agents/`, enforces the version-only-in-`plugin.json` rule, and pins actions to commit SHAs. (#14)

### Fixed

- `team-develop`, README: YAML checks used the nonexistent `fy validate`; now `fy lint`. (#14)
- `research-protocol`: CVE sweep no longer tells the read-only researcher to add tests; it files a `testing-infra` issue. (#14)
- `cicd-devops` Rust reference: every action pinned to a full commit SHA, `deny.toml` updated to the cargo-deny v2 config format. (#14)

### Removed

- Duplicate reference copies across `continuous-improvement`, `live-testing`, and `research-protocol`; each file has one canonical owner. (#14)

## [1.50.0] - 2026-10-04

### Added

- `continuous-improvement`: unchanged-HEAD cycle mode, cycle-start sync, `head:` journal frontmatter, archive-aware numbering. (#13)
- `live-testing`: permanent `coverage-status.md` master table and process self-improvement loop. (#13)
- `research-protocol`: delta check on unchanged HEAD and dependency functionality coverage. (#13)
- `arch-inspect`: mandatory DRY, type-safety, modern-API, and MSRV checks every cycle. (#13)
- `research-protocol`: optional monthly CVE class sweep and competitor-gap analysis. (#13)
- `live-testing`: optional benchmark comparison and live drift gate. (#13)
- `security-audit`: optional scope structure (trust boundaries, accepted risks, sensitive assets). (#13)

### Changed

- CI skills and agents: literal `P0`-`P4` label required at issue creation. (#13)
- CI skills: spec and implementation issue filed in one pass; symptoms filed without a root cause. (#13)
- `security-audit`: P0 findings go to private reporting first when supported. (#13)
- `live-testing`: `Tested` coverage rows are re-verified when dependencies move. (#13)

## [1.49.0] - 2026-10-01

### Added

- `rust-modern-apis`: Rust 1.99 coverage — changelog section, trigger-table and MSRV-gate entries, and reference entries for `String::from_utf8_lossy_owned`/`into_utf8_lossy`, `fs::set_times`, `Box::into_non_null`, `Vec::into_parts`, `VecDeque::retain_back`, `IntoIterator for Box<[T; N]>`, raw-pointer layout queries, and 1.99 Cargo changes. (#12)

### Changed

- Skill coverage range extended to 1.89–1.99 across README badges, `rust-arch-analyst` startup protocol, plugin and marketplace manifests; version bumped to `1.49.0`. (#12)

## [1.48.0] - 2026-09-29

### Changed

- All Sonnet agents (developer, testing, performance, code-reviewer, cicd-devops, debugger, sdd, live-tester, tech-writer, researcher): model pinned to `claude-sonnet-5-5`. (#11)

## [1.47.1] - 2026-09-24

### Fixed

- `rust-code-reviewer`: model pinned to the full ID `claude-sonnet-5` instead of the `sonnet` alias. (#10)

## [1.47.0] - 2026-09-23

Adapts the plugin to Claude Code 2.1.265–2.1.280.

### Changed

- `rust-architect`, `rust-critic`, `rust-security-maintenance`, `rust-arch-analyst`, `rust-security-analyst`: model `claude-opus-5` → `claude-opus-5-5`, keeping `effort: high` explicit because the model defaults to `medium`. (#9)
- `continuous-improvement` subagents engine and `sdd-integration` references: in auto mode agents deliver their report through `SubagentHandback`, not a plain final message. (#9)
- `rust-agent-handoff`: names where the handoff block goes: `SendMessage` as a teammate, `SubagentHandback` when available, otherwise the final message. (#9)
- `team-develop` Step 6.5: handles `/code-review` running inline in the desktop app (`ReportFindings`) as well as forked. (#9)
- `team-develop`, `team-debug`: never pass `isolation` on teammate spawns, since it turns them into plain subagents outside the team. (#9)
- Marketplace entry description and keywords synced with `plugin.json`, because `/plugin` → Installed now shows the marketplace entry. (#9)
- `CLAUDE.md`: documents `omitClaudeMd`, `initialPrompt` (ignored for plugin agents) and full-ID model pinning. (#9)
- README: headless `continuous-improvement` runs recommend Claude Code 2.1.280 or later. (#9)

### Fixed

- `continuous-improvement` preflight showed an empty "Last cycle journal" instead of `none` when the journal directory was missing. (#9)
- Root README and `continuous-improvement` still described `rust-arch-analyst` and `rust-security-analyst` as `sonnet` agents. (#9)
- Version badges, plugin and marketplace manifests bumped to `1.47.0`. (#9)

## [1.46.0] - 2026-09-16

### Changed

- `rust-code-reviewer`: checklist and 🟢 SUGGESTION criteria now flag excessive/redundant in-code comments (restating code, no genuine cyclomatic/cognitive complexity to justify them), while keeping public API `///` doc comments mandatory regardless of complexity. (#8)

## [1.45.0] - 2026-09-08

Removes the tool and turn restrictions that limited the agents beyond their specialization, and widens the security and architecture audit protocols.

### Changed

- All 15 agents: dropped the `tools` allowlists so every agent inherits the full tool set (`Grep`, `Glob`, `Edit`, `WebSearch`, `WebFetch`, `Agent`, MCP). `Bash(cmd *)` entries are not supported in subagent `tools` and resolved to bare `Bash`, so the lists never restricted anything but made the prompts self-limiting; specialization now lives in the prompts only. (#7)
- `rust-code-reviewer`, `rust-critic`: removed `maxTurns` (20 / 15) — a full review or critique was returned as partial on non-trivial changes. (#7)
- `rust-security-analyst`, `rust-arch-analyst`: model `sonnet` → `claude-opus-5`; `tech-writer`: `haiku` → `sonnet` with `effort: medium`. (#7)
- Every startup protocol treats the `Skill()` call as best-effort: hosts that spawn plugin subagents without the `Skill` tool fall back to the content preloaded via `skills:`. (#7)
- `rust-critic` may write a throwaway reproducer to prove a counterexample (fixes still route to the developer), applies the dimensions relevant to the task goal instead of all eight unconditionally, and may ask the caller when missing context blocks a verdict. (#7)
- `rust-testing-engineer` deletes redundant tests itself when the user asks (report-only remains the default in team chains); removed the false "no `rg`/`grep`/`find`, no `Edit`" claims. (#7)
- `rust-security-maintenance` preloads `security-audit` so the remediation role shares the auditor's vulnerability catalogue; checklist extended with input limits, fuzz targets, TLS/SSRF, and Clippy restriction lints. (#7)
- `rust-security-analyst`, `rust-arch-analyst`: read-only now means no edits to tracked files — compiling, running Clippy/tests, a scratch reproducer, and web lookups of advisories are expected evidence-gathering. (#7)
- `rust-performance-engineer`: description and prompt generalized beyond macOS (Linux `perf`, sccache for repeated builds). (#7)
- Hard numeric rules rephrased as defaults with a stated-reason escape hatch: function length (developer), tests >1 s and one-test-per-function (testing), typestate ≤5 states and workspace manifest conventions (architect). (#7)
- `CLAUDE.md`: documents why agents omit `tools` and `maxTurns`, and the `Skill`-tool fallback. (#7)

### Added

- `security-audit`: §0 attack surface map (entry points traced to privileged sinks), §9 network and service hardening (SSRF, TLS verification, request/connection limits, CORS/CSRF, header and log injection, insecure defaults), §10 filesystem and archives (TOCTOU/symlink races, temp files, permission modes, zip-slip, decompression bombs), §11 verification gates (`forbid(unsafe_code)`, Clippy restriction lints, Miri, fuzz targets, property tests); new vectors in existing sections (`set_len`/`MaybeUninit`, panics in `Drop`, secrets in argv/env/CI logs, XXE, ReDoS, async runtime starvation, cancellation safety, registry sources, git `rev` pinning, `cargo vet`, typosquatting); OWASP/CWE/ANSSI as completeness references. Focus values `network`, `filesystem`, `gates`. (#7)
- `arch-inspect`: toolchain evidence step (Clippy pedantic/nursery, `cargo doc`, `cargo semver-checks`, `cargo machete`, `cargo hack`), §7 error-handling design, §8 API stability, §9 observability, §10 lint and manifest hygiene; §6 async extended with blocking in async, locks across `.await`, cancellation safety, graceful shutdown, `Send` bounds on public futures. Focus values `errors`, `api`, `observability`, `hygiene`. (#7)
- `rust-debugger`: CI failure triage with `gh run view --log-failed`. (#7)

### Fixed

- `rust-live-tester`, `rust-researcher`: the "write only under `.local/testing/`" rule contradicted the mandatory handoff in `.local/handoff/`; `rust-researcher` referenced spawning `sdd` without the `Agent` tool. (#7)
- `rust-code-reviewer` called `rust-modern-apis` twice per session. (#7)
- `rust-architect` instructed `Grep`/`Glob` searches it was not granted. (#7)
- README listed `tech-writer` as `sonnet` while the definition said `haiku`; both now agree. (#7)
- Version badges, plugin and marketplace manifests bumped to `1.45.0`. (#7)

## [1.44.0] - 2026-09-07

Adapts the plugin to Claude Code 2.1.166–2.1.263 (June–September 2026) after a review of the changelog, the extracted system prompts, and the current subagent, skill, agent-team, and plugin references.

### Fixed

- `sdd` agent: dropped `permissionMode: acceptEdits` (ignored for plugin-shipped agents, like `hooks` and `mcpServers`) and the legacy `LS`/`Task` tool names; added a `color`.
- Team communication templates no longer tell teammates to read `~/.claude/teams/{team-name}/config.json` — the placeholder was unfillable and auto mode (2.1.257+) may block reads outside the working directory; teammates are named in the spawn prompt instead.
- Task-tool fallback text in `team-develop`, `team-debug`, `continuous-improvement`, and both communication protocols no longer hard-codes a model list that drifted with every model release.
- `team-workflow.md` commit step used `git add .`; the lead now stages the paths from the developer handoff.
- `init-project` scaffold: workspace member parsing no longer depends on GNU sed `\s` (silently detected no crates on macOS) and handles single-line `members = [...]` arrays.

### Added

- Automatic preflight in `team-develop`, `team-debug`, `continuous-improvement`, and `solve-issue`: agent-team and Task-tool flags, branch, dirty-tree count, `Cargo.toml`, project rules, and last cycle journal are collected with `!`command`` injection when the skill loads (`allowed-tools` grants the read-only commands), replacing the model-driven `printenv` step from 1.42.1.
- Teammate outcome handling in all three orchestrators: partial results at `maxTurns` are resumed with `SendMessage`, `failed` teammates are reported and re-spawned under suffixed names, idle-without-handoff is resumed instead of duplicated; names are never reused for fresh spawns.
- `continuous-improvement` runs on two engines: agent teams when `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` in an interactive session, otherwise background subagents — which makes it usable headless (`claude -p`, `/loop`, `/schedule`); README documents the recipes.
- `team-develop` Step 6.5: lead-side correctness gate with the bundled `code-review` skill before `rust-code-reviewer`, when the skill is available.
- `arch-inspect`, `security-audit`, `live-testing`, `research-protocol`: direct invocation now delegates to the matching read-only agent in the background instead of running the audit in the user's context; startup loading by the agents is unchanged.
- `init-project` generates `.claude/skills/verify/SKILL.md` (build, test, run recipe with detected binary targets), shared by `rust-live-tester` and the bundled `/verify` skill, and ignores `.claude/agent-memory-local/`; `live-testing` loads the project verify skill when present.
- `when_to_use` frontmatter on 12 skills: trigger phrases moved out of `description`, which now states only what the skill does.
- `solve-issue`: named argument `issue` (`arguments:` frontmatter) and pre-approved `gh`/`git` read commands.
- `experimental.cacheTtl: 1h` on `rust-developer`, `rust-architect`, `rust-live-tester` (long-running teammates default to a 5-minute prompt cache).
- README: Claude Code settings and limits that affect the plugin (`CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS`, spawn depth, `CLAUDE_CODE_SUBAGENT_MODEL_FORCE`, `subagentPromptCacheTtl`, auto-memory) and the agent-team limitations.
- GitHub Actions workflow validating the plugin and marketplace manifests (`claude plugin validate --strict --json`) and checking version consistency across manifests, changelog, and README badges.

### Changed

- `rust-researcher`, `rust-arch-analyst`, `rust-security-analyst`, `rust-live-tester`: `memory` scope `user` → `local` (their memory is project-specific: coverage, accepted risks, known false positives).
- `plugin.json` description shortened to one sentence; `CLAUDE.md` documents the ignored plugin-agent fields, the `background: true` teammate restriction, and the `context: fork` incompatibility with startup `Skill()` loading.
- Version badges, plugin and marketplace manifests bumped to `1.44.0`.

## [1.43.0] - 2026-08-25

### Added

- `rust-modern-apis`: Rust 1.98 coverage — new trigger patterns, MSRV gate, and changelog section for `strip_circumfix`, `substr_range`/`subslice_range`, `String::from_utf16le/be`, integer `format_into` + `NumBuffer`, float `algebraic_*`, `NonZero::from_str_radix`, `Option/Result::map_or_default`, `bool::ok_or`, atomic `from_mut` family, `Box::as_ptr/as_mut_ptr`, `PathBuf::into_string`, `Path::is_empty`.
- `rust-modern-apis`: new rustc 1.98 lints (`invalid_runtime_symbol_definitions`, `suspicious_runtime_symbol_definitions`, `c_void_returns`) and Clippy 1.98 lints requiring code changes documented in `compiler-cargo.md`.

### Fixed

- `rust-modern-apis`: `sync.md` incorrectly claimed atomic `update`/`try_update` were not stabilized for fixed-width integer atomics — they are stable since 1.95 (verified against std sources).
- Marketplace plugin entry version was stale at `1.42.0` while the manifest said `1.42.1`; both now track the release version.

### Changed

- Skill coverage range extended to 1.89–1.98 across README badges, `rust-arch-analyst` startup protocol, plugin and marketplace manifests; version bumped to `1.43.0`.

## [1.42.1] - 2026-08-17

### Fixed

- Prerequisite verification commands in `team-develop`, `team-debug`, and `continuous-improvement` replaced with `printenv CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS` — the previous `echo "teams=${VAR:-unset}"` form uses parameter expansion the auto-mode permission analyzer cannot prove read-only, so the check prompted for approval instead of running automatically. `printenv` is a plain read-only command that auto-approves.
- Version badges, plugin and marketplace manifests bumped to `1.42.1`.

## [1.42.0] - 2026-08-17

### Fixed

- **Team skills: lead address corrected from `main` to `team-lead`** — since Claude Code 2.1.178 the team lead's mailbox name is `team-lead`, and the current SendMessage tool description reserves `"main"` for the main conversation of background subagents. Every `SendMessage(to: "main")` instruction in `team-develop`, `team-debug`, `continuous-improvement`, and both `communication-protocol.md` references now targets `team-lead` — previously teammates following the templates addressed a recipient that is not the lead.
- `rust-arch-analyst` startup protocol referenced stale `rust-modern-apis` coverage `1.89–1.96`; corrected to `1.89–1.97`.
- `CLAUDE.md` agent-definition examples updated from `claude-opus-4-8` to `claude-opus-5`.

### Changed

- **Task-tool compatibility with Claude Code 2.1.233+** — `TodoWrite`/`TaskCreate`/`TaskGet`/`TaskUpdate`/`TaskList` are no longer provided on Opus 4.8, Sonnet 5, Fable 5, Mythos 5, and newer models (availability follows the lead session, not the teammate model). All three orchestration skills (`team-develop`, `team-debug`, `continuous-improvement`) now: load `SendMessage` and the Task tools via separate `ToolSearch` calls, document `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` as the way to restore shared task-list coordination, and define a message-based fallback when the Task tools are absent — skip all TaskCreate/TaskUpdate calls, keep the task DAG in the lead's context, drop the Tasks section from spawn templates, and sequence agents by handoff messages.
- **Fail-fast prerequisite check** — all three orchestration skills verify `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` before the first spawn and stop with a clear message when unset: on Claude Code 2.1.232+ non-teammate `Agent()` spawns run in the background by default, so a missing flag would silently stall every WAIT step.
- README (`team-develop`, `team-debug`, `continuous-improvement` sections): the `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` requirement documented next to the agent-teams flag; skill frontmatter descriptions mention it for discoverability.
- `CLAUDE.md`: documented the teammate caveat — `skills`/`mcpServers` frontmatter are not applied when an agent definition runs as a teammate, so agents must load skills via explicit `Skill()` calls in their startup protocols (all plugin agents already follow this pattern).
- Version badges, plugin and marketplace manifests bumped to `1.42.0`.

## [1.41.0] - 2026-07-28

### Changed

- **`triage-and-solve` skill: queue ordering reworked into a two-tier priority scheme**:
  - Explicit `P0`-`P4` labels are now the authoritative metric (score 0-4). When the analyzed project uses them, any P-labeled issue outranks every issue without a P-label; category labels only break ties within the same P-level. Previously the skill ignored P-labels entirely, even though the plugin's own filing protocols (`research-protocol`, `continuous-improvement`, `init-project` rules) assign them to every issue.
  - Category labels (`critical` > `high` > `bug`/`fix` > `enhancement`) demoted to a fallback tier (score 5-8) for issues without a P-label and for projects that do not use P-labels.
  - `research` issues always sort to the tail of the queue (score 10, after unlabeled issues at 9) and override other category labels; they are never dropped — once no higher-priority work remains, they get solved like any other issue. An explicit P-label on a research issue still wins.
- `triage-and-solve` README workflow description updated to match the new ordering.
- Version badges, plugin and marketplace manifests bumped to `1.41.0`.

### Changed

- **`rust-code-reviewer` agent: findings of every severity now go to the developer** — low priority is no longer a reason to drop, downgrade, or silently omit a finding:
  - Priority levels 🟢 SUGGESTION and 🔵 NITPICK relabeled from "Comment only" / "Optional" to "Request changes"; severity ranks findings for the developer instead of acting as a pass-on filter. Pure personal preference must not be recorded as a finding at all — everything recorded gets passed on.
  - Issue triage: "fix now in this PR" is the default for all four severity levels; deferring to a GitHub issue is allowed on scope grounds only (significant refactoring, unrelated code), never on priority, and deferred items must be listed in the handoff with their issue URL.
  - Approval criteria: `approved` requires zero unresolved findings; returning `approved` with open SUGGESTION/NITPICK findings is explicitly invalid — the fix-review cycle in team-develop keys off this status, so minor findings now loop back to the developer instead of being dropped at review.
  - Team workflows: reviewer must sweep validator handoffs (testing, performance, security, critic) and consolidate their unresolved findings into its own Issues list — the reviewer is the last gate before commit.
  - Philosophy principle "Approve good-enough code" replaced with "Report everything you find".
- `rust-agent-handoff` skill, `review.md` schema: Issues section now requires all findings of all severities (including consolidated validator findings) with deferred-issue URLs; dropped the "non-blocking" label on Suggestions; `approved` documented as zero-unresolved-findings only; Summary example shows per-severity counts.
- Version badges, plugin and marketplace manifests bumped to `1.40.0`.

## [1.39.0] - 2026-07-24

### Changed

- `rust-architect`, `rust-security-maintenance`, and `rust-critic` agents: model upgraded from `claude-opus-4-8` to **`claude-opus-5`**. Same $5/$25 per-MTok price as Opus 4.8, with the largest gains landing exactly in these roles' profiles: deep reasoning, long-horizon work, and multi-agent coordination (architect), code review and bug-finding with high precision and recall (critic), and reduced missed-vulnerability risk (security). `effort: high` retained — the recommended level for intelligence-sensitive non-coding work on Opus 5. Note: Opus 5 draws from a separate rate-limit bucket, not the shared Opus 4.x pool.
- All three upgraded agents: added a deliverable-length instruction to the startup protocol ("match the length of written deliverables to what the task needs, no filler") — Opus 5 writes longer documents by default, which would work against the handoff compactness rules introduced in 1.38.0.
- Prompts of the three agents audited for Opus 5 behavioral shifts: no self-verification instructions found to remove (Opus 5 verifies its own work unprompted; such instructions cause over-verification), and `rust-critic`'s triage already matches the recommended report-everything-with-severity pattern, so severity filtering required no change.
- Version badges, plugin and marketplace manifests bumped to `1.39.0`.

## [1.38.0] - 2026-07-20

### Changed

- **`rust-agent-handoff` skill rewritten for token economy** — the skill is preloaded into 13 agents on every spawn, and its schemas dictate the size of every generated handoff file:
  - `SKILL.md` (94 → 68 lines): dropped the Frontmatter Schema table (allowed values now inline in the file template), the Status Values table, and the orchestrator-facing Routing & Parallel Merge section; compressed the Agent Suffixes table into a one-line list.
  - New **Compactness Rules** section governing generated handoff files: `## Context` capped at 2 sentences with no task/parent restatement, no listings derivable from `git diff` (counts + paths + one-line descriptions instead), omit empty sections, target ≤40 lines of body. Debugger fix snippets are the explicit exception — there the fix is the payload.
  - All 11 reference schemas reduced to Summary example + Output sections (462 → 157 lines total). Removed domain-knowledge sections that duplicated the agents' own prompts verbatim: Type Patterns (architect), Coverage Targets and Test Naming (testing), Severity Response Times and Security Checklist (security), Profiling Tools and Common Optimizations (performance), Error Types and Tools and Common Patterns (debug), Standard CI Jobs and Caching Strategy (cicd), Issue Priority and Approval Criteria (review), Hard Constraints (live-tester, researcher).
  - Output schemas tightened for compact files: developer merges Types Implemented into Files Changed; testing merges counts/results/coverage into one section and forbids test-function name listings; reviewer lists only `needs_changes` files and summarizes approved ones as a count; cicd drops Estimated Times and speedup estimates; security's dependency audit is now conditional ("if audited", actionable items only).
  - critic reference keeps the verdict scale (`approved | minor | significant | critical`) with inline meanings — it exists nowhere else and drives the team-develop redesign loop; Dimension Values compressed to a bare identifier list (full definitions live in the critic's prompt).
- `team-develop` / `team-debug` communication protocol: spawn-prompt template no longer refers to the removed "agent identifiers table".
- Version badges, plugin and marketplace manifests bumped to `1.38.0`.

### Added

- `arch-analyst` and `security-analyst` suffixes registered in the handoff protocol suffix list; the startup step now directs both analyst agents to their audit-skill output schemas (`arch-inspect` / `security-audit`) instead of pointing at nonexistent reference files.

### Removed

- `next_priority` frontmatter field — no consumer anywhere in the plugin (orchestrators route on `status`, `next_agent`, `next_task` only).
- `Strengths` (critic) and `Positives` (reviewer) handoff sections — encouragement prose has no downstream agent consumer.

## [1.37.0] - 2026-07-11

### Added

- **`rust-security-analyst` agent** (`agents/16-rust-security-analyst.md`): a read-only vulnerability analyst for continuous-improvement cycles, built as the security counterpart to `rust-arch-analyst`. Thin agent definition (sonnet + high effort) that delegates all expertise to the `security-audit` skill. Scans existing codebases for dependency advisories, unsafe code, exposed secrets, injection and input-validation gaps, cryptography misuse, broken authentication, panic-based denial of service, and supply-chain risk. Never modifies source code, `Cargo.toml`, or `Cargo.lock` — files GitHub security issues only.
- **`security-audit` skill** (`skills/security-audit/SKILL.md`): the vulnerability-audit protocol backing `rust-security-analyst`, mirroring the structure of `arch-inspect`. Eight audit categories (`dependencies`, `unsafe`, `secrets`, `input`, `crypto`, `auth`, `panics`, `supply-chain`) each with concrete Rust anti-patterns and detection commands. Runs dependency scanners first (`cargo audit`, `cargo deny`, `gitleaks`) for zero-false-positive findings, then code-pattern categories. Ranks findings by exploitability with a Critical/High/Medium/Low → P0–P3 severity map, requires a concrete attack scenario per finding, and defines the GitHub issue and handoff `Security Review` output formats. Invocable directly as `/rust-agents:security-audit [focus]` for a single-session audit.

### Changed

- `continuous-improvement` skill: integrated `rust-security-analyst` as the fourth CI-cycle agent. Added the `security` focus value (and folded the analyst into `full`), a `security` task row, the spawn block, and a `### Security Audit` section in both the cycle-journal template and the Step 3 summary.
- `init-project` continuous-improvement rules template: added a `## Security Scope` section (trust boundaries, accepted risks, sensitive assets) so the security audit receives project-specific context; corrected the "used by" reference from the stale `rust-ci-analyst` to the current four CI agents.
- Root `README.md` and `rust-code/README.md`: documented the new agent and skill; agent count `14 → 15`, skill count `18 → 19`, version badge `1.36.0 → 1.37.0`; updated the `continuous-improvement` focus tables to include `security`.
- Plugin and marketplace manifests: version bumped to `1.37.0`; descriptions updated to name all four CI agents; `marketplace.json` specialist-agent count corrected from the stale `13` to `15`; added `vulnerability-scanning` and `security-audit` keywords.

### Fixed

- Root `README.md` and `rust-code/README.md`: synced with actual plugin state, which had drifted out of date (version badges still showed `1.30.0`/`1.26.6`, agent/skill counts were stale, and the `rust-arch-analyst` agent plus `arch-inspect` skill were missing entirely).
  - Version badges bumped to `1.36.0`.
  - Agent count corrected from 13 to 14; added the missing `rust-arch-analyst` agent description and its use case.
  - Skill count corrected from 16 to 18; added the missing `arch-inspect` skill section and the `rust-modern-apis` bullet in the root README's skill list.
  - `continuous-improvement` skill docs updated to include the `arch`/`full` focus values and `rust-arch-analyst` as a spawned agent.
  - `rust-modern-apis` references updated from `1.89–1.96` to `1.89–1.97`, with two new trigger-table rows for the 1.97 bit-manipulation methods (`isolate_highest_one`, `bit_width`).

## [1.36.0] - 2026-07-09

### Added

- `rust-modern-apis` skill: coverage extended to **Rust 1.97** (released 2026-07-09). The headline additions are the integer bit-manipulation methods, now documented as trigger-table entries and in `references/arithmetic.md`:
  - `isolate_highest_one` / `isolate_lowest_one` — keep only the most / least significant set bit (replaces `1 << (BITS - 1 - x.leading_zeros())` and `x & x.wrapping_neg()`).
  - `highest_one` / `lowest_one` — index of the highest / lowest set bit (`Option<u32>` on plain integers, plain `u32` on `NonZero`).
  - `bit_width` — minimum bits needed to represent the value (replaces `BITS - x.leading_zeros()`).
  - All five are `const fn`, stabilized on every integer type and its `NonZero` equivalent.
  - Added a `**MSRV 1.97+**` line to the version→MSRV gate list.
- `references/changelog.md`: new `## Rust 1.97 (2026-07-09)` section covering the `pin!` deref-coercion soundness fix, v0 symbol mangling by default, `char::is_control` const, the `build.warnings` and `resolver.lockfile-path` Cargo configs, `cargo clean --target-dir` guardrail, rustdoc `--emit` / `--remap-path-prefix`, and the associated compatibility notes.

### Changed

- `rust-modern-apis` skill frontmatter and heading extended from the 1.89–1.96 range to **1.89–1.97** (August 2025 – July 2026); added the hand-rolled bit-manipulation idiom to the proactive-trigger list.
- Plugin and marketplace manifests: version bumped to `1.36.0`; descriptions and keywords updated to reference Rust 1.97.

## [1.35.0] - 2026-07-05

### Changed

- `rust-developer` agent: prompt hardened with process-level quality controls. Generic "be careful / don't make mistakes" exhortations demonstrably do not reduce defects; these sections replace them with verification loops the agent must execute:
  - **Grounding Rules** — never modify a file not read in this session; never call a dependency API from memory (check the crate version in `Cargo.toml`, then verify the signature via `cargo doc`/docs.rs/compiler); ambiguous requirements get an explicit `// ASSUMPTION:` marker at the code site plus a handoff entry instead of silently invented behavior.
  - **Incremental Verification** — `cargo check` after each logical unit (function, impl block, module); never accumulate more than ~100 lines of unverified code.
  - **Bug Fixes: Regression Test First** — reproduce the bug with a failing test before fixing; the passing test defines "fixed" and stays in the suite as a regression guard.
  - **Never Weaken Checks** — failing checks are fixed in code, never bypassed: no deleting/`#[ignore]`-ing/loosening tests, no `#[allow(...)]` to silence lints, no hardcoded expected values, no `let _ =`/`.ok()` error discarding. A check that cannot pass honestly must surface as a `status: blocked` handoff, not a fake green.
  - **Self-Review Before Handoff** — re-read the full `git diff` against the Anti-patterns list before handing off.
  - Anti-patterns list extended with the check-weakening, unjustified-`#[allow]`, and unverified-API entries.

### Fixed

- `rust-developer` agent tools: the prompt mandated actions its allowlist could not perform. The DRY policy instructs `Grep`/`Glob` searches but neither tool was granted; the mandatory handoff protocol needs `date`, `mkdir`, `cat`, `awk`, none of which match `Bash(cargo *)`/`Bash(rustc *)`; every edit required a whole-file `Write` rewrite (no `Edit`); and the agent could not inspect its own diff (no `git`). Added `Edit`, `Grep`, `Glob`, `Bash(git *)`, `Bash(date *)`, `Bash(mkdir *)`, `Bash(cat *)`, `Bash(awk *)`.

## [1.34.0] - 2026-07-01

### Fixed

- Team-orchestration skills (`team-develop`, `team-debug`, `continuous-improvement`) aligned with the current Claude Code agent-teams API (official docs as of 2026-06; the underlying behavior changed in Claude Code v2.1.178). The skills previously called tools and used message shapes that no longer exist, so a real team run would fail at the first `TeamCreate`:
  - **Removed all `TeamCreate` / `TeamDelete` calls** — both tools were removed from Claude Code. Teams now form implicitly when the lead spawns the first teammate, and the team's shared directories are cleaned up automatically when the session ends. Dropped `TeamCreate`/`TeamDelete` from every `ToolSearch("select:...")` load list and replaced the "Team Setup" steps with an implicit-team note in `team-develop/SKILL.md`, `team-debug/SKILL.md`, `continuous-improvement/SKILL.md`, and both `references/team-workflow.md`.
  - **Removed the deprecated `team_name` parameter** from every `Agent(...)` spawn call (~31 sites). It is accepted but ignored by the current Agent tool — the session has a single implicit team.
  - **Corrected `SendMessage` call syntax** across all team skills: the tool takes `to` + `message` + `summary`, not the previous `type: "message"` / `content:` / `recipient:` shape. Teammate→lead messages now address the lead as `to: "main"` (was `to: "team-lead"` / `to: "ci-lead"`, which are not addressable recipients). Shutdown handshakes now use the structured forms `message: {type: "shutdown_request", reason}` and `message: {type: "shutdown_response", request_id, approve}`.
  - **Removed the non-existent "broadcast" message type** from both `communication-protocol.md` references — the current `SendMessage` delivers to one recipient; reach several teammates by sending one message each.
  - **Removed the now-unfillable `{team-name}` substitution** from teammate spawn templates (the team name is session-derived and auto-generated). The teammate-discovery config path `~/.claude/teams/{team-name}/config.json` is unchanged — it is still valid per the docs.
- `README.md`: updated the continuous-improvement workflow line to drop `TeamCreate` / `team_name` / `TeamDelete`.

### Notes

- Verified against the official Claude Code sub-agents, agent-teams, and skills documentation (code.claude.com/docs). All `SKILL.md` frontmatter fields used in the plugin (`name`, `description`, `argument-hint`, `allowed-tools`, `disable-model-invocation`, `effort`) were confirmed valid against the current skills frontmatter spec — no frontmatter changes were required.

## [1.33.0] - 2026-06-04

### Changed

- `team-develop` skill: the mandatory implementation-critic validation gate (`impl-critic` — adversarial critique of the implementation by `rust-critic`, report-only, on the validation step **after** the developer and **before** code review) is now enforced in **every chain where `rust-developer` writes code**, not just the New Feature pipeline. Added a `validate-critique` task (owner `impl-critic`) to the **Bug Fix, Refactoring, Security, Dependency Bump, and Performance** chains — updated each chain's task table, dependency graph (`review` now blocks on `validate-critique`), and spawn order. The critic runs in parallel with the existing validators where a validation phase already exists (Bug Fix/Refactoring alongside `tester`; Dependency Bump alongside `security`+`tester`; Performance alongside `perf verify`+`tester`) and sequentially before review in the Security chain (which previously had no validation phase). Previously only the full New Feature pipeline ran an implementation critic; the reduced chains skipped it — Bug Fix and Refactoring did so explicitly ("No critic") — leaving five code-writing chains with no adversarial review of the implementation before merge.

### Added

- `team-develop` skill: explicit **"Mandatory critic gate"** rule in the Workflow Templates section. States that any chain with a `rust-developer` phase must run an `impl-critic` after the developer and before code review, and that the no-developer chains (Documentation, CI/CD, Spec-Driven) are exempt because they produce no implementation code.

### Fixed

- `team-develop` skill: corrected the Workflow Templates intro that described "the three reduced chains below" — the count was stale.

## [1.32.0] - 2026-06-04

### Changed

- `rust-arch-analyst` agent: `effort` raised from `medium` to **`high`**. As a read-only continuous-improvement agent, its job is deep structural reasoning — detecting type-system anti-patterns, DRY violations, API naming issues, and async concurrency defects — which benefits from extended thinking. `high` is also Sonnet 4.6's default effort, so the previous `medium` was actively suppressing reasoning below baseline on the most analytical role of the cycle. This aligns all three continuous-improvement agents (`rust-live-tester`, `rust-researcher`, `rust-arch-analyst`) at `effort: high`.

### Notes

- Effort policy clarified and made consistent across the fleet: the three read-only continuous-improvement agents (`rust-live-tester`, `rust-researcher`, `rust-arch-analyst`) run at `effort: high` for deep analysis; the code-writing team-develop agents (`rust-developer`, `rust-testing-engineer`, `rust-performance-engineer`, `rust-code-reviewer`, `rust-cicd-devops`, `rust-debugger`) run at `medium` to trim cost below Sonnet 4.6's `high` default; the reasoning-critical Opus roles (`rust-architect`, `rust-critic`, `rust-security-maintenance`) run at `high`. This supersedes the 1.31.0 note that described Sonnet agents as uniformly `medium`.

## [1.31.0] - 2026-05-29

### Changed

- `rust-architect` and `rust-critic` agents: model pinned from the outdated `claude-opus-4-6` to **`claude-opus-4-8`**. Both are reasoning-heavy roles, and the 4.6→4.8 jump lifts SWE-bench Verified from ~80.8% to 88.6% at the **same** $5/$25 per-MTok price, with a reported ~4x reduction in unreported code flaws — directly relevant to architecture design and adversarial critique. `effort: high` retained (the Opus default). The previous hard-coded `4-6` had frozen these two agents on an old version while the rest of the fleet tracked aliases.
- `rust-security-maintenance` agent: model upgraded from `sonnet` to **`claude-opus-4-8`**. Security review is high-stakes (unsafe code, cryptography, auth, external input validation) where the cost of a missed vulnerability outweighs the higher token cost; Opus 4.8's reduced unreported-flaw rate applies directly. This raises the per-run cost of security passes (~2x vs Sonnet on output, partly offset by prompt caching) — an intentional quality/cost trade for this role. `effort: high` retained, now matching the Opus default. Brings the agent's manifest in line with the README, which already documented it as `opus`.

### Notes

- The 12 other agents remain on `sonnet`/`haiku` aliases. Sonnet 4.6 (79.6% SWE-bench Verified) is a strong cost/quality fit for routine implementation, testing, review, and read-only analysis roles; promoting them to Opus would roughly double cost for a marginal quality gain. Effort levels vary by role: most Sonnet agents run `medium` (below Sonnet 4.6's `high` default) to trim cost, while the read-only continuous-improvement agents `rust-live-tester` and `rust-researcher` run `high`. Opus reasoning roles run `high` (the Opus default).

## [1.30.1] - 2026-05-29

### Added

- `rust-modern-apis` skill: full coverage of **Rust 1.96 (2026-05-28)**. Updated frontmatter description and scope (1.89–1.96). Trigger table extended with three new patterns: `assert!(matches!(..))` / manual match-panic test scaffolding → `assert_matches!`, `LazyLock::new(|| value)` for already-computed values → `LazyLock::from` / `LazyCell::from`, and `std::ops::Range` fields blocking `#[derive(Copy)]` → `core::range::Range`. New `MSRV 1.96+` row in the MSRV gate.
- `rust-modern-apis` references/`assertions.md`: new reference file documenting `assert_matches!` / `debug_assert_matches!` — module path `core`/`std::assert_matches`, deliberately not in the prelude, before/after vs `assert!(matches!(..))`, `Debug`-on-failure output, guard and custom-message forms, and MSRV guidance.
- `rust-modern-apis` references/`changelog.md`: new "Rust 1.96 (2026-05-28)" section grouped by Language / Stabilized APIs / Compiler / Cargo / Security / Compatibility notes. Sources linked to releases.rs and the official release blog.
- `rust-modern-apis` references/`sync.md`: new section on `From<T> for LazyCell<T>` / `LazyLock<T>` — wrapping an already-computed value with no init closure.
- `rust-modern-apis` references/`iterators.md`: new section on `core::range` Copy-able range types (`Range`/`RangeFrom`/`RangeToInclusive` plus their iterators, RFC 3550) and `NonZero` range iteration.
- `rust-modern-apis` references/`compiler-cargo.md`: 1.96 minimum external LLVM 21, Cargo dependency with simultaneous git + alternate-registry source, `target.'cfg(..)'.rustdocflags`, and the CVE-2026-5222 / CVE-2026-5223 security note.

### Changed

- Metadata version-range references updated from 1.89–1.94 to 1.89–1.96 across `plugin.json`, `.claude-plugin/marketplace.json`, `rust-code/README.md`, and `agents/15-rust-arch-analyst.md` (these had lagged since the 1.95 coverage). The `rust-1-94` keyword in `plugin.json` was renamed to `rust-1-96`.

## [1.30.0] - 2026-05-18

### Added

- `team-develop` skill: new **`spec-driven`** task classification and matching workflow chain `architect → critic → sdd → reviewer → commit-spec → follow-up issue`. Design-only mode: no implementation code is produced; the chain outputs a versioned spec package under `specs/{feature-slug}/` plus a GitHub issue that hands the spec off to a future implementation pass.
- `team-develop` skill: Step 0 classification table extended with the `spec-driven` row. Triggers include "spec", "specification", "design doc", "RFC", "proposal", "BRD", "SRS", "NFR", "blueprint", "feasibility", "design only", "spec only", "research before implementing", "deep design", "draft a spec", "produce a spec".
- `team-develop` skill: Mixed-Signal Rule updated — `spec-driven` sits outside the light→heavy chain order; when both `spec-driven` and `new-feature` fit, the lead asks the user to choose between "spec now, code later" and "one combined PR".
- `team-develop` skill: Escalation Rule extended to cover bidirectional scope changes — upgrade to `spec-driven` when the architect cannot collapse the design in one pass, and downgrade `spec-driven` → `new-feature` when sdd reports the scope is small enough to implement directly without a written spec.
- `team-develop` skill: spec-driven workflow defines a code-ownership override (no source edits — only sdd writes spec artifacts, only team-lead commits and opens issues), a dedicated commit message template, and a `gh issue create` template that links the spec commit, lists testable acceptance criteria, and recommends `/rust-agents:team-develop new-feature` as the follow-up chain.
- `team-develop` skill: spec-driven fix-review cycle routes fix messages to `sdd` (not `developer`); reviewer focuses on spec completeness, traceability (BRD→SRS→spec→tasks), measurable NFRs, and well-formed YAML rather than code quality.

### Changed

- `team-develop` skill: intro note about pre-existing specs rewritten — `spec-driven` is now the canonical way to produce a spec from team-develop; standalone `/rust-agents:sdd` is reserved for non-team use; the legacy `.local/specs/` convention still works for the `new-feature` chain.

## [1.29.2] - 2026-05-16

### Added

- `rust-testing-engineer` agent: new **Redundancy Audit** responsibility. Agent now sweeps existing test suites for: exact duplicates, parametric duplicates (N tests differing only in input values), subset duplicates, property-test overlap with unit tests, tests of the stdlib or the mock itself, placeholder / smoke tests, coverage-equivalent unit ↔ integration pairs, and oversized fixtures. Triggers in three cases — validating existing code, before adding a new test (duplication check), and explicit `audit-mode` request from the user.
- `rust-testing-engineer` agent: detection process documented around the existing toolchain — `cargo nextest list` enumeration, name-pattern clustering, body comparison via `Read`, property-vs-unit cross-check, `cargo llvm-cov` coverage diff for uncertain cases, and per-test timing via `--message-format libtest-json`. No new tools required.
- `rust-testing-engineer` agent: handoff frontmatter now carries a `redundancy` block (`total_tests`, `redundant`, `candidates_for_review`, `estimated_ci_savings_ms`); body groups findings by file with `file:line — test_name [type]` + evidence + recommendation lines.
- `rust-testing-engineer` agent: new audit-mode workflow chain documented in Coordination — `user "audit tests" → tester (audit-mode) → developer (applies deletions) → reviewer (verifies nothing important removed) → commit`.

### Changed

- `rust-testing-engineer` agent: frontmatter description extended with audit triggers ("audit tests", "reduce CI time", "cleanup test suite", "audit-mode").
- `rust-testing-engineer` agent: Anti-Patterns section extended with five new entries covering the redundancy categories.
- `rust-testing-engineer` agent: Coordination "When Called After Another Agent" table now flags the redundancy-check focus for each upstream agent — except `rust-debugger`, where regression-test overlap is explicitly preserved as documentary value.

### Notes

- Removal policy unchanged: tester does NOT delete tests. In team-develop chains the developer applies deletions in the next fix pass; in standalone use the user (or a spawned `rust-developer`) applies them. Tester tools remain `Read`, `Skill`, `Write`, `Bash(cargo *)`, `Bash(cargo-nextest *)`, `Bash(cargo-llvm-cov *)`, `Bash(git *)` — no `Edit`, no `rg`/`grep`/`find`.

## [1.29.1] - 2026-05-16

### Added

- `rust-modern-apis` skill: full coverage of **Rust 1.95 (2026-04-16)**. Updated frontmatter description and scope (1.89–1.95). Trigger table extended with six new patterns: atomic `compare_exchange` loops → `AtomicPtr/Bool/Isize/Usize::update`/`try_update`, integer-to-bool matching → `bool::try_from(n)`, `cfg_if` crate → `core::cfg_select!`, manual `#[cold]` paths → `core::hint::cold_path()`, nested matches with optional binding → `if let` guards on match arms, `unsafe { &*ptr }` → `<*const T>::as_ref_unchecked` / `<*mut T>::as_mut_unchecked`. New `MSRV 1.95+` row in the MSRV gate listing all 1.95 stabilizations.
- `rust-modern-apis` references/`changelog.md`: new "Rust 1.95 (2026-04-16)" section grouped by Language / Stabilized APIs / Compiler / Platform support / Performance and tools / Compatibility notes. Source link to `releases.rs/docs/1.95.0/` included.
- `rust-modern-apis` references/`sync.md`: new section on atomic `update`/`try_update` with before/after CAS-loop example, ordering semantics, "when to prefer" notes, and the explicit list of unsupported types (`AtomicI*` / `AtomicU*` with explicit widths).
- `rust-modern-apis` references/`arithmetic.md`: new section on `bool: TryFrom<{integer}>` with use-case guidance (wire-format decoding vs. C-style truthiness) and zero-cost error type note.

## [1.29.0] - 2026-05-16

### Added

- `team-develop` skill: **Step 0 task classification** with user confirmation. Before any team setup, the lead inspects `$ARGUMENTS`, maps it to one of eight chains via a signal table, and asks the user to confirm. The full pipeline is no longer the silent default.
- `team-develop` skill: **seven reduced workflows** with explicit task graphs, dependency setups, and spawn order:
  - **Bug Fix**: `debugger → developer → tester → reviewer → commit`. No architect/critic/perf/security validators.
  - **Refactoring**: `architect (lite) → developer → tester → reviewer → commit`. Critic and perf/security validators dropped since behavior is preserved.
  - **Security**: `security → developer → reviewer → commit`. Security agent leads (analysis only); developer applies fixes.
  - **Documentation**: `tech-writer → reviewer → commit`. tech-writer (not developer) owns the change; doctests verified when rustdoc on `pub` items is touched.
  - **Dependency Bump**: `developer → parallel(security, tester) → reviewer → commit`. Security audit mandatory for new RUSTSEC advisories; full test suite required.
  - **Performance**: `perf → developer → parallel(perf-verify, tester) → reviewer → commit`. perf engineer leads AND re-measures; commit includes before/after numbers.
  - **CI/CD**: `cicd → reviewer → commit`. CI/CD engineer edits workflows/configs directly; no Rust agents involved.
- `team-develop` skill: each chain can **drop its lead agent** (debugger/architect/security/perf) when the user's task already names the root cause, refactor scope, CVE, or hot path — start from developer in the matching chain.
- `team-develop` skill: **Mixed-Signal Rule** for tasks hitting multiple classification rows. Pick by goal verb (outcome), not means; tie-break by heavier chain via explicit weight ordering (`docs < ci-cd < dependency < bug-fix < refactoring < performance < security < new-feature`); otherwise ask user.
- `team-develop` skill: **Escalation Rule** for chain-breaking discoveries mid-flight. Lead stops the chain, shuts down idle agents, summarizes the finding, and proposes upgrade to a heavier chain — never silently morphs scope.

### Changed

- `team-develop` skill: the previous "Workflow Templates" one-liner list at the SKILL footer is replaced by full subsections per chain that reuse Steps 8–10 (fix-review cycle, commit, shutdown) without duplicating them. The full pipeline (Steps 1–10) is now explicitly reserved for `new-feature` classification.

## [1.28.6] - 2026-05-13

### Fixed

- `team-develop` skill: developer and reviewer agent spawn prompts now explicitly call their mandatory startup skills (`rust-modern-apis`) after handoff. Previously, the team communication template's `BEFORE any other work, call rust-agent-handoff` instruction silently suppressed additional skill calls defined in agent definitions.
- `team-debug` skill: live-tester spawn prompt now explicitly calls `live-testing` skill after handoff; reviewer spawn prompt now explicitly calls `rust-modern-apis` before consolidating findings.

## [1.28.5] - 2026-05-13

### Changed

- `arch-inspect` skill: full rewrite of the audit checklist. Type safety promoted to primary principle with explicit goal "make illegal states unrepresentable". Added three new audit categories: Modularity (crate/module boundaries, visibility, workspace structure), Testability (trait-based deps, Clock abstraction, global state, test module structure), Readability (function length, single-letter bindings, comment quality). Existing categories expanded: type system now covers newtypes, typestate opportunities, unsafe SAFETY comments; DRY adds redundant trait detection; async adds tokio::spawn handle leak. Triage table updated to include all six categories. Focus table extended with `modularity`, `testability`, `readability` values.

## [1.28.4] - 2026-05-13

### Added

- New agent `rust-arch-analyst` (sonnet + medium effort, read-only): audits existing codebases for type system anti-patterns, DRY violations, API naming violations, workspace structure issues, and async concurrency defects. Files GitHub issues for findings. Designed for CI inspection cycles, not new feature design.
- New skill `arch-inspect`: audit protocol containing the full checklist, triage rules, and issue filing instructions. Called by `rust-arch-analyst` at startup via `Skill(...)`. Can also be invoked directly as `/arch-inspect [focus]` to run the audit in the current session without spawning a subagent.

### Changed

- `continuous-improvement` skill: replaced `rust-architect` (opus + high effort) with `rust-arch-analyst` (sonnet + medium) for the `architecture` and `full` CI phases. The heavy architect agent is for designing new systems; the analyst is purpose-built for reviewing existing code. Agent spawn prompt simplified — audit checklist now lives in the agent definition itself.

## [1.28.3] - 2026-05-13

### Changed

- `continuous-improvement` skill: added `rust-architect` as a third agent for code quality and architecture review. New focus value `architecture` spawns the architect alone; `full` now runs rust-researcher and rust-architect in parallel after rust-live-tester. The architect performs a READ-ONLY pass scanning for type system anti-patterns, DRY violations at architecture level, API naming violations, workspace structure issues, async concurrency problems, and inline comment quality. Each finding is filed as a GitHub issue with `architecture` or `code-quality` label. Journal template extended with an Architecture & Code Quality section; cycle summary includes anti-pattern counts by category and top structural concern.

## [1.28.2] - 2026-05-06

### Fixed

- All 12 agents: added `Skill` to `tools:` frontmatter — without it the `Skill(...)` tool calls in startup protocols were silently unavailable in spawned agent contexts.
- `rust-developer`, `rust-code-reviewer`: swapped startup protocol order so `rust-modern-apis` loads first (step 1) and `rust-agent-handoff` second (step 2). Previously `rust-modern-apis` was step 2 and was frequently skipped after the handoff context loaded.

## [1.28.1] - 2026-05-05

### Changed

- `continuous-improvement` skill: replaced single `journal.md` with rotating per-cycle files `journal/ci-NNN.md` (one file per cycle, three-digit zero-padded counter). File is created in Step 0 before agents start; path is passed to agents via `{journal-path}` in the team prompt; agents append Findings rows in real-time; Step 3 completes the Summary sections. Each file includes a Playbooks section with links to `.local/testing/playbooks/`, `competitive-parity.md`, and `regressions.md`. References updated in `sdd-integration.md` (CI, live-testing, research-protocol copies), `issue-management.md`, and `testing-methodology.md` (CI and live-testing copies). `init-project` scaffold: `journal.md` creation replaced with `mkdir -p .local/testing/journal/`; `templates.md` updated to document the new format.

## [1.28.0] - 2026-05-05

### Changed

- `rust-architect` agent: pinned `model: claude-opus-4-6` (was `opus` alias resolving to Opus 4.7). Same per-token price, but Opus 4.6 uses the previous tokenizer — Opus 4.7 may consume up to 35% more tokens for the same content. Effort stays `high` (intelligence-sensitive role: type-driven design, GATs, sealed traits, typestate).
- `rust-critic` agent: pinned `model: claude-opus-4-6`, raised `effort: medium` → `high`. The critic's role is explicitly adversarial reasoning across eight dimensions (assumption audit, counterexample hunt, scalability stress, etc.) — `medium` ("trade off some intelligence") contradicted the role. `high` is the documented minimum for intelligence-sensitive work; pinning to 4.6 offsets the cost.
- `rust-security-maintenance` agent: switched `model: opus` → `sonnet`, raised `effort: medium` → `high`. The prompt is largely procedural (cargo-deny, gitleaks, validation snippets) where Sonnet 4.6 is sufficient; `high` effort improves quality over the prior `medium` while reducing per-token price by ~40%.

### Token Economics

For a typical team-develop run with one architect + one critic + one security pass, the change cuts Opus token consumption per invocation by ~20–25% (tokenizer delta) for architect and critic, and shifts security from Opus to Sonnet (~1.67× cheaper per token). On Pro/Max subscription plans this directly relieves the weekly/5-hour budget; on the API the saving is direct dollar value. No agent contract or coordination chain changed.

## [1.27.0] - 2026-05-01

### Changed

- `rust-agent-handoff` skill: trimmed from 238 to 94 lines (–60%) — removed redundant ASCII diagrams, verbose bash snippets, and duplicated Communication Model section; kept frontmatter schema, agent suffix table, status values, on-startup and before-finishing protocols, parallel-merge handling. The skill loads in every agent invocation, so this is the largest per-run token win.
- `team-debug` and `team-develop` skills: compressed embedded Team Communication Template from ~30 lines to ~12 lines — drops repeated boilerplate from every Agent() spawn; full routing matrices remain in `references/communication-protocol.md` for agents that need them.
- `rust-developer` agent: trimmed from 587 to 151 lines (–74%) — removed inline code examples for async combinators, builders, newtypes, iterators, error handling, and documentation standards (already in model weights); kept DRY policy, Scope Discipline, Out-of-Scope Findings handoff format, Technical Debt Markers, Inline Comments Policy, and Pre-Commit Checks.
- `rust-architect` agent: trimmed from 490 to 227 lines (–54%) — removed inline code examples for newtypes, GATs, sealed traits, PhantomData, typestate, and async combinators; kept Project Scale Classification, Type System Decisions, Workspace Architecture rules, Async Concurrency Architecture table, Edition 2024 considerations, and Pre-Implementation Checklist.
- `rust-debugger` agent: trimmed from 464 to 170 lines (–63%) — removed borrow-checker / lifetime / lldb / gdb / tokio-console / memory-debugging code examples; kept full Root Cause → Prevention Protocol (decision tree, prevention techniques, summary checklist) introduced in 1.26.7, plus Compilation Errors as a compact table.
- `rust-performance-engineer` agent: trimmed from 424 to 156 lines (–63%) — removed long stream / join / timeout / allocation code examples; kept macOS-specific build optimizations (sccache, XProtect), profile.release config, concurrency tuning rules table, and stream combinator selection table.

### Token Economics

Estimated savings per team-develop run (mixed Opus + Sonnet, ~11 agent invocations):

- handoff skill: ~1.7K tokens × 11 = ~18.7K
- communication template: ~420 tokens × 11 = ~4.6K
- trimmed agents (developer, architect, debugger, performance): ~6K total per affected invocation

Total: ~25–30K input tokens saved per team-develop run with no behavioral changes. All agent contracts (handoff schema, code ownership rules, coordination chains) are preserved.

## [1.26.7] - 2026-04-26

### Changed

- `rust-debugger` agent: added **Root Cause → Prevention Protocol** section — after identifying the root cause the agent now assesses structural fixes that eliminate the entire bug class at compile time; includes decision tree, typestate pattern, newtype wrappers, PhantomData markers, sealed enums, smart constructors, builder pattern, and ownership redesign; mandates a **Prevention** section in the handoff file

## [1.26.6] - 2026-04-25

### Changed

- `rust-critic` agent: critique process now anchors to the task goal before applying dimensions — each finding must pass the filter "does this threaten the task goal?"; findings unrelated to the goal are capped at MINOR
- `rust-critic` agent: deferral recommendations now require a **Deferred Items** section in the handoff with concrete `// TODO(critic): ...` markers; verbal-only deferral notes are prohibited
- `rust-agent-handoff` critic schema: added **Deferred Items** output section (id, description, reason, TODO marker) for functionality the critic recommends not implementing now

## [1.26.5] - 2026-04-19

### Changed

- `team-debug` skill: added `rust-live-tester` to the investigation phase — spawned in parallel with `rust-debugger` when symptoms involve runtime behavior (panics, crashes, wrong output, flaky tests, async deadlocks); all review agents receive both static and runtime handoffs
- `team-debug` skill: removed `rust-critic` from the review phase — adversarial signal is now provided by the two independent investigation agents (static vs. runtime) and their potential divergence
- `team-debug` skill: made `rust-architect` review conditional — spawned only when symptoms mention recurring/systemic/design issues, or when investigation handoffs explicitly flag an architectural concern; otherwise skipped with task marked completed and removed from consolidate blockers

## [1.26.4] - 2026-04-19

### Changed

- `continuous-improvement` skill: upgraded orchestration to use agent teams — adds `TeamCreate`/`TeamDelete`, `TaskCreate`/`TaskUpdate`, and `SendMessage` for peer-to-peer control; agents now run under a named team with task tracking and proper shutdown handshake

## [1.26.3] - 2026-04-19

### Added

- `rust-live-tester` agent (agent 12): new specialist focused exclusively on live binary execution, anomaly detection, coverage tracking, and cross-interface consistency; uses the new `live-testing` skill
- `rust-researcher` agent (agent 14): new specialist focused on dependency monitoring, security advisories, research & innovation, and competitive parity; uses the new `research-protocol` skill
- `live-testing` skill: authoritative execution guide for rust-live-tester — sync, project discovery, live testing phases, anomaly classification, issue filing; carries dedicated copies of testing-methodology, issue-management, and sdd-integration references
- `research-protocol` skill: authoritative guide for rust-researcher — dependency monitoring, research & innovation, competitive parity; carries dedicated copies of research-protocol, issue-management, and sdd-integration references

### Changed

- `continuous-improvement` skill: refactored from a monolithic cycle into an orchestrator that spawns `rust-live-tester` and `rust-researcher` as sub-agents based on the requested focus (`testing`, `research`, `dependencies`, `parity`, `full`); produces a consolidated cycle summary after both agents complete
- `rust-developer` agent: added Scope Discipline section — developer never creates GitHub issues; out-of-scope findings are recorded in handoff under "Out-of-Scope Findings" with BLOCKER/NON-BLOCKER classification and suggested action; the code reviewer owns all triage decisions

### Removed

- `rust-ci-analyst` agent: replaced by the `rust-live-tester` + `rust-researcher` pair with clearer role boundaries

## [1.26.1] - 2026-04-17

### Changed

- `rust-code-reviewer` agent: added Issue Triage Decision section — after collecting findings the agent explicitly decides what to fix in-PR vs. defer; deferred items are filed as GitHub issues via `gh issue create` with structured body and label; issue URLs are reported in the review summary
- `rust-code-reviewer` agent: added `Bash(gh *)` to the tool allowlist to enable GitHub issue creation
- `rust-developer` and `rust-code-reviewer` agents now explicitly call `rust-modern-apis` skill as step 2 of the Startup Protocol, ensuring the trigger pattern table is loaded into working memory at the start of every session

## [1.26.0] - 2026-04-17

### Added

- `rust-modern-apis` skill: lookup table for stable Rust APIs added in 1.89–1.94; covers strings, paths, networking, arithmetic, iterators, collections, slices, I/O, sync, formatting, and results domains
- `rust-modern-apis` wired into `rust-developer` and `rust-code-reviewer` agents by default — proactively suggests modern replacements when trigger patterns are detected in code

## [1.25.2] - 2026-04-15

### Changed

- `team-debug` skill: added Step 3.5 Live Reproduction — when the debugger's handoff indicates that the root cause requires live testing, `rust-ci-analyst` is spawned to attempt reproduction following the continuous improvement protocol; result (confirmed / not reproduced / intermittent) is propagated to all parallel reviewers and included in the final report

## [1.25.1] - 2026-04-14

### Added

- `team-debug` skill: new multi-agent debugging workflow — debugger investigates root cause, parallel review by architect, critic, security, and conditionally performance engineer, code reviewer consolidates findings, debugger applies fixes, results presented to user for issue/epic creation and handoff to `team-develop`

### Changed

- `rust-team` skill renamed to `team-develop` for naming clarity and consistency with the new `team-debug` skill

## [1.24.1] - 2026-04-12

### Changed

- `continuous-improvement` skill: SDD agent is now invoked before filing GitHub issues for all non-trivial findings (P0–P2 bugs, enhancements, research/parity gaps)
  - Added Phase 3.5 Spec Creation step in `SKILL.md` — spawns `sdd` agent with full finding context before filing
  - Phase 5 Research & Parity updated: each research finding gets a spec before the issue is filed
  - `references/issue-management.md`: step 4 in Filing Protocol now mandates spec creation above threshold
  - `references/research-protocol.md`: SDD invocation step added before duplicate check
  - New `references/sdd-integration.md`: complete protocol — threshold table, non-interactive invocation template, spec naming convention, output contract, issue body template with spec reference

## [1.24.0] - 2026-04-12

### Added

- `spec-from-stream` skill: transforms stream-of-consciousness product descriptions into structured business requirements documents — BRD, SRS (ISO/IEC/IEEE 29148:2018), NFR (ISO/IEC 25010:2011), all formatted as Obsidian notes with full cross-linking
  - `references/brd-template.md`: Business Requirements Document template
  - `references/srs-template.md`: Software Requirements Specification template (ISO/IEC/IEEE 29148:2018)
  - `references/nfr-template.md`: Non-Functional Requirements template (ISO/IEC 25010:2011)
  - `references/question-bank.md`: guided gap-filling question bank with stop-signal detection
  - `references/vault-template.md`: Zettelkasten decomposition instructions for spec documents

### Removed

- `rust-team` skill: SDD agent step removed from the orchestration workflow — SDD is now a prerequisite step that must be run by the user **before** launching rust-team, not embedded inside it. Added prerequisite note to the skill. Updated dependency chain: developer now unblocks after critic (was: after sdd).

### Changed

- `sdd` agent: expanded from a formatting-only specialist to a full-cycle SDD orchestrator
  - Now covers the complete pipeline: stream-of-consciousness → BRD/SRS/NFR → spec/plan/tasks → knowledge base
  - Added `spec-from-stream` skill dependency
  - Upgraded model from `haiku` to `sonnet`, permission mode set to `acceptEdits`
  - Added routing logic to enter the pipeline at the correct phase based on user input
  - BRD/SRS/NFR artifacts feed directly into spec/plan/tasks generation (Phase B reads Phase A output)
  - Memory section added: agent captures user patterns and domain terms after each phase

## [1.23.2] - 2026-04-11

### Changed

- `rust-team` skill: added SDD agent step (Step 4.5 / Step 2.75) between critic approval and developer spawn — after the architecture critique is approved, the `rust-agents:sdd` agent creates or updates a structured specification in `.local/specs/` before implementation begins
- `rust-team`: updated task dependency chain — `specify` task now sits between `critique` and `implement`, blocking the developer until the spec is ready
- `rust-team`: handoff accumulation chain extended — SDD handoff is passed to all subsequent agents (developer, validators, reviewer)
- `rust-team`: Refactoring workflow template updated to include `critic` and `sdd` steps (`architect → critic → sdd → developer → ...`)

## [1.23.0] - 2026-04-10

### Added

- `obsidian-zettelkasten` skill: format documentation as Obsidian knowledge base using Zettelkasten method — atomic notes, wikilink cross-referencing, Maps of Content, YAML properties, callouts, tag taxonomy
  - `references/obsidian-syntax.md`: complete Obsidian Markdown syntax reference (properties, wikilinks, embeds, callouts, tags, math, Mermaid, HTML)
  - `references/zettelkasten-structure.md`: note types, linking patterns, vault conventions, templates, processing workflow

### Changed

- `sdd` agent: added `obsidian-zettelkasten` skill dependency, all spec artifacts now use Obsidian-flavored Markdown
- `sdd` skill: all templates converted to Obsidian format — YAML frontmatter properties replace blockquote metadata, wikilinks replace plain links, Mermaid replaces ASCII diagrams, callouts replace raw blockquotes, MOC-specs index note added to init phase, Obsidian format check added to review phase. Formatting rules delegated to `obsidian-zettelkasten` (no duplication)
- `rust-architect` agent: removed `sdd` skill dependency and Phase 0 (Specification). Architect produces architectural plans only; specifications are created by the dedicated `sdd` agent

## [1.22.0] - 2026-04-10

- `rust-ci`, `rust-tech-writer` optimise model token usage

## [1.22.0] - 2026-04-07

### Changed

- `rust-team` skill: main session now acts as team lead directly — no separate `rust-teamlead` subagent layer. Fixes teamlead self-implementing instead of delegating.
- `rust-team` skill: fully self-contained — embedded team communication template, spawn instructions, fix-review cycle, report format. No more `cat references/` commands that failed outside plugin directory.
- `solve-issue` skill: step 5 now invokes `rust-team` skill directly instead of spawning `rust-teamlead` subagent.
- All agent spawn templates: corrected `SendMessage` recipient from `"teamlead"` to `"team-lead"` (matches `TEAM_LEAD_NAME` constant in Claude Code source).

### Removed

- `rust-teamlead` agent definition — redundant with the main session acting as team lead.

## [1.21.2] - 2026-04-07

### Fixed

- `solve-issue` skill: step 5 now spawns `rust-agents:rust-teamlead` agent instead of invoking `/rust-agents:rust-team` skill directly — prevents main Claude from acting as orchestrator without teamlead constraints, fixing the issue where teamlead was implementing code itself
- `solve-issue` skill: removed description of `rust-team` internal agent sequence (separation of concerns)
- `triage-and-solve` skill: removed description of `solve-issue` internal steps (separation of concerns)

## [1.21.1] - 2026-04-07

### Changed

- `solve-issue` skill: removed `disable-model-invocation` restriction
- `continuous-improvement` skill: removed `disable-model-invocation` restriction

## [1.21.0] - 2026-04-07

### Added

- `init-project` skill: new `.claude/rules/commits-and-issues.md` rule template — centralizes Conventional Commits 1.0.0 format specification and issue filing protocol in one place
- `rust-teamlead` agent: explicit requirement to follow Conventional Commits 1.0.0 and read `.claude/rules/commits-and-issues.md` before composing commit messages
- `rust-code-reviewer` agent: commit message format added to approval criteria checklist
- `solve-issue` skill: reads `.claude/rules/commits-and-issues.md` when present for commit and issue conventions

### Changed

- `continuous-improvement/references/issue-management.md`: added pointer to canonical `.claude/rules/commits-and-issues.md` to avoid duplication

## [1.20.0] - 2026-04-07

### Added

- `tech-writer` agent (agent 13): autonomous technical writer specializing in user-facing documentation with mdBook, progressive disclosure storytelling
- `mdbook-tech-writer` skill: write, structure, and maintain high-quality technical documentation using mdBook

## [1.19.7] - 2026-04-05

### Changed

- `rust-agent-handoff` skill: handoff format migrated from flat YAML to Markdown+YAML frontmatter (`.yaml` → `.md`)
  - Frontmatter contains only flat scalar routing metadata: `id`, `parent`, `agent`, `status`, `summary`, `next_agent`, `next_task`, `next_priority`
  - New `summary` field in frontmatter: one sentence of what was done — enables ancestor chain traversal via frontmatter-only reads instead of full file reads
  - Body uses free Markdown sections (`## Context`, `## Output`, `## Blockers`, `## Acceptance Criteria`) — eliminates YAML indentation errors in complex output
  - New inline frontmatter passing: agents return frontmatter block in response so parent can route without reading any files
  - New frontmatter-only read command (`awk`) for ancestor chain traversal — reduces token cost for deep chains by ~70%
  - All `references/*.md` rewritten: YAML output schemas replaced with Markdown section templates; domain knowledge preserved

## [1.19.6] - 2026-04-05

### Changed

- All agents: added explicit DRY (Don't Repeat Yourself) guidance to prevent code duplication
  - `rust-developer`: new "DRY" section with mandatory Grep/Glob search before implementing any function, trait, or module; anti-patterns updated
  - `rust-code-reviewer`: DRY violations added as 🟡 IMPORTANT review criterion; new DRY checklist in Code Quality Checklist
  - `rust-architect`: new "DRY at Architecture Level" section — scan for existing abstractions before designing new ones; shared logic must go to core/domain crate
  - `rust-testing-engineer`: new "DRY in Tests" section — shared fixtures in `tests/common/`, reuse mocks, extract repeated setup to helpers
  - `rust-critic`: DRY violations (duplicated logic, copy-pasted error variants) added to "Alternative Hypotheses" red flags

## [1.19.5] - 2026-04-05

### Fixed

- `rust-team` skill: added mandatory reading step at startup — model now explicitly reads `references/team-workflow.md`, `references/communication-protocol.md`, and `references/result-aggregation.md` before proceeding

## [1.19.4] - 2026-04-05

### Fixed

- `rust-teamlead` agent: spawn prompt template in agent definition used ambiguous `run /rust-agent-handoff` — replaced with explicit `Skill(skill: "rust-agents:rust-agent-handoff")` call and step-by-step handoff instructions (timestamp capture, schema reading, YAML write before finishing)
- `rust-teamlead` agent: teamlead's own handoff chain section also used `run /rust-agent-handoff` — replaced with `Skill(...)` call
- All 9 specialist agents (architect, developer, testing, performance, security, reviewer, cicd, debugger, critic): added `# Startup Protocol (MANDATORY)` section with explicit `Skill(skill: "rust-agents:rust-agent-handoff")` call, timestamp capture, schema read, and handoff write instructions — agents previously had the skill listed in frontmatter but no instruction to invoke it

## [1.19.3] - 2026-04-05

### Fixed

- `rust-team` skill: replaced ambiguous `run /rust-agent-handoff` in agent spawn prompts with explicit `Skill(skill: "rust-agents:rust-agent-handoff")` call — agents now correctly load and follow the handoff protocol
- `rust-team` skill: communication-protocol template now includes step-by-step handoff instructions with timestamp capture, schema reading, and mandatory YAML write before finishing

## [1.19.2] - 2026-04-05

### Fixed

- `rust-agent-handoff` skill: corrected `reference/` path typo to `references/` in startup instructions — agents now correctly read agent-specific output schemas
- `rust-agent-handoff` skill: consolidated duplicate `## On Startup` sections into a single ordered sequence to prevent agents from missing timestamp capture or schema reading steps

## [1.19.1] - 2026-04-04

### Changed

- `rust-architect` agent: added Phase 0 (Specification) — create/update spec via `/sdd` skill after analysis when developing new functionality
- `rust-architect` agent: added Specification section to Pre-Implementation Checklist
- `rust-agent-handoff` skill: added `spec` field to architect output schema for propagating spec path through handoff chain
- `rust-agent-handoff` skill: agents now check `output.spec` in handoff chain and read spec before starting work

## [1.19.0] - 2026-04-03

### Added
- `rust-teamlead` agent — team orchestrator for multi-agent collaborative development (merged from rust-team plugin)
- `rust-team` skill — full team workflow with communication protocol, task structure, and result aggregation (merged from rust-team plugin)

## [1.18.0] - 2026-04-03

### Removed
- `rust-lifecycle` skill — use `rust-team` skill instead for full development workflow orchestration

## [1.17.2] - 2026-03-27

### Fixed
- Add `ToolSearch("select:TaskCreate,TaskUpdate,TaskList,TaskGet")` as first step in `rust-lifecycle` workflow-steps.md — task tools are deferred and must be loaded before use; without schema load the LLM emits wrong parameter names (e.g. `id` instead of `taskId`)

## [1.17.1] - 2026-03-26

### Changed
- Replace deprecated `TaskOutput` references with `Read` on task output file path in `rust-lifecycle` skill

## [1.17.0] - 2026-03-21

### Added
- `effort` frontmatter for all agents: `high` for architect (deep architectural reasoning), `medium` for all others (security, critic, developer, testing, performance, cicd, debugger, code-reviewer, sdd)
- `effort` frontmatter for skills: `medium` for sdd, `low` for fast-yaml
- `maxTurns` frontmatter for critic (15) and code-reviewer (20) to prevent unbounded iterations
- `maxTurns` prevents unbounded iterations in review-only agents

## [1.16.0] - 2026-03-17

### Added
- `sdd` agent: Spec-Driven Development specialist for creating structured specifications, technical plans, and implementation task breakdowns
- `sdd` skill: Self-contained SDD workflow with embedded constitution, spec, plan, and tasks templates; supports `init`, `specify`, `plan`, `tasks`, and `review` phases

### Changed
- `rust-architect`: added `sdd` skill to enable structured spec output in SDD format when planning features

## [1.15.4] - 2026-03-13

### Changed
- `rust-architect`: added `ultrathink` directive before the Architecture Decision Framework to trigger extended thinking on architectural decisions
- `rust-critic`: added `ultrathink` step in the Critique Process before applying the eight dimensions to surface non-obvious failure modes
- `rust-debugger`: downgraded model from `opus` to `sonnet` — debugging is iterative tool use, not deep reasoning; sonnet's speed is an advantage

## [1.15.2] - 2026-03-10

### Changed
- `rust-code-reviewer`: downgraded model from `opus` to `sonnet` — review tasks are pattern-based and do not require deep reasoning

## [1.15.1] - 2026-03-04

### Fixed
- `readme-generator` skill: added warning that GitHub callouts (`[!NOTE]`, `[!TIP]`, etc.) render
  as plain blockquotes on PyPI and npm — avoid using them for Python and TypeScript/JavaScript packages

## [1.15.0] - 2026-03-04

### Changed
- `rust-lifecycle` skill: `rust-critic` now runs a second time in the parallel validation phase
  after implementation, alongside `rust-performance-engineer`, `rust-security-maintenance`, and
  `rust-testing-engineer`
- Added `phase-N-validate-critique` task that blocks on `phase-N-implement` and unblocks
  `phase-N-review`, matching the dependency pattern of other validation tasks
- `rust-code-reviewer` now receives the critic's implementation handoff alongside performance,
  security, and testing handoffs for a more complete review context
- Updated workflow diagram and task structure table in `SKILL.md` to reflect the new step

## [1.14.1] - 2026-03-04

### Fixed
- `rust-critic` workflow diagrams: removed square brackets that implied optional invocation; added explicit `(MANDATORY)` marker and `[!IMPORTANT]` callout to enforce mandatory critic step

## [1.14.0] - 2026-03-01

### Changed
- `rust-lifecycle` skill: `rust-critic` is now a mandatory step in the workflow, running after
  every `rust-architect` phase before implementation begins
- Workflow diagram and task table updated to include `phase-N-critique` task between plan and implement
- `phase-N-implement` now blocks on `phase-N-critique`, not on `phase-N-plan` directly
- Added verdict-based branching logic: `critical` and `significant` verdicts force architect redesign
  and critic re-run before implementation can proceed; only `approved` or `minor` unblock implementation
- `workflow-steps.md` updated with full execution guide for the critique phase including verdict handling

## [1.11.0] - 2026-02-09

### Added
- New `rust-release` skill for automated release preparation workflow
  - Supports patch/minor/major semver version bumps
  - Creates release branch, updates all Cargo.toml manifests
  - Finalizes CHANGELOG.md with versioned section and comparison links
  - Refreshes README via `/readme-generator` skill integration
  - Runs pre-release quality checks (fmt, nextest, clippy, build)
  - Creates commit, pushes branch, and opens PR via `gh`
  - Handles both single-crate and workspace projects
  - Reference documentation for changelog format conventions

## [1.10.2] - 2026-02-07

### Added
- JSON → YAML conversion documentation in `fast-yaml` skill
  - Added `fy convert yaml` CLI command documentation
  - Python API examples for JSON → YAML conversion with helper functions
  - Node.js/TypeScript API examples including batch conversion and CLI script
  - Bidirectional conversion patterns for both YAML ↔ JSON directions

### Changed
- Updated `fast-yaml` skill description to include JSON → YAML triggers
- Enhanced Quick Reference table with both conversion directions
- Updated CLI commands reference with comprehensive bidirectional conversion examples

## [1.10.1] - 2026-02-07

### Fixed
- Changed memory scope from `project`/`local` to `user` for all agents to resolve access issues with ~/.claude/ directory

## [1.10.0] - 2026-02-07

### Added
- New `fast-yaml` skill for YAML validation, formatting, and conversion
  - Complete CLI reference with batch processing and parallel execution support
  - Python API documentation with linting and parallel processing capabilities
  - Node.js/TypeScript API reference for modern JavaScript projects
  - YAML 1.2.2 specification guide with migration examples from YAML 1.1
  - Supports validation, formatting, linting, and YAML-to-JSON conversion
  - Triggers on keywords: validate yaml, format yaml, lint yaml, check yaml syntax, convert yaml to json

## [1.9.6] - 2026-02-07

### Added
- Added `memory` frontmatter field to all 8 agents for persistent memory support (introduced in Claude Code v2.1.33)
  - `project` scope for 6 agents: rust-architect, rust-developer, rust-testing-engineer, rust-performance-engineer, rust-security-maintenance, rust-cicd-devops
  - `local` scope for 2 agents: rust-code-reviewer, rust-debugger

### Changed
- Agent frontmatter now includes memory configuration to enable context persistence across sessions

## [1.9.5] - 2026-02-07

### Added
- Feature flags testing strategy in rust-cicd-devops agent
- Comprehensive CI/CD workflow examples for testing with different feature combinations

## Earlier versions

See git history for changes in versions 1.9.4 and earlier.
