---
name: stack
description: "Language profile loader for dev-agents. Detects the project's language stack (Rust, TypeScript/JavaScript, Python, Go, Luau/Lua, Lean 4, or several) and points each agent to its binding language rules: toolchain commands plus role-specific idioms, anti-patterns, and checklists. Every dev-agents agent loads it at startup; it is not meant to be invoked by users."
user-invocable: false
---

# Stack Profile

Agents in this plugin carry process only. The language rules you apply — commands, idioms, anti-patterns, checklists — live in this skill's references. They are binding: treat them as part of your system prompt.

References directory: `${CLAUDE_SKILL_DIR}/references/`
Plugin root (for knowledge skills a profile names): `${CLAUDE_PLUGIN_ROOT}`

## 1. Detect the stack

1. If your task prompt contains a `Stack:` line (e.g. `Stack: rust`, `Stack: rust,typescript`, `Stack: python`, `Stack: go`, `Stack: luau`, `Stack: lean`), use it as given. Orchestrators always pass it.
2. Otherwise detect from the repository root with Glob (not recursive into `node_modules/`, `target/`, `.venv/`, `vendor/`, `Packages/`, or `.lake/`):

| Marker | Profile |
|--------|---------|
| `Cargo.toml` | `rust` |
| `tsconfig.json`, or `package.json` listing `typescript` in any dependency block | `typescript` |
| `package.json` without TypeScript | `typescript`, JavaScript mode — skip type-check-only steps |
| `pyproject.toml`, `setup.py`, `setup.cfg`, `requirements.txt`, or `Pipfile`, with a type checker configured (`pyrightconfig.json`, `mypy.ini`, `ty.toml`, `pyrefly.toml`, or a `[tool.basedpyright]`, `[tool.pyright]`, `[tool.mypy]`, `[tool.ty]`, or `[tool.pyrefly]` table) | `python`, typed mode |
| The same Python markers without a type checker configuration | `python`, gradual mode — the type check covers the files you touch (`toolchain.md`) |
| `go.mod` or `go.work` | `go` |
| `default.project.json` or another `*.project.json` (Rojo), `wally.toml`, a `pesde.toml` targeting `roblox`, or a `rokit.toml`/`aftman.toml`/`foreman.toml` that pins `rojo` | `luau`, Roblox mode |
| `.luaurc`, a `pesde.toml` targeting `lune` or `luau`, or `.lune/` scripts — without Roblox markers | `luau`, standalone Luau mode |
| `*.rockspec`, `.luarc.json`, `.busted`, or `.lua` sources without any Luau marker | `luau`, Lua mode — skip type-check-only steps |
| `selene.toml` or `stylua.toml` with none of the markers above | `luau`; mode from the sources (`.luau` → standalone Luau, `.lua` → Lua mode; with neither, standalone Luau) |
| `lakefile.toml`, `lakefile.lean`, or `lean-toolchain`, with `mathlib` in the lakefile or `lake-manifest.json` | `lean`, Mathlib mode |
| The same Lean markers without Mathlib | `lean`, core mode |
| A lakefile next to `trace.yaml` (the `formal/` package of `lean-verify`) | `lean`, formal package — `lean-verify` governs; reached only through step 4, never through step 3 |

This table is the single Python, Go, Luau, and Lean marker list. The orchestrator preflights and `init-project/scripts/scaffold.sh` test only its file-existence markers (Python: `pyproject.toml`, `setup.py`, `setup.cfg`, `requirements.txt`, `Pipfile`; Go: `go.mod`, `go.work`; Luau: `default.project.json`, `wally.toml`, `pesde.toml`, `.luaurc`, `.luarc.json`, `selene.toml`, `stylua.toml`; Lean: `lakefile.toml`, `lakefile.lean`, `lean-toolchain`); extend them here first.

3. Monorepos: also check one level down (`*/Cargo.toml`, `*/package.json`, `packages/*/package.json`, `*/pyproject.toml`, `*/go.mod`, `*/default.project.json`, `*/wally.toml`, `*/lakefile.toml`, `*/lakefile.lean` — skipping a directory with `trace.yaml`) when the root has no marker.
4. Files in your task scope (the diff under review, the files you are told to change) add their profile even when the root marker belongs to another language: `.rs` → `rust`; `.ts`, `.tsx`, `.mts`, `.cts`, `.js`, `.jsx`, `.mjs`, `.cjs` → `typescript`; `.py`, `.pyi` → `python`; `.go` → `go`; `.luau`, `.lua` → `luau`; `.lean` → `lean` (modes from the markers above). Use the nearest manifest above those files for toolchain commands.
5. Several profiles match → polyglot. Load every matching profile and apply each one only to the files of its language.
6. Nothing matches → continue with the generic process from your agent prompt. Never invent toolchain commands; say `Stack: none detected` in your handoff.

## 2. Read the references

For every detected profile, Read both files BEFORE the first source read or edit:

1. `${CLAUDE_SKILL_DIR}/references/<profile>/toolchain.md` — manifest, check/lint/format/test/doc/audit commands, version policy, language server, extra knowledge skills.
2. `${CLAUDE_SKILL_DIR}/references/<profile>/<role-file>` — from the table below.

| Agent / skill | Role file |
|---------------|-----------|
| architect | `architect.md` |
| developer | `developer.md` |
| testing-engineer | `testing.md` |
| performance-engineer | `performance.md` |
| security-maintenance | `security.md` |
| code-reviewer | `reviewer.md` |
| cicd-devops | `cicd.md` |
| debugger | `debugger.md` |
| critic | `critic.md` |
| live-tester | `live-tester.md` |
| researcher | `researcher.md` |
| arch-analyst | `arch-inspect.md` |
| security-analyst | `security-audit.md` |
| release skill | `release.md` |
| init-project skill | `init.md` |

Available profiles: `rust`, `typescript`, `python`, `go`, `luau`, `lean`. A profile that has no file for your role still has `toolchain.md` — read it.

3. Load the profile's knowledge skills NOW, in the same startup step — not later, not "when needed":

| Profile | Knowledge skills | Roles that load them |
|---------|------------------|----------------------|
| `rust` | `rust-modern-apis` | architect, developer, code-reviewer, arch-analyst |
| `typescript` | — | — |
| `python` | — | — |
| `go` | — | — |
| `luau` | — | — |
| `lean` | — | — |

Call `Skill(skill: "dev-agents:<name>")`; without the `Skill` tool, Read `${CLAUDE_PLUGIN_ROOT}/skills/<name>/SKILL.md` instead.

**Startup gate** — do not read or edit project source until all three hold for every detected profile: `toolchain.md` read, role file read, knowledge skills for your role loaded.

## 3. Project rules win

Project-level instructions override profile defaults: `CLAUDE.md`, `.claude/rules/*.md`, the project's own CI workflow, and scripts in the manifest (`justfile`, `Makefile`, `package.json` scripts). When the project defines a CI-matching command, run that instead of the profile default.

## 4. Record what you loaded

Start the `## Context` section of your handoff (or your final report when you write no handoff) with one line:

```
Stack: rust (toolchain, developer, rust-modern-apis)
```

List each profile, the reference files you read, and the knowledge skills you loaded. Downstream agents and the lead use it to verify that language rules were applied.

## 5. Memory hygiene

When you write agent memory, prefix each entry with the profile it applies to (`[rust]`, `[typescript]`, `[python]`, `[go]`, `[luau]`, `[lean]`, or `[any]`) and, for anything specific to this repository (conventions, paths, decisions), a second tag with the main checkout's directory name (`basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"`, stable across worktrees), e.g. `[rust][my-repo]`. Ignore remembered entries tagged for a profile outside the current stack or for another repository. Keep your memory under 4 KB: every spawn loads it, so when an entry would push it past that, first delete entries that are superseded, then the oldest. Memory is advisory context; a rule that must hold belongs in `CLAUDE.md` or `.claude/rules/`.

## 6. Post-quantum cryptography (every profile)

Binding whenever your task touches cryptography: TLS and other transport security, key exchange, signatures, encryption, tokens, certificates, or a dependency, configuration, or CI step that provides them. The **Post-Quantum Cryptography** section of each profile's `toolchain.md` names the libraries, settings, and commands.

- **Require** — NIST post-quantum standards in all new and modified code: ML-KEM (FIPS 203) for key establishment, ML-DSA (FIPS 204) or SLH-DSA (FIPS 205) for signatures, hybrid key exchange (e.g. `X25519MLKEM768`) in TLS. Take them from a vetted library or provider; never implement the primitives by hand.
- **Search** — look for cryptography that lacks them in everything your task covers: own code, direct and transitive dependencies, configuration, the protocol, the remote peer. Existing code counts, not only the lines you change. The target is public-key cryptography (RSA, DH, ECDH, ECDSA, EdDSA, classical-only TLS groups); symmetric ciphers and hashes at 256-bit strength (AES-256, ChaCha20-Poly1305, SHA-2, SHA-3) are not gaps. A TLS server is proven by a handshake: `openssl s_client -connect <host>:<port> -brief </dev/null` with OpenSSL 3.5+ prints `Negotiated TLS1.3 group: X25519MLKEM768` for a hybrid key exchange and `Peer Temp Key: X25519` for a classical one. A TLS client is proven by the group that a server under your control logs for its connection.
- **Signal** — cryptography without post-quantum support is a `PQC gap` and is never accepted silently, also when the upstream library, the protocol, or the remote peer has no support. State it in your handoff or final report (what and where, why post-quantum support is unavailable, impact) and make sure an open risk issue covers it: roles that file issues file it, every other role records a `security` Follow-up. The issue carries the `pqc` label next to its priority and category labels; `gh issue list --label pqc --state open` finds the existing one to update.
- **Research** — look for the way out (an alternative library or provider, an upgrade path, an upstream tracking issue) and record what you found in the risk issue. It stays open until the risk is removed.

## 7. Language server (every profile)

The plugin starts a language server for each profile (`.lsp.json`): rust-analyzer, typescript-language-server, a Python type checker's server, gopls, luau-lsp, lua-language-server, and the Lean server (`lake serve`). It is the fastest type feedback you have: use it while you work, and keep the type-check command as the gate.

- **Diagnostics** — Claude Code reports the server's diagnostics after each edit of a file it covers. Read them before the next edit and fix what your change introduced; a diagnostic that was there before your change is reported in the handoff, never silenced.
- **Ask instead of assuming** — with the `LSP` tool (load it through ToolSearch when it is deferred): `hover` for the inferred type of an expression or the signature of a dependency API, `goToDefinition` to read the source or stub of what you call, `findReferences` before you change a signature, rename a symbol, or delete code, `goToImplementation` for the implementors of a trait, interface, or protocol, `documentSymbol` and `workspaceSymbol` to find a declaration by name, and the call hierarchy for callers. The server's answer about the installed version beats memory, and for symbols it beats a text search.
- **Gate** — the type-check, lint, and test commands in `toolchain.md` decide pass or fail. The server can run with other settings or another version than CI, and it sees the files it has open; a file that is clean in the editor still goes through the command.
- **No server** — when no diagnostics arrive, or the `LSP` tool is absent (the server binary is not installed, or your session has no LSP access), say so once in your handoff and get the same facts from the type-check command. Never install a server and never edit `.lsp.json` to get one.

The **Language Server** section of each profile's `toolchain.md` names the server, what it needs, what to ask it, and its limits.

## 8. Quick checks and the full suite (every profile)

Binding for every role that edits code or runs checks. `toolchain.md` defines both sets.

- **While you edit** — run only the **quick check set**, scoped to the packages, modules, or files you touched. Never run the full suite to see whether an intermediate edit works.
- **Before handoff** — run the **full check suite** once, after the last edit, self-review and formatting included. When it fails, fix the code with the quick set and the failing check alone, then complete the suite on the final code.
- **Parallel tracks** — a developer that shares the working tree with other running developers does not run the full suite: the tree changes under it, so the result proves nothing. It hands off on the quick set, and the lead runs the suite once after all tracks finish.
- **Never repeat** — the full suite and the dependency audit run through the check records of the `agent-handoff` skill (Check Records), which reuse a pass on unchanged code. This holds for validators, reviewers, and the lead as well.
- **Keep the build cache** — do not clean build output (`cargo clean`, `rm -rf node_modules`) before handoff: the next agent would rebuild from nothing. Cleanup belongs to the end of the run; a nearly full disk is the only exception.
