# Claude Plugins Collection

A curated collection of specialized plugins for Claude Code CLI, designed to enhance development workflows with domain-specific expertise.

## Overview

This repository contains plugins that extend Claude Code's capabilities with specialized agents, tools, and workflows for various development domains. Each plugin provides a set of expert agents tailored to specific aspects of software development.

## Available plugins

### dev-agents (`dev-agents`)

[![Version](https://img.shields.io/badge/version-4.5.0-blue)](./dev-agents)
[![License](https://img.shields.io/badge/license-MIT-green)](./dev-agents/LICENSE)

Language-agnostic development agents covering the whole development lifecycle, with stack profiles for **Rust**, **TypeScript/JavaScript**, **Python**, **Go**, **Luau/Lua** (including Roblox), and **Lean 4**. Agents carry the process; the `stack` skill detects the project's language and loads the matching rules: toolchain commands, idioms, anti-patterns, and checklists per role. Polyglot repositories load every matching profile.

Formerly `rust-agents` (1.x). See the [migration notes](./dev-agents/README.md#migrating-from-rust-agents-1x).

**Location**: [`./dev-agents`](./dev-agents)

**Key features**:
- 15 specialized agents (opus/sonnet) that apply per-language rules from the `stack` skill
- 24 productivity skills:
  - **stack** — Stack detection and per-language reference loader (Rust, TypeScript, Python, Go, Luau/Lua, Lean 4); loaded by every agent at startup
  - **team-develop** — Multi-agent development orchestration with peer-to-peer communication; Step 0 classifies tasks into one of ten chains (`new-feature`, `spec-driven`, `task-loop`, `bug-fix`, `refactoring`, `security`, `docs`, `dependency`, `performance`, `ci-cd`) and runs only the agents that chain needs
  - **team-debug** — Multi-agent root cause investigation: debugger + live-tester (runtime, conditional) in parallel → security always, architect and perf conditionally → consolidated report → user decides next steps
  - **team-lead** — Shared lead protocol for the orchestrators: tool loading, spawn template, teammate outcomes, shutdown
  - **agent-handoff** — Inter-agent context sharing and teammate rules
  - **solve-issue** — Solve GitHub issues end-to-end via worktree + team-develop
  - **triage-and-solve** — Triage open issues and draft security advisories by priority, group, and solve
  - **github-issues** — GitHub issue mechanics for every agent that files or manages issues: types, relations, statuses, duplicates, artifacts
  - **continuous-improvement** — Orchestrates live-tester + researcher + arch-analyst + security-analyst agents for a full CI cycle; `full` ends with a performance audit, and the `perf` focus runs it alone
  - **live-testing** — Live execution of the built artifact, anomaly detection, coverage tracking, bug filing
  - **rex-terminal** — Real-terminal driver loaded by live-tester and debugger: TUI apps, REPLs, prompts, interactive debuggers, and long-running servers via Rex (optional), tmux, or batch fallback
  - **research-protocol** — Dependency monitoring, new dependency APIs, language and toolchain version support, research & innovation, competitive parity
  - **arch-inspect** — Architecture and code-quality audit protocol (type safety, modularity, testability, readability, DRY, async)
  - **security-audit** — Vulnerability audit protocol (dependency advisories, unsafe and escape-hatch code, secrets, injection, crypto and post-quantum readiness, auth, crash-DoS, supply chain)
  - **lean-verify** — Opt-in Lean 4 formal verification (experimental): executable model as a differential-testing oracle, human-approved theorem statements traced to spec requirements, and a mechanical proof gate; loaded only when the repository has `formal/trace.yaml`
  - **init-project** — Scaffold project infrastructure for the plugin (Rust, TypeScript, Python, Go, Luau/Lua, Lean 4, polyglot); `--formal` adds the Lean package for `lean-verify`
  - **release** — Release preparation: version bump, changelog, docs refresh
  - **readme-generator** — Professional README generation
  - **mdbook-tech-writer** — Technical documentation with mdBook
  - **obsidian-zettelkasten** — Obsidian knowledge base with Zettelkasten method
  - **sdd** — Spec-Driven Development workflow
  - **spec-from-stream** — Business requirements from stream-of-consciousness (BRD/SRS/NFR)
  - **fast-yaml** — YAML validation, formatting, and conversion
  - **rust-modern-apis** — Lookup table for stable Rust APIs added in 1.89–1.101 (loaded by the Rust profile)
- rust-analyzer, typescript-language-server, a Python type checker's language server (basedpyright, pyright, ty, or pyrefly), gopls, luau-lsp, lua-language-server, and the Lean server (`lake serve`) LSP integration
- Proactive triggers for automatic agent selection

**Agents included**:
| Agent | Model | Specialization |
|-------|-------|---------------|
| architect | opus | Type-driven architecture, module and package boundaries, strategic decisions |
| developer | sonnet | Idiomatic, type-safe feature implementation |
| testing-engineer | sonnet | Test coverage, test infrastructure, benchmarks |
| performance-engineer | sonnet | Profiling, optimization, build speed, read-only audits, machine-code analysis of hot paths |
| security-maintenance | opus | Security scanning, vulnerability assessment, dependency management |
| code-reviewer | sonnet | Quality assurance, standards compliance, code review |
| cicd-devops | sonnet | GitHub Actions, cross-platform testing, workflows |
| debugger | sonnet | Error diagnosis, runtime debugging, crash analysis |
| critic | opus | Adversarial design critique, assumption stress-testing, scope and code-growth enforcement |
| sdd-orchestrator | sonnet | Full-cycle SDD orchestrator: spec/plan/tasks by default, BRD/SRS/NFR on request → knowledge base |
| live-tester | sonnet | Live execution, anomaly detection, coverage tracking, bug filing |
| tech-writer | sonnet | User-facing documentation with mdBook, progressive disclosure |
| researcher | sonnet | Dependency monitoring, new dependency APIs, security advisories, language and toolchain versions, research, competitive parity |
| arch-analyst | opus | Architecture audits: type system anti-patterns, DRY violations, structure, async defects |
| security-analyst | opus | Vulnerability audits: dependency advisories, unsafe code, secrets, injection, crypto misuse, post-quantum readiness, auth, supply chain |

**Best for**: Rust, TypeScript, Python, Go, Luau/Lua, and Lean 4 projects, Roblox experiences and polyglot repositories included, requiring expert guidance in architecture, performance, security, testing, DevOps, or multi-agent team workflows.

[→ Read full documentation](./dev-agents/README.md)

## Installation

### Quick start: Install from marketplace

The easiest way to install plugins is via the marketplace:

```bash
# Add the marketplace
claude plugin marketplace add bug-ops/claude-plugins

# Install the dev-agents plugin
claude plugin install dev-agents@claude-dev-agents
```

This method provides automatic updates and centralized plugin management.

### Alternative: Install from local directory

For development or testing, load the plugin directly from a local path:

```bash
# Load for one session
claude --plugin-dir ./dev-agents

# Or install from the local directory
claude plugin install /path/to/claude-plugins/dev-agents
```

### Prerequisites

- [Claude Code CLI](https://docs.claude.com/claude-code) installed and configured
- The toolchain of the stack you work in:
  - Rust: Rust 1.85+, rust-analyzer for LSP support
  - TypeScript: Node.js LTS, the project's package manager, typescript-language-server for LSP support
  - Python: a supported CPython interpreter, the project's package manager (uv, Poetry, PDM, Pipenv, Hatch, or pip), and one of basedpyright, pyright, ty, or pyrefly for LSP support
  - Go: the Go toolchain (the `go` directive of `go.mod` is the version floor), golangci-lint v2, and gopls for LSP support
  - Lean: elan with the toolchain pinned in `lean-toolchain` (Lake ships with it); `lake serve` for LSP support
  - Luau/Roblox: the tools pinned in the project's `rokit.toml` (Rojo, Wally or pesde, StyLua, selene, luau-lsp, Lune); Lua: the target Lua version, LuaRocks, lua-language-server

## Usage

Once installed, agents from the plugins become available in Claude Code:

```bash
# Start Claude Code
claude

# View available agents
/agents

# Agents will be automatically suggested based on your task
```

### Example workflow

```
User: "I want to create a new Rust web service with database integration"
Claude: → /team-develop detects stack rust, classifies as new-feature
        → architect → critic → developer → validators → reviewer → commit

User: "Add rate limiting to the Express API"
Claude: → /team-develop detects stack typescript, classifies as new-feature
        → same chain; every agent loads the TypeScript profile

User: "Add an order-export endpoint to the FastAPI service"
Claude: → /team-develop detects stack python (typed mode when a type checker is configured), classifies as new-feature
        → same chain; the configured type checker gates every step like the tests, with no blanket suppressions

User: "Add a retry policy to the Go HTTP client"
Claude: → /team-develop detects stack go (go.mod), classifies as new-feature
        → same chain; `go vet`, golangci-lint (no unchecked type assertions, no ignored errors), and `go test -race` gate every step

User: "Add a verified binary search to the Lean library"
Claude: → /team-develop detects stack lean (lakefile.toml, core mode), classifies as new-feature
        → same chain; `lake build --wfail`, `lake test`, and the `#print axioms` audit (no `sorry`, no `native_decide`) gate every step

User: "Add a trading system between players to my Roblox game"
Claude: → /team-develop detects stack luau (Roblox mode), classifies as new-feature
        → same chain; remote validation, session-locked persistence, and server authority come from the Luau profile

User: "Draft a spec for a multi-tenant billing module — no code yet"
Claude: → /team-develop classifies as spec-driven
        → architect → critic → sdd-orchestrator → reviewer → commit spec → open follow-up implementation issue

User: "My service is timing out under load"
Claude: → /team-debug: debugger (+ live-tester) investigates → parallel review (security, arch and perf conditionally)
        → consolidated report (root cause + critical fixes + follow-up items) → user decides next steps
```

> [!TIP]
> Agents can delegate work to other agents using the handoff protocol, preserving context between transitions.

## Repository structure

```
claude-plugins/
├── README.md                   # This file
├── .gitignore
├── .claude-plugin/
│   └── marketplace.json        # Marketplace catalog
├── .local/                     # Working documents and reports (gitignored)
├── bench/                      # On-demand benchmark: team-develop chain vs a single developer agent on 6 fixture tasks via claude -p (see bench/README.md)
├── dev-agents/                 # dev-agents plugin (includes team orchestration)
│   ├── README.md
│   ├── .claude-plugin/
│   │   └── plugin.json
│   ├── .lsp.json              # rust-analyzer, typescript-language-server, Python type checker server, gopls, luau-lsp, lua-language-server, lake serve
│   ├── .devcontainer/
│   ├── hooks/                 # PreToolUse guard and SubagentStop handoff gate (guard.sh, handoff-gate.sh, hooks.json)
│   ├── agents/                # 15 specialist agents
│   └── skills/                # 24 skills; stack/references/{rust,typescript,python,go,luau,lean}/ hold the language rules
└── [future-plugins]/           # Additional plugins
```

## Marketplace

This repository provides a Claude Code plugin marketplace at `.claude-plugin/marketplace.json`.

### Using the marketplace

```bash
# Add marketplace from GitHub
claude plugin marketplace add bug-ops/claude-plugins

# List available plugins
claude plugin list

# Install a plugin
claude plugin install dev-agents@claude-dev-agents

# Update marketplace and plugins
claude plugin marketplace update claude-dev-agents
```

### Adding to project settings

For team use, add the marketplace to `.claude/settings.json`:

```json
{
  "extraKnownMarketplaces": {
    "claude-dev-agents": {
      "source": {
        "source": "github",
        "repo": "bug-ops/claude-plugins"
      }
    }
  },
  "enabledPlugins": {
    "dev-agents@claude-dev-agents": true
  }
}
```

This ensures team members are prompted to install the marketplace and plugins when they trust the project.

## Development environment

### Using DevContainer

Each plugin may include DevContainer configurations for isolated development. See individual plugin documentation for details.

## Plugin development guidelines

When creating new plugins for this repository:

1. **Structure**:
   - Each plugin in its own directory
   - Include `.claude-plugin/` configuration
   - Provide comprehensive README.md
   - Use `.devcontainer/` for development environment (optional but recommended)

2. **Documentation**:
   - All documentation in English
   - Clear usage examples
   - Installation instructions
   - Requirements and dependencies

3. **Agents**:
   - Focused, single-responsibility agents
   - Clear specialization boundaries
   - Appropriate model selection
   - Distinct color coding for easy identification
   - Include handoff protocol for multi-agent workflows

4. **Best practices**:
   - Follow [Microsoft Rust Guidelines](https://microsoft.github.io/rust-guidelines/agents/all.txt) for Rust-related plugins
   - Use `.local/` directory for working documents
   - Include version information
   - Add comprehensive examples

## Contributing

Contributions are welcome! To add a new plugin or improve existing ones:

1. Create a new directory for your plugin
2. Include `.claude-plugin/` configuration
3. Write comprehensive documentation
4. Test thoroughly with Claude Code
5. Submit a pull request

Removing a gate (critic, impl-critic, perf, security, reviewer) or trimming an agent or skill prompt requires a measurement: run `bench/run.sh` against the base checkout and the branch (`--plugin-dir`) and include both tables in the PR; see `bench/README.md` for what the bench measures.

To add a language to dev-agents, add `dev-agents/skills/stack/references/<language>/` with a `toolchain.md` and one file per role, then extend the detection table in `stack/SKILL.md`.

## Roadmap

Future ideas:
- Database management and optimization
- Cloud infrastructure (AWS, Azure, GCP)

## License

MIT
