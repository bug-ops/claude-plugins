---
paths:
  - ".local/testing/**"
---

# Continuous Improvement

Project-specific instructions for the continuous improvement cycle.
This file is passed to the `live-tester`, `researcher`, `arch-analyst`, `security-analyst`, and `performance-engineer` agents by the `/dev-agents:continuous-improvement` skill.
Customize the sections below for this project.
The `paths` frontmatter keeps this file out of every session's context: it loads when a session works in the `.local/testing/` knowledge base, and the agents above read it directly.

## Test Configuration

<!-- Specify how to run the project for live testing. Keep the block for each stack the project uses. -->
<!-- Examples: -->
<!-- cargo run --features full -- --config .local/config/testing.toml -->
<!-- cargo run -- serve --port 8080 -->
<!-- pnpm run build && node dist/cli.js --config .local/config/testing.json -->
<!-- pnpm run dev -- --port 5173 -->
<!-- uv run --no-sync uvicorn app.main:app --port 8000 -->
<!-- go build -o .local/testing/bin/server ./cmd/server && .local/testing/bin/server -addr :8080 -->
<!-- lake build mytool && .lake/build/bin/mytool --input testdata/sample.json -->

```bash
# Rust
cargo run --features <flags> -- <args>
```

```bash
# TypeScript (use the project's package manager and scripts)
pnpm run build && node dist/<entry>.js <args>
```

```bash
# Python (use the project's package manager; --no-sync keeps the lockfile untouched)
uv run --no-sync <script-name> <args>
```

```bash
# Go (build the binary the way production does)
go build -o .local/testing/bin/<name> ./cmd/<name> && .local/testing/bin/<name> <args>
```

```bash
# Lean (build the executable target, then run the binary)
lake build <name> && .lake/build/bin/<name> <args>
```

```bash
# Luau / Roblox (server-side probes in a TEST experience; ids and key come from the environment)
rojo build test.project.json -o .local/testing/test.rbxl
rbxcloud luau execute -u "$TEST_UNIVERSE_ID" -i "$TEST_PLACE_ID" -f .local/testing/scripts/<probe>.luau
# Lune tools: lune run <script> <args>
```

For debug output:

```bash
# Rust
RUST_LOG=debug cargo run --features <flags> -- <args> 2>.local/testing/debug/session.log
```

```bash
# TypeScript (DEBUG applies to the `debug` package; use the project's logger level variable otherwise)
NODE_OPTIONS=--enable-source-maps DEBUG=* node dist/<entry>.js <args> 2>.local/testing/debug/session.log
```

```bash
# Python (-X dev: ResourceWarning, asyncio debug mode, faulthandler; use the project's log-level switch as well)
PYTHONWARNINGS=default uv run --no-sync python -X dev -m <package> <args> 2>.local/testing/debug/session.log
```

```bash
# Go (use the project's slog level flag or env var as well; GODEBUG=gctrace=1 for memory behaviour)
GOTRACEBACK=all .local/testing/bin/<name> <args> 2>.local/testing/debug/session.log
```

```bash
# Lean (a panic prints and continues with a default value unless LEAN_ABORT_ON_PANIC=1)
LEAN_ABORT_ON_PANIC=1 .lake/build/bin/<name> <args> 2>.local/testing/debug/session.log
```

```bash
# Luau (fetch the task logs after the probe finishes; Lune writes to stdout/stderr)
lune run <script> <args> > .local/testing/debug/session.log 2>&1
```

## Project Subsystems

<!-- List key subsystems to track in coverage-status.md. -->
<!-- Units are auto-detected (Rust workspace crates, TypeScript workspace packages, Python distributions and uv workspace members, Go modules, Luau/Lua packages and Rojo projects, Lean packages), but add -->
<!-- logical subsystems that don't map 1:1 to crates or packages. -->
<!-- Example: -->
<!-- - agent-loop — core decision loop -->
<!-- - llm-backends — provider integrations -->
<!-- - memory — persistence and retrieval -->

## Interfaces

<!-- List all supported I/O interfaces for cross-interface consistency testing. -->
<!-- Example: -->
<!-- - CLI: cargo run --features full -->
<!-- - TUI: cargo run --features full -- --tui -->
<!-- - Web UI: pnpm run dev, driven with Playwright -->
<!-- - HTTP API: uv run --no-sync uvicorn app.main:app, driven with curl -->
<!-- - gRPC API: .local/testing/bin/server, driven with grpcurl -->
<!-- - Telegram: send prompts via bot -->
<!-- - Web API: POST /api/v1/chat -->

## Critical Paths

<!-- Features that MUST be live-tested before any PR that touches them. -->
<!-- These are prone to silent breakage not caught by unit tests. -->
<!-- Example: -->
<!-- - LLM request/response serialization (claude.rs, openai.rs) -->
<!-- - Database migrations -->
<!-- - Config parsing and validation -->
<!-- - Request validation schemas (zod/valibot) at API boundaries -->

## Environment Setup

<!-- Required external dependencies for live testing. -->
<!-- Example: -->
<!-- - API keys: resolved from age vault (cargo run -- vault get KEY_NAME) -->
<!-- - Database: SQLite at .local/testing/data/test.db -->
<!-- - External services: Ollama running on localhost:11434 -->

## Version Support Policy

<!-- Which language, runtime, and tool versions the project supports, and when a version is dropped or added. -->
<!-- The researcher's environment survey follows it; without one it uses the ecosystem default. -->
<!-- Example: -->
<!-- - Rust: MSRV = stable minus 4; raised only in minor releases -->
<!-- - Node.js: every LTS line until its end of life; production runs the newest Active LTS -->
<!-- - Python: 3.12+ because of the customer's RHEL 10 hosts; do not propose a raise before 2027 -->
<!-- - Base images: Debian stable -->

## Reference Projects

<!-- List competitor or reference projects for competitive parity monitoring. -->
<!-- Format: Name — Stack — What to watch -->
<!-- Example: -->
<!-- - ProjectX — Rust — tool execution model, context management -->
<!-- - ProjectY — TypeScript — plugin system, UX patterns -->
<!-- - ProjectZ — Python — data model, API ergonomics -->
<!-- - ProjectW — Go — concurrency model, CLI design -->

## Security Scope

<!-- Guidance for the security-analyst vulnerability audit. -->

<!-- Trust boundaries — where untrusted input enters the system. -->
<!-- The audit prioritizes code reachable from these. -->
<!-- Example: -->
<!-- - HTTP request bodies (handlers in api/) -->
<!-- - CLI arguments and config files -->
<!-- - Messages deserialized from the message queue -->

<!-- Accepted risks — findings that are known and intentionally allowed, -->
<!-- so the audit does not re-file them each cycle. -->
<!-- Example: -->
<!-- - unsafe in ffi/ is reviewed and documented (SAFETY comments present) -->
<!-- - md5 in checksum.rs is a non-security content hash, not a security primitive -->
<!-- - dangerouslySetInnerHTML in Markdown.tsx renders sanitized (DOMPurify) output only -->

<!-- Sensitive assets — what an attacker would target. -->
<!-- Example: -->
<!-- - API keys resolved from the age vault -->
<!-- - User password hashes in the accounts table -->

## Testing Notes

<!-- Any project-specific testing instructions not covered above. -->
<!-- - Known limitations or permanent blockers -->
<!-- - Features that require special hardware or services -->
<!-- - Seasonal or time-sensitive test considerations -->
