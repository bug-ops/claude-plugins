# dev-agents

[![Version](https://img.shields.io/badge/version-4.5.0-blue)](https://github.com/bug-ops/claude-plugins)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Stacks](https://img.shields.io/badge/stacks-Rust%20%7C%20TypeScript%20%7C%20Python%20%7C%20Go%20%7C%20Luau%20%7C%20Lean-orange)](#stack-profiles)

Language-agnostic development agents for Claude Code, with stack profiles for Rust, TypeScript/JavaScript, Python, Go, Luau/Lua (including Roblox), and Lean 4. Agents carry the process — design, implementation, testing, review, security, CI/CD, debugging, continuous improvement; the `stack` skill supplies the language rules each role applies. Polyglot repositories get every matching profile.

Formerly `rust-agents` (1.x) — see [Migrating from rust-agents 1.x](#migrating-from-rust-agents-1x).

## Features

- **15 specialized agents** covering the entire development lifecycle including continuous improvement and technical writing
- **Stack profiles** — `stack` skill detects Rust, TypeScript, Python, Go, Luau/Lua, Lean 4, or any combination, and loads per-role language rules (toolchain commands, idioms, anti-patterns, checklists) and the cross-profile post-quantum cryptography and language-server rules; adding a language is adding one references directory
- **24 productivity skills** for enhanced workflows:
  - **stack** — Stack detection and per-language reference loader; loaded by every agent at startup
  - **team-develop** — Multi-agent development orchestration with peer-to-peer communication
  - **team-debug** — Multi-agent root cause investigation: debugger + live-tester (runtime, conditional) in parallel → security always, architect and perf conditionally → consolidated report → user decides next steps
  - **team-lead** — Shared lead protocol for team-develop, team-debug, and continuous-improvement: tool loading, spawn template, teammate outcomes, shutdown
  - **agent-handoff** — Inter-agent context sharing and teammate rules
  - **solve-issue** — Solve GitHub issues end-to-end via worktree + team-develop
  - **triage-and-solve** — Triage open issues and draft security advisories by priority, group, and solve
  - **github-issues** — GitHub issue mechanics shared by every agent and skill that files or manages issues: capability detection, issue types, relations, statuses, duplicates, artifacts
  - **continuous-improvement** — Orchestrator: spawns live-tester, researcher, arch-analyst, and security-analyst by focus, produces a consolidated cycle summary; `full` ends with a performance-engineer audit, and the `perf` focus runs it alone
  - **live-testing** — Live execution of the built artifact, anomaly detection, coverage tracking, cross-interface testing, bug filing
  - **rex-terminal** — Real-terminal driver loaded automatically by live-tester and debugger (not user-invocable): runs TUI and full-screen apps, REPLs, prompts, interactive debuggers, and long-running servers with a fixed size, keys, and screen capture; uses Rex when installed, falls back to tmux, then to batch runs
  - **research-protocol** — Dependency monitoring, new dependency APIs, language and toolchain version support, research & innovation, competitive parity, research issue filing
  - **arch-inspect** — Architecture and code-quality audit protocol: type safety, modularity, testability, readability, DRY, async concurrency
  - **security-audit** — Vulnerability audit protocol: dependency advisories, unsafe and escape-hatch code, secrets, injection, crypto and post-quantum readiness, auth, crash-DoS, supply chain
  - **lean-verify** — Opt-in Lean 4 formal verification (experimental, not user-invocable): executable model as a differential-testing oracle, human-approved theorem statements traced to spec requirements, and a mechanical proof gate; loaded only when the repository has `formal/trace.yaml` (see [Formal verification](#formal-verification-experimental))
  - **init-project** — Scaffold project infrastructure for the dev-agents plugin (Rust, TypeScript, Python, Go, Luau/Lua, Lean 4, polyglot); `--formal` adds the Lean package for `lean-verify`
  - **release** — Release preparation: version bump, changelog, docs refresh
  - **readme-generator** — Professional README generation
  - **mdbook-tech-writer** — Technical documentation with mdBook
  - **obsidian-zettelkasten** — Obsidian knowledge base formatting with Zettelkasten method
  - **sdd** — Spec-Driven Development workflow: spec, plan, tasks, review
  - **spec-from-stream** — Business requirements from stream-of-consciousness input
  - **fast-yaml** — YAML validation, formatting, and conversion
  - **rust-modern-apis** — Lookup table for stable Rust APIs added in 1.89–1.101; loaded by the Rust profile for architect, developer, code-reviewer, and arch-analyst
- **LSP integration** — rust-analyzer, typescript-language-server, the language server of the Python type checker (basedpyright, pyright, ty, or pyrefly), gopls, luau-lsp, lua-language-server, and the Lean server (`lake serve`) for real-time code intelligence
- **Proactive triggers** — agents are suggested automatically based on your task

## Stack Profiles

Every agent (except `sdd-orchestrator` and `tech-writer`) loads the `stack` skill first. It decides which profiles apply and which reference files the agent must read before touching code:

1. **Detection** — an explicit `Stack: rust,typescript` line in the task prompt wins (orchestration skills always pass it). Otherwise: `Cargo.toml` → `rust`; `tsconfig.json` or a `package.json` that lists TypeScript → `typescript`; a plain-JS `package.json` → `typescript` in JavaScript mode; Rojo project files, `wally.toml`, or a Roblox `pesde.toml` → `luau` in Roblox mode; `.luaurc` or a Lune setup → `luau` in standalone mode; rockspecs or `.luarc.json` → `luau` in Lua mode. `lakefile.toml`, `lakefile.lean`, or `lean-toolchain` → `lean`: Mathlib mode when the lakefile requires `mathlib`, core mode otherwise. A Lake package next to `formal/trace.yaml` is the lean-verify package: it is reached only when a `.lean` file is in the task scope, and lean-verify's rules win there. `pyproject.toml`, `setup.py`, `setup.cfg`, `requirements.txt`, or `Pipfile` → `python`: in typed mode when a type checker is configured (`pyrightconfig.json`, `mypy.ini`, `ty.toml`, `pyrefly.toml`, or a `[tool.basedpyright]`, `[tool.pyright]`, `[tool.mypy]`, `[tool.ty]`, or `[tool.pyrefly]` table), in gradual mode otherwise. In gradual mode the code you write or touch is still annotated and type-checked, and the missing gate is reported as a finding. Files in the task scope (`.rs`, `.ts`, `.tsx`, `.js`, `.py`, `.pyi`, `.go`, `.luau`, `.lua`, `.lean`, ...) add their profile, so a Rust repository with Node bindings gets both.
2. **Loading** — for each profile the agent reads `references/<profile>/toolchain.md` (manifest, check/lint/format/test/doc/audit commands, version policy) and its role file (`developer.md`, `reviewer.md`, `security-audit.md`, ...), then loads the profile's knowledge skills (`rust-modern-apis` for Rust). The Rust profile forbids `#[allow]` and `#![allow]` everywhere: a lint is suppressed only with `#[expect(lint, reason = "...")]` on the narrowest item.
3. **Project rules win** — `CLAUDE.md`, `.claude/rules/`, the CI workflow, and manifest scripts override profile defaults.
4. **Post-quantum cryptography** — when a task touches cryptography (TLS, key exchange, signatures, encryption, tokens, certificates, or a dependency, config, or CI step that provides them), every agent requires the NIST standards (ML-KEM, ML-DSA or SLH-DSA, hybrid `X25519MLKEM768` in TLS), reports each `PQC gap` instead of accepting it silently, and keeps a `pqc`-labelled risk issue open with the researched way out. The libraries, versions, and check commands per language are in the "Post-Quantum Cryptography" section of each profile's `toolchain.md`.
5. **Language server** — every agent reads the diagnostics Claude Code reports after each edit and fixes what its change introduced. It asks the server (hover, go to definition, find references, go to implementation) instead of assuming types and dependency APIs, and the type-check command stays the gate: the server can run with other settings or another version than CI. When no server is available, the agent says so once in its handoff and gets the same facts from the command. The server, what it needs, and its limits per language are in the "Language Server" section of each profile's `toolchain.md`; see [LSP Support](#lsp-support).
6. **Quick checks and the full suite** — while an agent edits, it runs only the profile's quick check set on the packages and files it touched. The full check suite runs once, on the final code before handoff, and a pass is reused by later agents while the code stays the same (see [Check records](#handoff-protocol)).
7. **Evidence** — every handoff starts its Context with `Stack: rust (toolchain, developer, rust-modern-apis)`, so the lead and downstream agents can verify the rules were applied.

| Profile | Covers | Version policy | Knowledge skills |
|---|---|---|---|
| `rust` | Cargo workspaces, Edition 2024 | `rust-version` (MSRV) | `rust-modern-apis` |
| `typescript` | TypeScript and JavaScript on Node.js, Bun, browser; npm/pnpm/yarn/bun | `engines.node`, `tsconfig` `target`/`lib`, TypeScript version | — |
| `python` | CPython applications, services, CLIs, and libraries; uv (including workspaces), Poetry, PDM, Pipenv, Hatch, pip; basedpyright, pyright, mypy, ty, pyrefly; ruff and pytest | `requires-python`; typing features gated by the floor | — |
| `go` | Go modules: applications, services, CLIs, and libraries; single modules and `go.work` workspaces; golangci-lint v2, gopls, govulncheck | the `go` directive in `go.mod`; features and standard-library APIs gated by the floor | — |
| `luau` | Luau on Roblox (Rojo, Wally/pesde, Rokit) and Lune; Lua 5.1–5.5 and LuaJIT (LuaRocks) | Live Roblox engine; Lune version in `rokit.toml`; Lua versions in the rockspec | — |
| `lean` | Lean 4 packages built with Lake: programs and libraries in core mode, Mathlib-based projects in Mathlib mode; `lake build --wfail`, `lake lint`, `lake test`, axiom audit | the pinned `lean-toolchain` (Lean 4.37.1 at the time of writing); core and Std APIs gated by it, Mathlib by the revision in `lake-manifest.json` | — |

To add a language: create `skills/stack/references/<language>/` with `toolchain.md` and one file per role, and extend the detection table in `skills/stack/SKILL.md`.

## Agents

### architect
**Model**: opus | **Specialization**: Type-driven architecture, module and package boundaries, strategic decisions

Expert in designing scalable, maintainable applications with focus on:
- Type-driven design: illegal states unrepresentable, typestate, sealed/closed hierarchies
- Workspace and monorepo layout with optimal module and package boundaries
- Dependency management and selection
- Error handling architecture
- Version policy (MSRV, `engines`/`target`)
- Architecture Decision Records (ADR)

Rust profile: GATs, sealed traits, phantom types, Cargo workspaces, thiserror vs anyhow. TypeScript profile: branded types, discriminated unions, pnpm workspaces and project references, `exports` maps. Python profile: `NewType` ids, `@final` frozen dataclasses validated in `__post_init__`, closed unions matched with `match` and `assert_never`, `Protocol` for injected capabilities, `TypeIs` narrowing, schema models at trust boundaries, uv workspaces. Luau profile: tagged unions, typed metatable classes, realm boundaries (server/client/shared), validated remotes, session-locked persistence. Go profile: defined types for ids, sealed interfaces with `//sumtype:decl`, exhaustive switches, `errors.Is`/`errors.As` on wrapped errors, `go.work` workspaces. Lean profile: `structure` invariants carried as proof fields, inductive types with exhaustive `match`, `Except`/`EIO` error types instead of `panic!` and `get!`, no `sorry`, `native_decide`, or custom `axiom` in shipped code (checked with `#print axioms`), `#guard_msgs` tests.

Type safety is the emphasis of the Python profile. Annotations are not enforced at runtime, so the configured checker (basedpyright, pyright, mypy, ty, or pyrefly) is a gate of the same rank as the tests. Agents annotate every function they write or touch, never loosen the checker's configuration, and never add blanket suppressions: a suppression is the checker's own rule-scoped comment, on one line, with a reason.

The Go profile applies the same discipline to Go's escape hatches. A golangci-lint v2 baseline (`.golangci.yml`) enables `forcetypeassert`, `exhaustive`, `gochecksumtype`, `errcheck`, `errorlint`, and `nilnil`, and `nolintlint` accepts only `//nolint:<linter> // <reason>`.

The Lean profile does the same for Lean's escape hatches. Its Lakefile Baseline sets `autoImplicit = false`, `relaxedAutoImplicit = false`, `linter.missingDocs = true`, `builtinLint = true`, and a `testDriver`; `lake build --wfail` turns every warning, `sorry` and lints included, into a failure; axioms are audited with `#print axioms` (and `lake check` on Linux).

**Use when**: Starting new projects, restructuring existing codebases, making architectural decisions.

### developer
**Model**: sonnet | **Specialization**: Idiomatic, type-safe feature implementation

Focuses on:
- Writing idiomatic code for the detected stack
- Type safety: newtypes or branded types, exhaustive matching, no escape hatches
- Error handling implementation
- Incremental verification and regression-test-first bug fixes
- Feature development

**Use when**: Implementing features, writing business logic, refactoring code.

### testing-engineer
**Model**: sonnet | **Specialization**: Comprehensive test coverage, test infrastructure, benchmarks

Expert in:
- Unit, integration, and end-to-end testing
- Test infrastructure (cargo-nextest; vitest/jest/node:test, playwright; pytest, Hypothesis; `go test -race`; `lake test` with `#guard_msgs` and Plausible)
- Benchmarking (criterion; vitest bench, tinybench; pytest-benchmark, pyperf)
- Test-driven development (TDD) and redundancy audits
- Fake and fixture patterns

**Use when**: Writing tests, setting up test infrastructure, benchmarking performance.

### performance-engineer
**Model**: sonnet | **Specialization**: Performance optimization, profiling, performance audits, build speed improvements

Focuses on:
- Runtime performance optimization
- Build speed improvements (sccache; tsc incremental builds)
- Memory optimization
- Profiling (flamegraph, samply; `node --cpu-prof`, clinic.js; py-spy, cProfile, memray)
- Async performance tuning and bundle size
- Read-only audit mode: profiles on large input plus a scaling sweep at n and 4n, with findings backed by measurements
- Mandatory machine-code analysis of critical hot paths: instructions, cache, alignment, SIMD, allocations

**Use when**: Optimizing performance, reducing build times, profiling bottlenecks, auditing existing code for inefficiencies, or as part of a `continuous-improvement` cycle (`perf`/`full` focus).

### security-maintenance
**Model**: opus | **Specialization**: Security scanning, dependency management, vulnerability assessment

Expert in:
- Vulnerability scanning (cargo-audit, cargo-deny; npm/pnpm audit, osv-scanner; `uv audit`, pip-audit; govulncheck)
- Dependency security and updates
- Secure coding practices
- Supply chain security
- Security-focused code review
- Post-quantum readiness of cryptographic dependencies and configuration

**Use when**: Security audits, dependency updates, addressing vulnerabilities.

### code-reviewer
**Model**: sonnet | **Specialization**: Quality assurance, standards compliance, constructive feedback

Focuses on:
- Code quality review and a full check-suite run
- Adherence to the stack's idioms and modern-API usage
- Performance considerations
- Security review, including cryptography without post-quantum support
- Best practices enforcement
- Follow-up issues: triages every agent's Follow-ups and every new `TODO`/`FIXME`/`HACK`/`XXX` in the diff, files self-contained issues (duplicate check, P0–P4 and category labels, real relations; security items go to the private advisory process), and has markers rewritten to `TODO(#N)`

**Use when**: Reviewing code changes, ensuring quality standards, pre-commit review.

### cicd-devops
**Model**: sonnet | **Specialization**: GitHub Actions, cross-platform testing, efficient workflows

Expert in:
- GitHub Actions workflows
- Cross-platform CI/CD
- Code coverage integration
- Caching strategies
- Release automation

**Use when**: Setting up CI/CD, optimizing workflows, automating releases.

### debugger
**Model**: sonnet | **Specialization**: Systematic error diagnosis, runtime debugging, crash analysis

Expert in:
- Compiler and type-checker error interpretation (borrow checker; long tsc errors; basedpyright, pyright, mypy, ty, and pyrefly diagnostics; `go vet` and golangci-lint; Lean elaboration errors, unsolved goals, `PANIC at` and `LEAN_ABORT_ON_PANIC=1`)
- Debuggers: LLDB/GDB; `node --inspect` with source maps; pdb and debugpy
- Panic, exception, and async stack trace analysis
- Async runtime debugging (Tokio, tokio-console; unhandled rejections, event-loop stalls)
- Memory leak detection and investigation
- Production incident response

**Use when**: Encountering compilation or type errors, runtime panics or exceptions, unexpected behavior, performance anomalies, or production issues.

### critic
**Model**: opus | **Specialization**: Adversarial design critique, assumption stress-testing, gap analysis, scope enforcement

Expert in finding logical gaps, flawed assumptions, scalability limits, and missing edge cases in:
- Architectural designs and implementation proposals
- Type hierarchies and domain models
- API contracts and error handling strategies
- Concurrency and performance trade-offs

Enforces scope on plans, specs, and implementations: every addition must trace to the request, issue, spec, or approved plan. Unrequested functionality, new dependencies or public API without approval, and code volume out of proportion to the requirement are flagged in a Scope Ledger; the critic never approves them itself — the architect approves additions inside the requested scope, the user anything that widens it. In `team-develop` the lead settles these items before the developer starts and again before code review. It also assesses every agent's Follow-ups entry — evidence that reproduces, consistency with the declared architecture, plan, and spec — so the reviewer files only confirmed follow-ups, not invented work.

**Use when**: Reviewing architectural decisions before committing, stress-testing ideas, or validating designs after architect.

> [!NOTE]
> critic only produces structured critique reports — it never writes code. Use it before implementation to catch design issues early.

### sdd-orchestrator
**Model**: sonnet | **Specialization**: Full-cycle Spec-Driven Development orchestrator

Guides the complete journey from raw idea to implementation-ready specification package:
- **Phase A** — Business requirements: BRD, SRS (ISO/IEC/IEEE 29148), NFR (ISO/IEC 25010)
- **Phase B** — Technical spec: constitution, spec/plan/tasks per feature
- **Phase C** — Knowledge base: Obsidian vault with Zettelkasten decomposition

**Use when**: Transforming any idea or description into structured requirements and implementation-ready specs. Accepts stream-of-consciousness, raw notes, meeting transcripts, or existing BRDs.

> [!TIP]
> For complex features that need a written spec, pick the `spec-driven` chain in `/team-develop` — it runs the SDD pipeline (architect → critic → sdd-orchestrator → reviewer; spec, plan, and tasks by default) and opens a follow-up implementation issue. Use `/sdd` standalone only outside a team context.

### live-tester
**Model**: sonnet | **Specialization**: Live execution, anomaly detection, coverage tracking

Read-only live testing specialist:
- Syncs with remote, discovers project structure and feature flags
- Executes the built artifact end-to-end with real inputs (binary, CLI, server, web app — not just unit tests)
- Falls back to Docker when the local environment cannot run or reproduce a scenario: builds an image with the required environment and runs the scenario there
- Detects anomalies and regressions; reviews logs for WARN/ERROR/panics/uncaught exceptions
- Verifies cross-interface consistency (CLI, TUI, API, bots)
- Maintains coverage status and testing journal in `.local/testing/`
- Files GitHub bug issues for every confirmed finding

**Use when**: Running a testing cycle, verifying new functionality live, checking for regressions.

> [!IMPORTANT]
> live-tester never modifies source code — it only files GitHub issues and updates `.local/testing/`. All fixes happen in separate `/dev-agents:team-develop` sessions.

### researcher
**Model**: sonnet | **Specialization**: Dependency monitoring, version support of languages and toolchains, research & innovation, competitive parity

Read-only research and monitoring specialist:
- Monitors dependency health (`cargo outdated`, `cargo deny check advisories`; `<pm> outdated`, `npm audit`; `uv tree --outdated`, `osv-scanner`; `go list -m -u all`; `lake update` diffs of `lake-manifest.json`, Reservoir)
- Surveys languages, runtimes, toolchains, base images, and tooling: which versions reached end of life, which new ones to support, and what a higher floor (MSRV, `engines`, `requires-python`, the `go` directive, `lean-toolchain`) would unlock in this code
- Reviews dependency releases for new APIs and matches them to the places in the code that could use them
- Researches new architectural patterns, packages, and ecosystem evolution
- Inventories cryptographic dependencies, classifies their post-quantum support, and files one `pqc` issue per gap
- Tracks competitive parity against reference projects
- Spawns `sdd-orchestrator` agent to produce specs for significant findings before filing issues
- Files research and dependency GitHub issues with P0–P4 priority labels

**Use when**: Auditing dependencies, deciding which language and runtime versions to support, researching new techniques, running a competitive parity scan.

> [!IMPORTANT]
> researcher never modifies source code or manifests — it only files GitHub issues and updates `.local/specs/`. Implementation happens in separate sessions.

### arch-analyst
**Model**: opus | **Specialization**: Architecture and code-quality audits for existing codebases

Read-only architecture analyst for continuous improvement cycles:
- Scans for type system anti-patterns (boolean blindness, stringly-typed domains, post-construction validation)
- Flags DRY violations, API naming issues, and workspace/module/package structure problems
- Reviews async concurrency for unbounded work, missing timeouts, missing backpressure
- Every finding includes a file path, line numbers, and improvement rationale
- Files GitHub improvement issues; never modifies source code

**Use when**: Auditing an existing project's structural health, or as part of a `continuous-improvement` cycle (`arch`/`full` focus).

> [!IMPORTANT]
> arch-analyst never modifies source code — it only files GitHub issues via the `arch-inspect` audit protocol. Fixes happen in separate `/dev-agents:team-develop` sessions.

### security-analyst
**Model**: opus | **Specialization**: Vulnerability scanning and security-hardening audits for existing codebases

Read-only security analyst for continuous improvement cycles:
- Runs dependency scanners first (cargo audit/deny, npm/pnpm audit, gitleaks) for confirmed, zero-false-positive findings
- Scans for exposed secrets, unjustified `unsafe` and escape hatches, injection and path traversal, XSS and prototype pollution, crypto misuse and missing post-quantum support, broken authn/authz
- Flags crash-based denial of service (panics on untrusted input, unhandled rejections, event-loop blocking) and supply-chain risk (`build.rs`, proc-macros, install scripts)
- Every finding carries a severity (Critical/High/Medium/Low) and a concrete attack scenario that proves it is exploitable
- Files GitHub security issues; never modifies source code or dependencies

**Use when**: Auditing an existing project's security posture, or as part of a `continuous-improvement` cycle (`security`/`full` focus).

> [!IMPORTANT]
> security-analyst never modifies source code, manifests, or lockfiles — it only files GitHub issues via the `security-audit` protocol. Remediation (including secret rotation) happens in separate `/dev-agents:team-develop` sessions.

### tech-writer
**Model**: sonnet | **Specialization**: User-facing documentation with mdBook and progressive disclosure

Technical writer specializing in user-facing documentation:
- mdBook project lifecycle: planning, structuring, writing, reviewing
- Progressive disclosure — from simple and intuitive to advanced
- Chapter templates for guides, tutorials, API references, architecture docs
- Storytelling and practical examples to guide users through the product
- mdBook-specific features: `{{#include}}`, hidden lines, playground links, admonishments

**Use when**: Creating or maintaining project documentation, writing user guides, onboarding docs, tutorials, or any user-facing mdBook content.

## Handoff Protocol

Agents use the `agent-handoff` skill for context sharing through Markdown files under `.local/handoff/`. Each orchestrator run (`team-develop`, `team-debug`, `continuous-improvement`) creates its own directory `.local/handoff/{run-id}/`, where `{run-id}` is `YYYY-MM-DDTHH-MM-SS-develop|debug|ci`, and passes it to every agent as a `Handoff dir:` line. A standalone agent writes to `.local/handoff/`. Agents never read handoffs of an earlier run.

File naming format: `{YYYY-MM-DDTHH-MM-SS}-{agent}.md`, where `{agent}` is the teammate name (`developer-a`, `impl-critic`) when the agent runs as a teammate, otherwise its role suffix: `architect`, `developer`, `testing`, `performance`, `security`, `review`, `cicd`, `debug`, `critic`, `live-tester`, `researcher`, `arch-analyst`, `security-analyst`, `tech-writer`, `sdd-orchestrator`. The role suffix also selects the handoff Output schema.

> [!TIP]
> Timestamp-first naming allows chronological sorting with `ls` to easily find the latest handoff files.

The lead passes each agent only its direct parent handoffs under a `Parents:` list. The agent reaches older handoffs through the `parent` ids in their frontmatter, reading the body only when it needs the detail. The lead decides who works next, so a handoff names no next agent.

`.local/handoff/2025-01-09T14-00-00-develop/2025-01-09T14-30-45-architect.md`:

```markdown
---
id: 2025-01-09T14-30-45-architect
parent: null
agent: architect
status: completed
summary: Designed type-driven user management system
follow_ups: 0
---

## Context

Design user management system with role-based access control.

## Output

- Cargo.toml — workspace manifest
- crates/core/src/lib.rs — User and Role types
```

An agent reports to its caller with a short Handoff block: the file path, then one line carrying `status`, `verdict` (reviewer and critic only), and `follow_ups` (the lead routes on it), then the summary.

```markdown
## Handoff
`.local/handoff/2025-01-09T14-00-00-develop/2025-01-09T14-30-45-architect.md`
status: completed · follow_ups: 0
Designed type-driven user management system
```

**Check records.** Agents run the full check suite and the dependency audit through `skills/agent-handoff/scripts/check-run.sh <handoff dir> '<command>'`. It appends the command, exit status, and git tree id of the working tree (untracked files included, `.local/` and ignored files left out) to `checks.jsonl` in the handoff directory and keeps the output under `checks/`. When the same command already passed on the same tree within 24 hours, it prints `REUSED` instead of running, so the developer, the validators, the reviewer, and the lead share one run. A commit keeps the tree id; any code edit changes it. Failures and runs during which the code changed are never reused, `--ignore '*.md'` disregards Markdown-only edits, `--force` runs anyway, and `--status` lists the checks of the current code. Without `git` or `jq` the command runs unrecorded. If your permission rules allow commands such as `cargo` by prefix, add a rule for the script. `.github/scripts/test-check-run.sh` runs in the CI validate job.

Handoff files preserve context when one agent delegates work to another, ensuring no information is lost between agent transitions. In an orchestrated run, the [handoff gate](#hooks) sends back an agent that stops without writing one.

## Skills

This plugin includes productivity skills that enhance your workflow:

### team-develop

Team-based development orchestration for Rust, TypeScript, Python, Go, Luau/Lua, and Lean 4 projects using Claude Code agent teams. The lead derives the stack from the preflight and passes `Stack:` to every teammate. Coordinates all specialist agents with peer-to-peer communication via SendMessage.

**Triggers**: 'create dev team', 'start team development', 'launch agent team', 'team workflow', 'collaborative development'

**Step 0 — task classification**: before any team setup, the lead inspects the task and maps it to one of ten chains, then asks the user to confirm. The full pipeline is never the silent default.

| Chain | Pipeline |
|---|---|
| `new-feature` | clarify → architect → critic → plan approval → acceptance tests (tester) → developer → parallel(tester, impl-critic, live-tester; perf and security by risk) → reviewer → fix cycle → commit |
| `spec-driven` | architect → critic → sdd-orchestrator → reviewer → commit spec → open follow-up implementation issue (no code); spec, plan, and tasks by default, BRD/SRS/NFR on request |
| `task-loop` | per task of an approved `tasks.md`: smoke test → acceptance tests → fresh developer → checks and one commit, tracked in `progress.json`; validators per group (`team-develop/references/task-loop.md`) |
| `bug-fix` | debugger → developer → parallel(tester, impl-critic, live-tester when the project has a runnable surface) → reviewer → commit |
| `refactoring` | architect (lite) → developer → tester → reviewer → commit |
| `security` | security → developer → reviewer → commit |
| `docs` | tech-writer → reviewer → commit |
| `dependency` | developer → parallel(security, tester) → reviewer → commit |
| `performance` | perf → developer → parallel(perf-verify, tester, impl-critic) → reviewer → commit (before/after numbers in body). With `best of 2` or `best of 3` in the task, perf proposes that many approaches, one developer per approach implements it in its own worktree, and perf's measurement picks the winner before validation |
| `ci-cd` | cicd → reviewer → commit |

Mixed-signal and escalation rules: ties on the goal verb pick the heavier chain (`docs < ci-cd < dependency < bug-fix < refactoring < performance < security < new-feature`); `spec-driven` sits outside this order and is chosen explicitly. Mid-flight chain breaks (e.g. debugger finds an architectural defect, or sdd-orchestrator finds the scope is too small to need a spec) pause the chain and propose an upgrade or downgrade — never a silent scope morph.

**Requires**: Claude Code 2.1.354+ and `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`; on Claude Code 2.1.233+ also `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` for shared task-list coordination (without it the lead falls back to message-based coordination). Interactive sessions only: agent teams do not form under `claude -p` or the SDK, and the skill stops at its preflight there. Prerequisites (flags, branch, clean tree, stack markers `Cargo.toml`/`tsconfig.json`/`package.json`/Python markers/Luau/Lua markers/Lean markers) are collected automatically when the skill loads

> [!IMPORTANT]
> The `spec-driven` chain is the canonical way to produce a spec from team-develop — it writes a versioned spec package to `specs/{feature-slug}/`, commits it, and opens a GitHub issue handing the spec off to a future `new-feature` run. Run `/dev-agents:sdd` standalone only outside a team. The legacy `.local/specs/` convention still works as a manual input to the `new-feature` chain. When a run starts from a committed `specs/` package, Step 8.5 writes the approved Deviations back into it as a delta and archives the delta, so the spec tracks the code.

### team-debug

Multi-agent debugging workflow for systematic root cause investigation and fix cycles.

**Triggers**: 'debug issue', 'investigate bug', 'root cause', 'production incident', 'team debug'

**Workflow**:
1. `debugger` investigates symptoms statically → root cause, affected files, severity; `live-tester` reproduces the symptoms in parallel when they involve runtime behavior
2. Parallel review: `security-maintenance` (always) + `architect` (if the symptoms or handoffs point to a design issue) + `performance-engineer` (if performance symptoms detected)
3. `code-reviewer` consolidates all findings → structured report: critical fixes + follow-up issues
4. User decides: create issues / group into epic / hand off to `team-develop` / do both

**Requires**: Claude Code 2.1.354+ and `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`; on Claude Code 2.1.233+ also `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` for shared task-list coordination (without it the lead falls back to message-based coordination). Interactive sessions only: agent teams do not form under `claude -p` or the SDK, and the skill stops at its preflight there. Prerequisites (flags, branch, clean tree, stack markers `Cargo.toml`/`tsconfig.json`/`package.json`/Python markers/Luau/Lua markers/Lean markers) are collected automatically when the skill loads

> [!TIP]
> `team-debug` stops after the consolidated review and waits for user input — no fixes are applied automatically. The report becomes the task description when handing off to `team-develop`.

### sdd

Full-cycle Spec-Driven Development: turns any input into an implementation-ready specification package.

**Triggers**: 'I have an idea', 'I want to build', 'requirements', 'BRD', 'SRS', 'NFR', 'spec', 'plan', 'tasks', 'make a vault'

**Pipeline**:
1. **Phase A** — Business requirements via `spec-from-stream`: intake → gap-filling → BRD/SRS/NFR
2. **Phase B** — Technical spec via `sdd` skill: constitution → spec → plan → tasks → review
3. **Phase C** — Knowledge base via `obsidian-zettelkasten`: atomic notes + MOC + cross-references

**Commands**: `/sdd init` · `/sdd specify` · `/sdd plan` · `/sdd tasks` · `/sdd review`

### spec-from-stream

Transforms stream-of-consciousness product descriptions into structured business requirements documents.

**Triggers**: 'I have an idea', 'turn this into a spec', 'write requirements', 'make a BRD', 'SRS', 'NFR', 'functional requirements', 'non-functional requirements', 'decompose into notes'

**Output documents**:
- **BRD** — What to build and why (always generated)
- **SRS** — Functional requirements per ISO/IEC/IEEE 29148:2018 (on request)
- **NFR** — Quality attributes per ISO/IEC 25010:2011 (on request)

**Workflow**: intake → coverage assessment → guided gap-filling (one question at a time) → document generation → optional Zettelkasten decomposition

All documents are Obsidian-formatted with YAML frontmatter, callouts, wikilinks, and full cross-linking.

### agent-handoff

Handoff protocol for multi-agent development. Enables structured communication between agents through Markdown files in `.local/handoff/` (one `.local/handoff/{run-id}/` directory per orchestrator run).

**Triggers**: Automatically loaded by every team agent when context sharing is needed. The Context section opens with the `Stack:` evidence line.

**Key features**:
- Timestamp-based file naming for chronological sorting
- Parent chain tracking: the lead passes direct parents under `Parents:`, older handoffs are reached through `parent` ids (frontmatter only)
- Short Handoff block to the caller (`status · verdict · follow_ups`) that the lead routes on; no `next_agent` or `next_task`
- Agent-specific output schemas
- Status tracking (completed, blocked, needs_discussion)
- Check records: `scripts/check-run.sh` records each check with the git tree id of the code, and later agents reuse a pass on unchanged code
- Run directories: agents write to the `Handoff dir:` of their prompt and never read an earlier run
- Teammate rules ("In an Agent Team"): reporting to the lead, code ownership, allowed peer messages, task updates, shutdown
- Follow-ups: every agent records out-of-scope defects, needed work, and new TODO markers in a `## Follow-ups` section counted by `follow_ups`; the critic confirms or rejects each one, and the reviewer files the confirmed ones

See [Handoff Protocol](#handoff-protocol) section above for details.

### readme-generator

Professional README generator with ecosystem-specific best practices.

**Triggers**: 'create readme', 'generate readme', 'write readme', 'improve readme', 'update readme', 'fix readme'

**Supported project types**:
- Rust libraries (crates.io badge, docs.rs, MSRV, feature flags)
- Rust CLI tools (multi-platform install: cargo, brew, apt)
- TypeScript/JavaScript (npm/yarn/pnpm/bun, bundle size)
- Python (pip/poetry/conda, Python versions)

**Features**:
- Auto-detects project type from manifest files
- Applies ecosystem-specific conventions
- GitHub callouts for warnings and tips
- Badge generation (crates.io, docs.rs, npm, PyPI)
- Quality checklist enforcement

> [!TIP]
> Use `/readme-generator` when setting up new projects or improving existing documentation.

### release

Release preparation for Rust, TypeScript, Python, Go, Luau/Lua, and Lean 4 projects, including workspaces and polyglot repositories; stack mechanics come from `stack/references/<profile>/release.md`.

**Triggers**: 'prepare release', 'bump version', 'release patch', 'release minor', 'release major', 'version bump', 'create release'

**Features**:
- Semantic version bumping (patch, minor, major)
- CHANGELOG.md generation and updates
- Documentation refresh before release
- Single-package, workspace, and polyglot support (Cargo workspaces; npm/pnpm/yarn workspaces, changesets; uv workspaces with one version per published member, and release tools that own the version such as python-semantic-release, release-please, bump-my-version, Commitizen, and towncrier, or a version derived from git tags; Luau/Lua roots)

### mdbook-tech-writer

Technical documentation writer using mdBook for Rust and software projects.

**Triggers**: 'mdbook', 'documentation', 'write docs', 'technical writing', 'book.toml', 'SUMMARY.md', 'chapter', 'tutorial', 'API reference', 'architecture doc'

**Features**:
- Full mdBook project lifecycle: planning, structuring, writing, reviewing
- Chapter templates for guides, tutorials, API references, architecture docs
- Writing style guide with Rust ecosystem conventions
- mdBook-specific features: `{{#include}}`, hidden lines, playground links, admonishments
- Quality checklist per chapter

> [!TIP]
> Use `/mdbook-tech-writer` when creating or maintaining project documentation with mdBook.

### solve-issue

Solve a GitHub issue, or a group of issues in one PR, end-to-end: fetch issue data, create a branch in a worktree, and launch team-develop agents.

**Usage**: `/dev-agents:solve-issue <issue-number>[,<issue-number>...][;<issue-number>...]` — commas order issues of one track (blockers first), semicolons separate tracks implemented by parallel developers, as produced by triage-and-solve. `/dev-agents:solve-issue <GHSA-id>` solves a draft security advisory in its temporary private fork, with nothing pushed to the public repository

**Workflow**:
1. Fetches and assigns each issue via `gh issue view` / `gh issue edit`, skipping closed ones, and sets it to `In progress` where the repository has issue statuses
2. Derives branch name from issue labels, issue type, and milestone (the first issue for a group)
3. Creates an isolated worktree via `EnterWorktree`
4. Launches `/dev-agents:team-develop` with every issue and track; the PR closes each one, including parents whose sub-issues are all in the group

> [!TIP]
> If the project has `.claude/rules/branching.md`, solve-issue follows those conventions instead of the defaults.

### triage-and-solve

Triage open GitHub issues and draft security advisories by priority and relations, group dependent and compatible ones into a single reviewable PR, then solve via solve-issue.

**Usage**: `/dev-agents:triage-and-solve`

**Workflow**:
1. Fetches unassigned open issues and draft security advisories (needs the `repo` or `repository_advisories:read` token scope); private reports not accepted yet are listed, not solved
2. Sorts by priority: `P0`–`P4` labels first when the project uses them, then category labels (critical → high → bug → enhancement); `research` issues always go to the tail of the queue. A draft advisory ranks by severity (critical = `P0` … low = `P3`), ahead of issues of the same level, and is always a group of its own
3. Loads blocked-by/blocking and parent/sub-issue relations; a blocker inherits the priority of the issues it blocks, and text-only dependencies become real relations after confirmation
4. Detects project subsystems from Cargo workspace members, npm/pnpm workspace packages, and Rojo/Wally/pesde projects
5. Estimates each issue's change volume against the current code and fills a group up to a review budget instead of a fixed issue count, never splitting a prerequisite chain
6. Splits the group into tracks with no shared files or relations, so parallel developers implement them in one session
7. Confirms with user before proceeding
8. Launches `/dev-agents:solve-issue` for the selected group in dependency order (which internally uses `team-develop`)

### github-issues

GitHub issue mechanics shared by every agent and skill that files or manages issues. It is not invoked directly: `solve-issue`, `triage-and-solve`, `code-reviewer`, and the audit, testing, and research protocols load it before their first issue command, and the agents that file issues (`code-reviewer`, `live-tester`, `researcher`, `arch-analyst`, `security-analyst`) preload it through `skills:` frontmatter.

**What it covers**:
- Capability detection: one query lists the repository's issue types, statuses, and fields; a missing feature is skipped, never emulated with labels
- Filing in one call: issue type, `P0`–`P4` and category labels, parent and blocked-by/blocking relations
- Duplicate search over open and closed issues, and closing with `--duplicate-of` or as not planned
- Statuses (public preview): `In progress` when work starts before a PR exists; GitHub's own automation covers the rest
- Evidence: screenshots via `--attach`, long logs and reports as issue artifacts (preview)
- Issue fields, and a REST fallback for `gh` older than 2.94, as on-demand references

### continuous-improvement

Orchestrate a full CI cycle by spawning `live-tester`, `researcher`, `arch-analyst`, and `security-analyst` as a named agent team, tracking tasks, and producing a consolidated summary. In `full`, `performance-engineer` audits last, alone; the `perf` focus runs only that audit.

**Usage**: `/dev-agents:continuous-improvement [testing|research|dependencies|environment|parity|arch|security|perf|full]`

| Focus | Agents spawned |
|-------|----------------|
| `testing` | live-tester only |
| `dependencies` | researcher (deps phase and new dependency APIs) |
| `environment` | researcher (end-of-life and new language, runtime, and tool versions; floor raises) |
| `research` | researcher (dependency capabilities and research phases) |
| `parity` | researcher (parity phase) |
| `arch` | arch-analyst only (type-system, modularity, testability, readability, dry, async) |
| `security` | security-analyst only (dependencies, unsafe, secrets, input, crypto, auth, panics, supply-chain) |
| `perf` | performance-engineer only (audit mode) |
| `full` | live-tester + researcher + arch-analyst + security-analyst in parallel, then performance-engineer alone |

`performance-engineer` runs after every other agent has finished, because parallel builds distort its measurements, and `full` skips it when HEAD is unchanged since the last cycle. Run `perf` by hand before a release or after a large change.

**Workflow**: `TaskCreate` per agent → spawn teammates with `name` (the team forms implicitly) → wait for `SendMessage` with handoff → `TaskUpdate(completed)` → `SendMessage(shutdown_request)`; team directories are cleaned up automatically at session end

**Engines**: with `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` in an interactive session the agents run as an agent team (Claude Code 2.1.354+; add `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` on Claude Code 2.1.233+ for shared task-list coordination). Without the flag, or in a non-interactive session, the same agents run as background subagents (the skill detects a `claude -p` session itself and picks this engine there even when the flag is set, for example through `settings.json` `env`) and report back when they finish (in auto mode through the `SubagentHandback` call). This is the only orchestration skill that works headless, which makes it suitable for recurring runs. Use Claude Code 2.1.280 or later for unattended runs: earlier versions could lose background reports or leave a `-p` run hanging:

```bash
# one-off unattended cycle
CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 claude -p --permission-mode auto --permission-prompts none "/dev-agents:continuous-improvement full"
```

After its final turn, `claude -p` waits for background agents for at most 10 minutes of idle time, then stops them and drops their partial results. The agents of a `full` cycle often run longer, so lift the cap with `0` or raise it, for example to `7200000` (2 hours).

Notes for unattended runs:

- Since Claude Code 2.1.337, a `claude -p` run in auto mode ends with `is_error: true` and exit code 1 when auto mode could not check an action. A cron job or CI step wrapping the one-liner reports such a run as failed. `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1` restores the earlier behavior.
- Claude Code 2.1.339 warns that auto mode's built-in safety check is ending for sessions that connect to Anthropic directly or through a gateway and do not get the server-side check that replaces it. The one-liner relies on auto mode; the `Auto mode server` row of `/status` shows whether the server-side check reaches the session.
- Since Claude Code 2.1.335, a plugin fetched during a headless first start may not load until a later start. In CI, install the plugin in its own step before the first `claude -p`: `claude plugin marketplace add bug-ops/claude-plugins`, then `claude plugin install dev-agents@claude-dev-agents`.
- `CLAUDE_CODE_RETRY_WATCHDOG=1` (Claude Code's setting for unattended sessions) keeps retrying 429 and 529 capacity errors instead of failing the cycle. With it, `CLAUDE_CODE_RETRY_WATCHDOG_MAX_SUBAGENT_MODEL_LIMIT_WAIT_MS` (Claude Code 2.1.336+) lets a subagent's wait end at some usage limits instead of sleeping until they reset.

```text
# recurring, inside an interactive session
/loop 24h /dev-agents:continuous-improvement full
```

Since Claude Code 2.1.325, `/loop` and scheduled tasks ask before each run of a skill that declares `allowed-tools`, and this skill does. An unattended loop waits at that prompt, or is denied under `permissions.denyInsteadOfPrompting`. Allow the skill in your settings:

```json
{
  "permissions": {
    "allow": ["Skill(dev-agents:continuous-improvement)", "Skill(dev-agents:continuous-improvement *)"]
  }
}
```

> [!NOTE]
> If the project has `.claude/rules/continuous-improvement.md`, its contents are passed to every agent as project-specific overrides (test configs, subsystems, version support policy, reference projects, etc.).

> [!TIP]
> Specs created during CI cycles travel in the issue body (`## Specification`), so a fix session on any machine has them; `/dev-agents:solve-issue` passes that spec to the architect. The `.local/specs/` copy is a local draft only (`.local/` is gitignored).

### arch-inspect

Architecture and code-quality audit protocol used by `arch-analyst`. Invoked directly, it delegates the audit to a background `arch-analyst` and reports its findings.

**Usage**: `/dev-agents:arch-inspect [type-system|modularity|testability|readability|dry|async|errors|api|observability|hygiene|full]`

**Audit categories**:
| Focus | What is audited |
|-------|-----------------|
| `type-system` | Type safety, illegal states, newtypes, typestate, sealed traits |
| `modularity` | Crate/module boundaries, visibility, workspace structure, crate cohesion |
| `testability` | Trait-based deps, pure functions, test structure, hidden globals |
| `readability` | API naming, function complexity, naming conventions, comments |
| `dry` | Duplicated error variants, copy-pasted domain logic, redundant traits |
| `async` | Unbounded concurrency, missing timeouts, missing backpressure |
| `full` | All categories |

> [!NOTE]
> `arch-inspect` is read-only — it identifies structural debt and files GitHub issues, never modifies source files.

### security-audit

Vulnerability and security-hardening audit protocol used by `security-analyst`. Invoked directly, it delegates the audit to a background `security-analyst` and reports its findings.

**Usage**: `/dev-agents:security-audit [dependencies|unsafe|secrets|input|crypto|auth|panics|supply-chain|network|filesystem|gates|full]`

**Audit categories**:
| Focus | What is audited |
|-------|-----------------|
| `dependencies` | Advisories (RUSTSEC, GHSA, PYSEC, GO-), unmaintained/yanked/deprecated packages, license violations, duplicate versions |
| `unsafe` | Unsafe and escape-hatch code: Rust `unsafe` without `// SAFETY:`, FFI, hand-written `Send`/`Sync`; TypeScript `any`, unvalidated casts, `eval`; Python `Any`, `cast` on external data, checker suppressions, `eval`/`exec`, `pickle`, `yaml.load` without `SafeLoader`, `shell=True`; Go `unsafe`, `reflect`, unchecked type assertions, ignored errors, `nolint` without a reason, cgo; Luau `loadstring`, `getfenv`/`setfenv`, `require(assetId)`; Lean `sorry`, `native_decide`, `axiom`, `unsafe`/`implemented_by`, `@[extern]` FFI, `panic!`/`get!` on external input |
| `secrets` | Hardcoded keys/tokens/passwords, secrets in logs and errors, `.gitignore` gaps |
| `input` | SQL/command injection, path traversal, untrusted deserialization, prototype pollution, XSS, SSRF, ReDoS, integer overflow |
| `crypto` | Weak algorithms, custom crypto, non-CSPRNG randomness, plaintext passwords, non-constant-time comparison, cryptography without post-quantum support |
| `auth` | Broken authn/authz, user enumeration, timing side-channels, insecure session/token handling |
| `panics` | Crash and resource-exhaustion DoS: panics, uncaught exceptions, unhandled rejections, blocked runtime or event loop, unbounded allocation |
| `supply-chain` | `build.rs` and proc-macro trust, install scripts, typosquatting and dependency confusion, provenance, dependency surface |
| `full` | All categories |

> [!NOTE]
> `security-audit` is read-only — it identifies vulnerabilities and files GitHub issues, never modifies source files, manifests, or lockfiles. Findings are ranked by exploitability; each carries a severity and a concrete attack scenario.

### init-project

Scaffold project infrastructure for the dev-agents plugin.

**Usage**: `/dev-agents:init-project [--force] [--formal]`

**Creates**:
- `.local/handoff/` — agent communication (agent-handoff)
- `.local/testing/` — CI cycle knowledge base with journal, coverage status, process notes, regressions, playbooks
- `.claude/rules/branching.md` — branch naming convention template
- `.claude/rules/commits-and-issues.md` — Conventional Commits format and issue filing protocol template
- `.claude/rules/continuous-improvement.md` — CI cycle configuration template
- `.claude/skills/verify/SKILL.md` — project build/test/run recipe with detected binary targets, shared by `live-tester` and the bundled `/verify` skill (created only when absent; `--force` regenerates it)
- `.gitignore` entries for `.local/` and `.claude/agent-memory-local/`
- With `--formal` only: the `formal/` Lean package, the vendored gate scripts in `formal/scripts/`, and `.github/workflows/formal.yml` with the `formal-build` job (plus `formal-diff` in a Rust project); see [Formal verification](#formal-verification-experimental)

Detects the stack and enumerates units (Cargo workspace members, npm/pnpm workspace packages, uv workspace members or the single Python distribution, Go modules from the `use` directories of `go.work` or the single module, Luau/Lua roots, Lean packages: the root lakefile or one per subdirectory, the lean-verify `formal/` package excluded) to generate per-unit sections in `coverage-status.md` and the run commands in the verify skill; for Lean packages the verify skill gets `lake build --wfail`, `lake lint`, `lake test`, and `lake exe cache get` in Mathlib mode. For Python, the verify skill names the package manager (read from the lockfile) and the configured type checker, or states that the project runs in gradual mode and type-checks the files you changed. The generated skill's "Before a commit" section makes the Python type check part of its pre-commit run: the configured checker's command in typed mode, the touched-files form in gradual mode.

> [!TIP]
> Run `/dev-agents:init-project` once when starting a new project, then customize the generated `.claude/rules/` files.

### Formal verification (experimental)

Opt-in Lean 4 verification of spec requirements, for the few crisp, high-stakes requirements where a bug is expensive (invariants, policies, small algorithms). Everything is loaded only when the repository has `formal/trace.yaml` or the spec tags a requirement `Formal`; other projects see no change.

| Level | What you get | Gate |
|---|---|---|
| L0 oracle | Executable Lean model; the real code is compared with it on random inputs | 0 divergences in CI |
| L1 statements | One Lean statement per requirement clause, traced to its spec id in `trace.yaml` | statements approved by a human |
| L2 proofs | Every `sorry` replaced by a kernel-checked proof | no `sorry`, only whitelisted axioms |

L3 (linking the proofs to the code itself) is not supported yet. Each level pays off alone, and most requirements stay at L0 or L1.

Humans approve the statements, not the proofs: a statement that says the wrong thing is the real risk. Only the gate script (`check-gate.sh`) decides what counts as stated or proved, never an agent, and changing an approved statement or the model voids the approval.

**Start**:

1. Run `/dev-agents:init-project --formal` to create the `formal/` package, vendor the gate scripts, and add the `formal-build` and `formal-diff` CI jobs.
2. Tag the requirements to verify `Formal` in the spec (`sdd` checks that each one can be formalized).
3. Run `team-develop`: it adds formalize, statement-approval, and proof-gate steps to its chains.

**Requires**: elan and Lean on your machine and in CI (the CI template installs them with `lean-action`). The stack's own build never needs Lean.

### fast-yaml

YAML validation, formatting, linting, and JSON↔YAML conversion via the `fy` CLI.

**Triggers**: 'validate yaml', 'format yaml', 'lint yaml', 'check yaml syntax', 'convert yaml to json', 'convert json to yaml'

**Features**:
- File validation (`fy parse <file>`, `fy lint <file>`)
- Formatting and linting (`fy format <file>`)
- JSON ↔ YAML conversion (`fy convert <file>`)
- Support for CLI, Python, and Node.js API patterns

> [!IMPORTANT]
> Prefer `fast-yaml` over manual YAML editing. Always validate handoff files and configuration YAML with `fy` after edits.

### rust-modern-apis

Reference lookup table for stable Rust APIs added in versions 1.89–1.101 (August 2025 – December 2026).

**Loaded by the Rust profile for**: `architect`, `developer`, `code-reviewer`, `arch-analyst`

**Trigger patterns** (detected automatically):

| Code pattern | Modern replacement | Since |
|---|---|---|
| `Duration::from_secs(60 * N)` | `Duration::from_mins(N)` | 1.91 |
| `path.with_extension("X.tmp")` to add suffix | `path.with_added_extension("tmp")` | 1.91 |
| Manual `is_char_boundary` loop for UTF-8 truncation | `str::floor_char_boundary(n)` | 1.91 |
| External `fd-lock`/`pid-lock` crate | Built-in `File::try_lock()` | 1.89 |
| `Result<Result<T,E>,E>` manual flatten | `Result::flatten()` | 1.89 |
| `slice.try_into::<[T; N]>().unwrap()` | `slice.as_array::<N>()` | 1.93 |
| `checked_add(x).unwrap()` where overflow = bug | `strict_add(x)` | 1.91 |
| `1 << (BITS - 1 - x.leading_zeros())` for highest set bit | `x.isolate_highest_one()` | 1.97 |
| `Self::BITS - x.leading_zeros()` for value bit width | `x.bit_width()` | 1.97 |
| `s.strip_prefix(p).unwrap_or(s)` | `s.trim_prefix(p)` | 1.100 |
| `Result<T, Infallible>` / `type Error = Infallible` | `Result<T, !>` (never type) | 1.100 |
| `scopeguard` crate or one-off `impl Drop` guard | `std::mem::DropGuard` | 1.100 |
| `allocator-api2` crate for `Box`/`Vec` in an arena | `std::alloc::Allocator` + `Box::new_in` / `Vec::new_in` | 1.100 |
| `sync_wrapper` crate or a never-contended `Mutex` for a `Sync` bound | `std::sync::SyncView` | 1.101 |
| `if i < v.len() { Some(v.remove(i)) } else { None }` | `v.try_remove(i)` | 1.101 |

**Workflow**:
1. Checks project MSRV from `Cargo.toml` (`rust-version`)
2. Scans code for trigger patterns
3. Suggests replacement with before/after snippet
4. Only recommends APIs available at or below the project's MSRV

> [!TIP]
> If a better API requires a higher MSRV, the skill notes "raising MSRV to X.Y unlocks this" rather than silently skipping the suggestion.

### obsidian-zettelkasten

Format documentation as an Obsidian knowledge base using the Zettelkasten method with dense cross-referencing.

**Triggers**: 'obsidian', 'zettelkasten', 'knowledge base', 'create vault', 'obsidian notes', 'convert to obsidian', 'atomic notes', 'MOC', 'map of content'

**Features**:
- Atomic note decomposition from source material (docs, code, conversations)
- YAML properties with tags, aliases, dates, and related links
- Wikilink-based cross-referencing with heading and block links
- Maps of Content (MOC) for navigable topic clusters
- Note type taxonomy: permanent, literature, fleeting, MOC, ADR, guide
- Templates for consistent note structure
- Quality checklist: orphan detection, link density, tag consistency

**Reference docs**:
- `obsidian-syntax.md` — Complete Obsidian Markdown syntax reference
- `zettelkasten-structure.md` — Note types, linking patterns, vault conventions

> [!TIP]
> Use `/obsidian-zettelkasten` when converting project documentation, research notes, or technical knowledge into a navigable Obsidian vault.

## Installation

Install this plugin using Claude Code:

```bash
claude plugin marketplace add bug-ops/claude-plugins
claude plugin install dev-agents@claude-dev-agents
```

Or load it from a local directory:

```bash
claude --plugin-dir /path/to/dev-agents --add-dir /path/to/dev-agents
```

When the plugin directory lies outside the project, agents read their stack profiles and skill reference files from that directory. Those reads prompt for permission in an interactive session and are denied in a headless (`claude -p`) run in the default permission mode; `--add-dir` with the same path avoids both. A plugin installed from the marketplace is not affected.

## Migrating from rust-agents 1.x

2.0.0 renames the plugin, its marketplace, every Rust-prefixed agent, and two skills. Behavior for Rust projects is unchanged; the Rust rules moved from the agent prompts into `skills/stack/references/rust/`.

1. Remove the old marketplace and install the new one:

   ```bash
   claude plugin marketplace remove claude-rust-agents
   claude plugin marketplace add bug-ops/claude-plugins
   claude plugin install dev-agents@claude-dev-agents
   ```

2. Update references in your settings, scripts, and project rules:

| 1.x | 2.0.0 |
|---|---|
| `rust-agents@claude-rust-agents` | `dev-agents@claude-dev-agents` |
| `/rust-agents:<skill>` | `/dev-agents:<skill>` |
| `rust-agents:rust-architect`, `rust-developer`, `rust-testing-engineer`, `rust-performance-engineer`, `rust-security-maintenance`, `rust-code-reviewer`, `rust-cicd-devops`, `rust-debugger`, `rust-critic`, `rust-live-tester`, `rust-researcher`, `rust-arch-analyst`, `rust-security-analyst` | `dev-agents:` + the name without the `rust-` prefix (`dev-agents:architect`, ...) |
| skill `rust-agent-handoff` | `agent-handoff` |
| skill `rust-release` | `release` |

Agent memory is keyed by agent name: entries under the old `rust-*` names are not carried over.

## Usage

Agents are automatically available in Claude Code after installation.

```bash
# Start Claude Code
claude

# View available agents
/agents

# Agents will be automatically suggested based on your task
```

### Example workflows

**Starting a new project**:
```
"I want to create a new Rust web service with database integration"
→ stack detects rust; every agent loads the Rust profile
→ architect designs the structure
→ developer implements features
→ testing-engineer sets up tests
→ cicd-devops configures CI/CD
```

**From idea to code**:
```
"I have an idea for a Rust CLI tool that syncs local notes to S3"
→ sdd (Phase A) creates BRD from description, asks targeted questions
→ sdd (Phase B) produces spec + plan + tasks
→ team-develop executes the task list
```

**TypeScript project**:
```
"Add request validation to the Fastify API"
→ stack detects typescript; developer applies the TypeScript profile (schemas at trust boundaries, no `any`)
→ code-reviewer runs typecheck, lint, and tests, then reviews against the TypeScript checklist
```

**Roblox experience**:
```
"Add a daily reward that grants coins"
→ stack detects luau (Roblox mode); architect keeps the grant on the server and designs the DataStore write
→ developer validates the claim remote, uses UpdateAsync with session locking, and tests the reward rules outside the engine
→ code-reviewer runs the type check, selene, and StyLua, then reviews against the Luau checklist
```

**Go service**:
```
"Add a retry policy to the Go HTTP client"
→ stack detects go (go.mod); architect models the policy as a defined type and the outcomes as a sealed interface marked `//sumtype:decl`
→ developer fixes gopls diagnostics after each edit and runs `go build ./...`, `go vet ./...`, `golangci-lint run`, and `go test -race ./...`
→ code-reviewer runs the format check, vet, lint, and tests, then reviews against the Go checklist: no unchecked type assertions, no ignored errors, no `//nolint` without a linter and a reason
```

**Lean package**:
```
"Add a verified binary search to the Lean library"
→ stack detects lean (lakefile.toml, core mode); architect states the invariant as a `structure` field and the result as a theorem
→ developer fixes `lake serve` diagnostics after each edit and runs `lake build --wfail` and `lake test`
→ code-reviewer audits `#print axioms` and reviews against the Lean checklist: no `sorry`, no `native_decide`, no `autoImplicit`
```

**Python service**:
```
"Add an order-export endpoint to the FastAPI service"
→ stack detects python (typed mode: basedpyright is configured); architect models the export request as a validated frozen dataclass and the result as a closed union
→ developer fixes the language server's diagnostics after each edit, parses the request body with the project's schema library, and runs `uv run basedpyright` and `uv run pytest`
→ code-reviewer runs the format check, ruff, the type check, and the tests, then reviews against the Python checklist: no loosened checker settings, no bare `# type: ignore`
```

**Optimizing existing code**:
```
"My Rust application is running slowly"
→ performance-engineer profiles and optimizes
→ code-reviewer ensures changes maintain quality
```

**Debugging a production issue**:
```
"My service is timing out under load — started after last deployment"
→ /team-debug investigates symptoms across all specialist agents
→ consolidated report: root cause + critical fixes + follow-up items
→ user decides: create issues / epic / hand off to /team-develop
```

## Requirements

- Claude Code CLI 2.1.354 or newer (the agents pin the Opus 5.6 and Sonnet 5.6 models, which this version supports, and the orchestration skills follow its agent-team and Task-tool behavior); `plugin.json` declares this floor in `engines`, which Claude Code enforces from 2.1.323
- The toolchain of your stack: Rust 1.85+ (Edition 2024); Node.js LTS with the project's package manager; a supported CPython interpreter with the project's package manager (uv, Poetry, PDM, Pipenv, Hatch, or pip) and one of the type checkers basedpyright, pyright, mypy, ty, or pyrefly; the Go toolchain at or above the `go` directive of `go.mod` with golangci-lint v2; elan with the toolchain pinned in `lean-toolchain` (Lake ships with it); or the Luau tools pinned in the project's `rokit.toml` (Rojo, Wally or pesde, StyLua, selene, luau-lsp, Lune), Lua with LuaRocks for plain Lua
- GitHub CLI (`gh`) for the issue and PR skills; 2.94 or newer for issue types and relation flags (older versions use the REST fallback of `github-issues`)
- Language servers for LSP features: rust-analyzer, typescript-language-server, one of basedpyright, pyright, ty, or pyrefly for Python, gopls for Go, `lake serve` for Lean, luau-lsp, lua-language-server (see [LSP Support](#lsp-support))
- Optional, for interactive programs: [Rex](https://www.superlogical.com/rex/docs) (the `rex` CLI) gives `live-tester` and `debugger` an isolated terminal session with fixed size, keys, screen capture (text or HTML), exit status, terminal modes, and listening ports; Rex terminals are not bound to Claude Code's background command timeout. Without Rex the `rex-terminal` skill falls back to tmux, then to batch runs, and never installs either. Its helper `skills/rex-terminal/scripts/rexterm.sh` needs `jq`. `rex skill setup` installs Rex's own general skill for Claude Code, which is independent of this plugin skill
- Optional, for live testing: Docker with BuildKit lets `live-tester` run scenarios the local environment cannot (missing toolchain or service, another Linux distribution, clean install). It never installs or starts Docker, and removes the containers, networks, and images it created; Dockerfiles stay in `.local/testing/docker/`
- On Amazon Bedrock, Google Cloud's Agent Platform and Microsoft Foundry: the agents pin the model IDs `claude-opus-5-6` (5 agents) and `claude-sonnet-5-6` (10 agents). Neither model is on Bedrock's Mantle endpoint (both are on `bedrock-runtime`), and Opus 5.6 is not on Microsoft Foundry deployments hosted on Azure (Sonnet 5.6 is). When the provider refuses the pinned model, Claude Code may retry on another model unless `CLAUDE_CODE_DISABLE_MODEL_ACCESS_FALLBACK=1` is set, so an agent can run on a different model than the one pinned. Enable both models, or set `CLAUDE_CODE_SUBAGENT_MODEL` together with `CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1` to run every agent on one available model (see the table below)
- Opus 5.6 requires 30-day data retention: zero-data-retention organizations cannot use it unless Anthropic approved them, and on Enterprise plans the organization must allow it. Workaround: set `CLAUDE_CODE_SUBAGENT_MODEL=claude-sonnet-5-6` or `claude-opus-5-5` together with `CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1`, which runs every agent on that one model. Sonnet 5.6 has no such retention requirement
- The safety classifiers of Opus 5.6 and Sonnet 5.6 can decline research on breaking widely used cryptography. With `/config` → "Switch models when a message is flagged" set to "Ask each time", a flagged subagent fails instead of switching; "Switch automatically" lets it continue on a fallback model (the main conversation then also switches without asking)

### Claude Code settings that affect the plugin

| Setting or variable | Effect |
|---|---|
| `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` | Required by `team-develop` and `team-debug`; selects the teams engine in `continuous-improvement` |
| `CLAUDE_CODE_ENABLE_TODO_TOOLS=1` | Restores the shared task list (`TaskCreate`/`TaskUpdate`) on Claude Code 2.1.233+; without it the leads coordinate by messages |
| `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS` (default 20) | The largest fan-out in `team-develop` is 6 agents; lower limits produce `Concurrent subagent limit reached` |
| `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH` (default 3) | Teammates spawn at most foreground subagents; keep the default |
| `CLAUDE_CODE_SUBAGENT_MODEL` / `CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1` | Since 2.1.251 an agent definition's `model:` wins over `CLAUDE_CODE_SUBAGENT_MODEL`; `_FORCE` applies one model to every agent, teammate and workflow agent, ignoring the definitions (useful to run a whole team on a cheaper model) |
| `subagentPromptCacheTtl: "1h"` | In-process teammates default to a 5-minute prompt cache; `1h` cuts re-cache cost on long `team-develop` runs. `developer`, `architect` and `live-tester` also declare `experimental.cacheTtl: 1h` |
| `autoMemoryEnabled: false` / `CLAUDE_CODE_DISABLE_AUTO_MEMORY` | Turns the agents' `memory:` scopes into no-ops |
| `CLAUDE_CODE_SUBAGENT_EFFORT` | Effort for subagents whose definition sets none; every dev-agents agent pins `effort:`, so it does not change them |
| `permissions.denyInsteadOfPrompting: true` | A tool call that would wait on a permission prompt is denied and the turn continues, including in subagents and teammates; keeps unattended `continuous-improvement` runs from stalling on a prompt |
| `Skill(dev-agents:<name>)` in `permissions.allow`, for `continuous-improvement`, `solve-issue`, `team-develop`, `team-debug` | These skills declare `allowed-tools`, so Claude Code asks for approval when the model invokes one (a skill typed as `/dev-agents:<name>` is not asked). `/loop` and scheduled runs of `continuous-improvement` ask before each run since 2.1.325, and a chain such as `triage-and-solve` to `solve-issue` to `team-develop` asks at each step; the request is denied under `permissions.denyInsteadOfPrompting` and in `claude -p`. Add `Skill(dev-agents:<name>)` and, for invocations with arguments, `Skill(dev-agents:<name> *)` |
| `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` (default 600000) | How long `claude -p` waits idle for background agents after its final turn before it stops them; set `0` or a higher value for headless `continuous-improvement` cycles |
| `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1` | Since 2.1.337 `claude -p` in auto mode exits 1 with `is_error: true` when an action could not be checked; this variable opts out |
| `CLAUDE_CODE_RETRY_WATCHDOG=1` | Unattended retry mode for headless `continuous-improvement` cycles: keeps retrying 429 and 529 capacity errors. `CLAUDE_CODE_RETRY_WATCHDOG_MAX_SUBAGENT_MODEL_LIMIT_WAIT_MS` (2.1.336+) lets a subagent's wait end at some usage limits instead of sleeping until they reset |
| `CLAUDE_CODE_DISABLE_AGENT_PROGRESS_SUMMARIES=1` | Turns off subagent progress summaries and the requests that write them; saves tokens on large team runs |
| `CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1` | Code Mode (experimental, 2.1.323+): Claude calls tools from JavaScript. The plugin works in it; see [Code Mode](#code-mode) |

Agent-team limitations that apply to the team skills: one team per session, no nested teams, teammates spawn only foreground subagents, in-process teammates are not restored by `/resume`, and permission prompts from teammates are answered in the lead session.

### Agent memory

Each agent's `memory:` scope decides which entries load into every spawn. `developer`, `testing-engineer`, `code-reviewer`, `critic`, `live-tester`, `researcher`, `arch-analyst`, and `security-analyst` use `local` memory (`.claude/agent-memory-local/`, this repository only, gitignored by `init-project`): their lessons are mostly about one codebase, and user-wide entries from other projects would be loaded and then ignored. `local` rather than `project` keeps memory writes out of the working tree, which team-develop's preflight requires to be clean. `architect`, `performance-engineer`, `security-maintenance`, `cicd-devops`, `debugger`, `sdd-orchestrator`, and `tech-writer` keep `user` memory. Entries carry stack and repository tags, and each agent keeps its memory under 4 KB (stack skill, Memory hygiene). Since Claude Code 2.1.348 memory is advisory, not instructions: put rules that must hold in `CLAUDE.md` or `.claude/rules/`. Entries the switched roles wrote under `user` scope stay in `~/.claude/agent-memory/` and are no longer loaded; move the ones worth keeping into the repository's `.claude/agent-memory-local/<agent>/` by hand.

## Hooks

`hooks/hooks.json` ships five `PreToolUse` rules, implemented in `hooks/guard.sh`, that back role rules the prompts state, and two `SubagentStop` hooks: a handoff gate (`hooks/handoff-gate.sh`) and a token usage log (`hooks/usage-log.sh`), both described below. The prompt rule always applies; a hook backs it on a best-effort basis where the hook payload identifies the role.

| Rule | Tools | Effect |
|---|---|---|
| 1. Read-only roles | `Edit`, `Write`, `NotebookEdit` | For `critic`, `code-reviewer`, `arch-analyst`, `security-analyst`, `researcher`, and `live-tester`: denies the call when the target is an existing file inside the project root and outside its `.local/`. New files (handoffs, critic reproducers), a file the same role created with `Write` earlier in the same session (so a critic can iterate on its reproducer; the record is written at `PreToolUse`, so a denied or failed `Write` still leaves one, and the plan critic and `impl-critic` share the `critic` role), `.local/**`, agent memory (`<root>/.claude/agent-memory/`, `<root>/.claude/agent-memory-local/`, and anything inside the Claude config dir, `~/.claude` or `$CLAUDE_CONFIG_DIR`), and any other path outside the root such as `/tmp` are allowed |
| 2. Protected tests | `Edit`, `Write`, `NotebookEdit` | While `<root>/.local/protected-tests` exists, denies every caller on each path it lists (one root-relative path per line, dedicated test files only). Listed files are matched by file identity, so a symlink or hard link does not slip past. A resolved dev-agents role is also denied editing the marker itself; the main session and unresolved callers may |
| 3. Only the lead commits | `Bash` | Denies `git commit` and `git push` for a resolved dev-agents role. The command is tokenized (quotes, heredocs, `$(...)`, backticks, `bash -c`, `eval`, and the `env`, `command`, `builtin`, `exec`, `sudo`, `xargs`, `nice`, `time`, `timeout`, `nohup`, `stdbuf`, `noglob`, `if`/`while`/`!`/`{` prefixes, a superset of the wrappers Claude Code's own permission matcher strips), so it also catches `git -C "dir" commit`, `/usr/bin/git`, a quoted or quote-split `git` (`"gi"t`, `c\ommit`), io-number redirects before the command (`2>&1 git commit`), and backslash continuations, while the text of a quoted `--body` or a quoted heredoc is never mistaken for a command. A heredoc or here-string fed to `bash`, `sh`, `zsh`, or `dash` is read as a script, and `$(...)` or a backtick in an unquoted-delimiter heredoc body is read as a command. The main session, unresolved callers, and other plugins' agents are never blocked. A dev-agents agent run standalone as a subagent counts as a resolved role, so it cannot commit either |
| 4. Dependency existence | `Bash` | For every caller: denies `cargo add`, `npm`/`pnpm`/`yarn`/`bun` `add`, `install`, or `i`, `wally add`, `pesde add`, and the Python installs `uv add`, `uv pip install`, `uv tool install`, `pip install` (`pip3` too), `python -m pip install`, `poetry add`, `pdm add`, `pipenv install`, `pipx install`, and the Go installs `go get` and `go install <pkg>@<version>` (also behind `uv`, `poetry`, `pdm`, `pipenv`, or `hatch` `run`) of a plain registry name when crates.io, registry.npmjs.org, api.wally.run, registry.pesde.dev, pypi.org, or proxy.golang.org reports it does not exist (at most 5 names per call). Exempt: `--path`, `--git`, `--registry`, `--index`, URL, `file:`, `git+`, `workspace:`, and `link:` specs. Python exemptions: any run with `-i`/`--index-url`, `--extra-index-url`, `--default-index`, `--find-links`, `--no-index`, `--source`, or `--pypi-mirror`; paths, wheels and archives, URLs, `git+` specs, and `name @ url`; the arguments of `-r` and `-e`. Any run with a non-default registry (custom `registry=` or a scoped registry in `.npmrc`/`.yarnrc`, custom `[registries.*]` or `replace-with` in cargo config, or the matching env vars; default-registry auth lines and `crates-io` protocol settings do not count), found in the project (including `.cargo/config*` in parent directories), in the user's files (`~/.npmrc`, `~/.yarnrc*`, `$NPM_CONFIG_USERCONFIG`, `$CARGO_HOME/config.toml`), or in the environment. For PyPI a non-default index is an index table with a non-PyPI `url` in `pyproject.toml` (`[[tool.uv.index]]`, `[[tool.poetry.source]]`, `[[tool.pdm.source]]`) or in `uv.toml`, `pdm.toml`, or `Pipfile`; index keys (`index-url`, `extra-index-url`, `find-links`, `no-index`) in `pyproject.toml`, `uv.toml`, `pdm.toml`, `Pipfile`, or the pip config files; or one of the env vars `UV_INDEX`, `UV_DEFAULT_INDEX`, `UV_INDEX_URL`, `UV_EXTRA_INDEX_URL`, `UV_FIND_LINKS`, `UV_NO_INDEX`, `PIP_INDEX_URL`, `PIP_EXTRA_INDEX_URL`, `PIP_FIND_LINKS`, `PIP_NO_INDEX`, `PDM_PYPI_URL`, and `PIPENV_PYPI_MIRROR`; PyPI itself declared as the index does not count. A scoped npm package missing from the public registry only warns, since it may live on a private one. `Edit` or `Write` of `Cargo.toml`, `package.json`, `wally.toml`, `pesde.toml`, `pyproject.toml`, `requirements*.txt`, or `requirements*.in` only warns about newly added dependency lines that are not found; lines with a `path`, `git`, `workspace`, or `registry` key, npm object-valued entries, scoped npm names, and projects with an alternative registry are not looked up, so those names are never sent to a registry. In `pyproject.toml` the lookup covers quoted requirement strings that carry a version specifier or extras, and in the requirements files whole requirement lines; bare quoted names and `[tool.poetry.dependencies]` keys are not looked up. Lookups use `curl -q` with `--connect-timeout 2` and `-m 5`. A network error allows with a warning. The same tokenizer as rule 3 finds the commands, so `sudo npm install x`, `xargs cargo add x`, and `yarn workspace app add x` are checked (the workspace name is not a package), while package-manager words inside a quoted string are not; a non-literal word (`$VAR`, `$(...)`, a glob) is never treated as a package name. Only nonexistent packages are denied; an existing crates.io or npm package that is younger than `DEV_AGENTS_DEP_MIN_AGE_DAYS` (default 30) or has fewer than `DEV_AGENTS_DEP_MIN_DOWNLOADS` (default 100) downloads (last 90 days on crates.io, last month on npm and on PyPI, the warning names the window; the first upload of a PyPI package comes from the PyPI JSON API, its downloads from pypistats.org) only warns, including for hand-edited manifests. A metric missing from a 200 response gives no warning; a failed npm or pypistats.org downloads request warns that downloads were not verified; wally and pesde are checked for existence only; a Go module path is checked on proxy.golang.org for existence and age, never for downloads (Go publishes no download counts), and `Edit` or `Write` of `go.mod` warns about `require` lines added by hand, since `go get` and `go mod tidy` keep them consistent with `go.sum`. `Edit` or `Write` of `lakefile.toml` or `lakefile.lean` warns about newly added scoped `require`s (`scope/name`) that reservoir.lean-lang.org does not know, and about ones younger than `DEV_AGENTS_DEP_MIN_AGE_DAYS`; `git`, `path`, and unscoped requires are not looked up, and setting `RESERVOIR_API_URL` or `RESERVOIR_API_BASE_URL` skips the lookup. Lake has no add command, so no Bash command is checked. Lookups stop after 15 seconds per hook call |
| 5. Holdout tests | `Read`, `Grep`, `Glob`, `Bash` | While `<root>/.local/holdout/` exists, denies the `developer` role a `Read`, `Grep`, or `Glob` inside it or whose path or pattern names `.local/holdout`, and a `Bash` command that names it, so team-develop's holdout acceptance tests stay unseen until the lead runs them. Best effort: a search from a parent directory that reaches the directory without naming it is not caught. Calls by other roles skip the hook's parsing |

The project root is the git toplevel of the target file's nearest existing directory (fallback: the payload `cwd`), never `$CLAUDE_PROJECT_DIR`, so the hooks work inside `solve-issue` worktrees. Targets are canonicalized first (symlinks and `..`), and compared by file identity and, on case-folding volumes, case-insensitively (rules 1 and 2), so `.local/../src` does not pass the `.local/` check. A `..` that follows a missing directory cannot be resolved: it is denied for read-only roles and while the marker exists.

**Protected tests.** The `team-develop` lead writes the marker right after the acceptance-test commit and deletes it when the chain ends. The deny message tells a developer to report a test that contradicts the spec with `status: blocked`. A marker left behind by an aborted run is stale: delete `.local/protected-tests`. To unprotect a test the user accepts as wrong, the lead removes its line, the tester fixes it, the lead commits it, and the lead re-adds the line.

**Role resolution.** Rules 1, 3, and 5 read the payload's `agent_type` (`dev-agents:<role>` or the bare role; another plugin's agent type does not count). Without it, `agent_id` or `teammate_name` is looked up in `${CLAUDE_CONFIG_DIR:-~/.claude}/teams/*/config.json`, only in the team whose `leadSessionId` equals the payload `session_id`. A user-defined agent named like a dev-agents role (`developer`, `code-reviewer`, `debugger`, `architect`, ...) is therefore treated as that role, so rules 1, 3, and 5 apply to it. When nothing resolves, rules 1, 3, and 5 allow without a message. Rules 2 and 4 do not depend on the role.

**Assumption and one-time check.** Plain subagent payloads carry `agent_type` (documented); that teammate payloads carry `agent_type` or a matching `agent_id` or `teammate_name` is unverified. To check on your Claude Code version: add a temporary `PreToolUse` hook for `Read` to `.claude/settings.local.json` that appends its stdin to a file, start a new session (hooks load at session start), spawn one teammate that does a single `Read`, look for those fields in the log, and remove the hook. If teammates carry none of them, rules 1 and 3 cover subagents only.

**Handoff gate.** In an orchestrated run (the agent's first prompt has a `Handoff dir:` line), a dev-agents agent that stops without ever having written a `.local/handoff/**.md` file is sent back once to write it. The gate never blocks a standalone agent, a later turn once a handoff exists, a shutdown turn, or the second stop of a turn (`stop_hook_active`). It fails open without `jq` or a readable transcript; set `DEV_AGENTS_HANDOFF_GATE=0` to disable it. When the agent's final message holds the `## Handoff` block and the file it names exists, the gate passes without reading the transcript. An agent that reports through `SubagentHandback` (auto mode) is gated only on Claude Code 2.1.353+: earlier versions do not let a `SubagentStop` hook block it, so a missing handoff there is caught only by the lead's outcome table. The role list shared with `guard.sh` lives in `hooks/roles.sh`. `.github/scripts/test-handoff-gate.sh` replays synthetic payloads in the CI validate job.

**Usage log.** In an orchestrated run, every stop of a dev-agents agent appends one JSON line to `.local/handoff/{run-id}/usage.jsonl`: `{ts, agent, agent_id, role, model, input, output, cache_read, cache_write, turns, lines}`, the tokens from the agent's transcript (`message.usage` of each API response, counted once per response) since that agent's previous record, so a resumed teammate is never counted twice. The lead prints a per-role table with `hooks/usage-summary.sh` when the run ends (team-lead protocol, Token Usage), and team-develop puts the total in the PR body; `bench/score.sh` prints the same table for each chain run. The log covers teammates, not the lead's own session. The hook never blocks, adds well under 200 ms on a 5 MB transcript, and fails open like the gate; set `DEV_AGENTS_USAGE_LOG=0` to disable it. Before Claude Code 2.1.331 a `SubagentStop` hook could run before the transcript held the last reply, so the last response of a stop may be counted at the next stop or, on the final stop, not at all. `.github/scripts/test-usage-log.sh` runs in the CI validate job.

**Requirements and gaps.** The hooks, the handoff gate included, need `bash` and `jq` (rule 4 also `curl`); native Windows without bash is unsupported, and a missing `jq` produces a warning (once per session id, through a marker in the state directory; without a session id on every call) and allows the call. The hook keeps its state (the `jq` marker, the created-file records of rule 1, and lookup temp files) in `${TMPDIR:-/tmp}/dev-agents-guard-$UID`, used only when it is owned by the user and not a symlink. Edits made through `Bash` (`sed -i`, redirects) bypass rules 1 and 2. Rules 3 and 4 are best effort. Known misses: aliases, functions, and scripts run by name (`bash script.sh`), commands built from variables (`$GIT commit`), `ssh host <<EOF` and `bash <(...)` bodies, text piped into a shell (`echo "git commit" | bash`), `env --unset X git ...` (a long option with a separate value), `bash -c -- '...'`, `coproc git push`, `find -exec git commit`, `watch git push`, `git -c alias.x=commit x`, a non-literal command word such as `"$(which git)" commit`, `uv run --with`, `uvx`, `pipx run`, and packages named only inside a requirements file passed with `-r`. An interpreter anywhere on a line (even `echo hi | bash`) makes every heredoc and here-string on that line a script, which can wrongly deny a `git commit` text inside it. A heredoc inside an unquoted substitution (`--body "$(cat <<'EOF'` ... `EOF` ... `)"`) is tokenized as shell text (fail closed), so a body line that looks like `npm install <missing-package>` or `git commit` can be denied. A command over 32 KB, or nested more than 16 levels (or more than 3 levels of `bash -c`, `eval`, and shell-fed heredocs), is not checked: the hook only warns. `.github/scripts/test-hooks.sh`, `test-hooks-rules.sh`, and `test-docs-acceptance.sh` replay synthetic payloads and check the docs contracts; together with `bench/selftest.sh` they run in the CI validate job.

## Code Mode

In Code Mode (`CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1`, Claude Code 2.1.323+, terminal, `claude -p`, and the Agent SDK only) Claude calls its tools from JavaScript. The plugin needs no change for it; checked on 2.1.330, and rule 3 again on 2.1.339:

- The plugin does not keep Code Mode from starting.
- Each tool call a script makes reaches `hooks/guard.sh` under its usual name (`Bash`, `Edit`, `Write`), and a subagent's calls carry its `agent_type`, so rules 1 and 3 apply inside scripts. A shell command can arrive as `cd 'dir' && git commit`, which rule 3 matches.
- Edits made through a script's `$` shell helper are `Bash` calls, so they bypass rules 1 and 2 like any shell edit.
- A `PreToolUse` hook that times out refuses the call in Code Mode instead of letting it through. The guard's 60-second timeout leaves a margin over its own limits: rule 4 starts no registry lookup after 15 seconds and each lookup ends within 5 seconds (`curl -m 5`), and the tokenizer stops after 20 seconds.
- With agent teams on, Code Mode needs Claude Code 2.1.326+, and teammates run in it only in the in-process display mode; split-pane teammates start without it.
- A script Claude waits for stops after 10 minutes in total, which a long build can reach; only auto and bypass-permissions modes run scripts in the background, for up to 2 hours.

## LSP Support

The plugin configures six language server entries in `.lsp.json`. Each starts the first time Claude edits a file with one of its extensions; a missing binary shows as `Executable not found in $PATH` in the `/plugin` Errors tab and does not affect the other servers.

| Server | Extensions | Install |
|---|---|---|
| `rust-analyzer` | `.rs` | `rustup component add rust-analyzer` (or `brew install rust-analyzer`) |
| `typescript-language-server` | `.ts`, `.tsx`, `.mts`, `.cts`, `.js`, `.jsx`, `.mjs`, `.cjs` | `npm install -g typescript-language-server typescript` |
| Python type checker's server (`basedpyright-langserver`, `pyright-langserver`, `ty server`, or `pyrefly lsp`), started by `scripts/python-lsp.sh` | `.py`, `.pyi` | `uv tool install basedpyright` (or pyright, ty, pyrefly), or keep the checker as a dev dependency: the launcher puts the project's `.venv` first on `PATH` |
| `gopls`, started by `scripts/go-lsp.sh` | `.go` | `go install golang.org/x/tools/gopls@latest`, or pin it with a `tool` directive in `go.mod` |
| `lake serve`, started by `scripts/lean-lsp.sh` | `.lean` | install elan (`curl https://elan.lean-lang.org/elan-init.sh -sSf | sh`); the toolchain comes from `lean-toolchain` |
| `luau-lsp` | `.luau`, and `.lua` in Luau projects | `rokit add JohnnyMorganz/luau-lsp` (or a release binary on `PATH`) |
| `lua-language-server` | `.lua` in projects without Luau markers | `brew install lua-language-server` (or a LuaLS release binary) |

What Claude gains:

- **Instant diagnostics** — Claude sees errors and warnings immediately after each edit
- **Code navigation** — Go to definition, find references, hover information
- **Type information** — Full type awareness for code symbols

Agents use these features under the cross-profile language-server rule of the `stack` skill: they read the diagnostics after each edit, ask the server (hover, go to definition, find references, go to implementation) instead of assuming types and dependency APIs, and still run the type-check command as the gate.

rust-analyzer is configured with Clippy checks on save, all Cargo features, inlay hints, and proc-macro support. It starts through `scripts/rust-lsp.sh`: when the project's `rust-toolchain.toml` lacks the `rust-analyzer` component, the rustup proxy would exit with an error, so the script runs the default toolchain's rust-analyzer instead. Add `"rust-analyzer"` to the toolchain's `components` to use the matching version.

Go files go through `scripts/go-lsp.sh`. It starts the first gopls it finds: the one pinned by the `tool` directive of the root `go.mod`, then `gopls` on `PATH`, then `GOBIN` and `GOPATH/bin`, where `go install` puts it but `PATH` often does not reach. staticcheck checks are on. When no gopls is found, the launcher reports the install command on stderr.

Lean files go through `scripts/lean-lsp.sh`. `lake serve` resolves imports from the package directory, so the launcher starts it in the project root when that holds `lakefile.toml` or `lakefile.lean`, else in the one subdirectory that does (such as the lean-verify `formal/` package); with several such subdirectories it warns on stderr and starts from the root, where imports do not resolve. It takes `lake` from `PATH`, then `~/.elan/bin`. Open a file only after `lake build` (or `lake exe cache get` in Mathlib projects) or the server rebuilds dependencies first.

Luau and Lua files go through `scripts/lua-lsp.sh`. In Rojo or Wally projects it passes the Roblox type definitions to luau-lsp: it downloads them from `luau-lsp.pages.dev` into `~/.cache/dev-agents/` and refreshes them weekly. Set `LUAU_LSP_DEFINITIONS=<path>` to use your own file. `.lua` files go to luau-lsp when the project has a Luau marker (`default.project.json`, `wally.toml`, `pesde.toml`, `.luaurc`, `.config.luau`), and to lua-language-server otherwise. luau-lsp reads `sourcemap.json` at the project root, so keep `rojo sourcemap --watch -o sourcemap.json` running to resolve requires.

Python files go through `scripts/python-lsp.sh`. It starts the server of the type checker the project configures, so the diagnostics match the type-check gate: `[tool.basedpyright]` starts basedpyright; `pyrightconfig.json` or `[tool.pyright]` starts pyright; `ty.toml` or `[tool.ty]` starts ty; `pyrefly.toml` or `[tool.pyrefly]` starts pyrefly. Without such configuration it starts the first installed of the four. Set `DEV_AGENTS_PYTHON_LSP=basedpyright|pyright|ty|pyrefly` to choose one yourself. When the chosen server is not installed and the launcher falls back to another, it reports that on stderr. mypy has no language server, so in a mypy project the server is advisory and `mypy` decides. The launcher puts the project's `.venv` (or `venv`) first on `PATH` and sets `VIRTUAL_ENV`, so imports resolve against the project's packages; an environment kept outside `.venv` and `venv` (Poetry's cache, Hatch environments) is not found, and unresolved-import diagnostics for installed packages then point at a wrong interpreter.

> [!NOTE]
> If you also have the official `rust-analyzer-lsp`, `typescript-lsp`, or `pyright-lsp` plugin enabled, two servers handle the same files. Keep one of them.

## Development environment

### Using DevContainer (recommended)

This plugin includes a complete DevContainer configuration for isolated development with all tools pre-installed:

- Rust toolchain (latest stable) and Node.js LTS
- Claude Code CLI (automatically installed)
- Plugin auto-installed and ready to use
- Rust development tools (cargo-nextest, cargo-audit, sccache, etc.)
- TypeScript tooling (typescript, typescript-language-server, pnpm)
- Go tooling: Go 1.27.5 (pinned, checksum-verified release archive), `gopls`, `govulncheck`, and golangci-lint v2.16.0
- Python tooling: `uv` (a pinned, checksum-verified release binary) plus `basedpyright` and `ruff`, installed with `uv tool install`
- Lean tooling: elan 4.5.0 (pinned, checksum-verified release binary) with the Lean 4.37.1 toolchain
- Luau/Lua tooling: `rokit`, `luau-lsp`, and `lua-language-server` (pinned, checksum-verified release binaries) next to stylua and selene
- Git identity: the Dev Containers extension copies your host git config; the container mounts no host `.gitconfig` and runs no host-side command, so a missing host file or a Windows host without WSL does not block creation
- VS Code extensions for Rust and Markdown

**Quick start:**
1. Install [Docker Desktop](https://www.docker.com/products/docker-desktop) and [VS Code](https://code.visualstudio.com/)
2. Install the [Dev Containers extension](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers)
3. Open this project in VS Code
4. Press `F1` → Select "Dev Containers: Reopen in Container"
5. Wait for the container to build (about 15-20 minutes on a cold cache; the image was built only on aarch64, the x86_64 branch and container start are not verified)
6. Start using Claude Code: `claude`

### Manual setup

If not using DevContainer:
1. Install the toolchain of your stack: Rust via [rustup](https://rustup.rs), Node.js LTS via your version manager
2. Install Claude Code: `npm install -g @anthropic-ai/claude-code`
3. Load the plugin: `claude --plugin-dir /path/to/dev-agents --add-dir /path/to/dev-agents`

## Best practices

1. **Start with architecture** — Use architect when starting new projects
2. **Specify before coding** — Run `/sdd` to create BRD and spec before complex implementations
3. **Debug systematically** — Use debugger for compilation and runtime errors
4. **Maintain quality** — Regularly use code-reviewer before commits
5. **Security first** — Run security-maintenance on dependency updates
6. **Performance monitoring** — Use performance-engineer for optimization tasks
7. **Test coverage** — Engage testing-engineer for comprehensive testing
8. **Automation** — Set up CI/CD early with cicd-devops

## License

MIT
