# Rust — Project Init Facts

Applied by the `init-project` skill after `scaffold.sh` runs. Use it to review what the script generated.

## What the Scaffold Detects

- **Marker**: `Cargo.toml` at the root, or one level down (`src-tauri/Cargo.toml`, `native/Cargo.toml`) when the root has none.
- **Units**: with `[workspace]`, every `members` entry (simple globs such as `crates/*` are expanded); the root crate is included when the root manifest also has `[package]`. Without a workspace, the single `[package]`. Names come from each member's `[package] name`.
- **Not detected**: `exclude`d members, `default-members`, nested workspaces, members with `**` globs — add them to `coverage-status.md` by hand.

## Verify Skill Review

- **Build/Test**: `cargo build --workspace --all-features` and the test command from `toolchain.md`. If the project has mutually exclusive features, `--all-features` fails — replace it with the CI feature set (see `.claude/rules/branching.md` or the CI workflow).
- **Run**: one `cargo run --bin <name>` per binary target found in `src/main.rs` (named after the package), `src/bin/*.rs`, `src/bin/*/main.rs`, and `[[bin]] name = ...`. Fix the list when:
  - a `[[bin]]` entry points at `src/main.rs` (the package-named entry is then a duplicate — delete it);
  - the binary needs features (`cargo run --features full --bin <name> -- ...`) or `required-features`;
  - `default-run` is set (plain `cargo run` works);
  - the entry point is an example (`cargo run --example <name>`).
- **Library-only crates**: verification goes through the test suite and doc tests (`cargo test --doc`); add an example binary under `examples/` when an end-to-end flow needs a driver.

## Rule Templates

- `branching.md` pre-PR block: the full check suite from `toolchain.md`, with the CI feature set and env vars.
- `continuous-improvement.md` Test Configuration: `cargo run --features <flags> -- <args>`; debug output via `RUST_LOG=debug` (tracing/env_logger) and `RUST_BACKTRACE=1` for panics.
- Interfaces and critical paths usually map to binary crates, `serde` (de)serialization boundaries, and database migrations (`sqlx migrate`, `diesel migration`).

## .gitignore

The scaffold adds `.local/` and `.claude/agent-memory-local/` only. Confirm the project also ignores `/target`; `Cargo.lock` is committed for binaries and workspaces (and, per current Cargo guidance, may be committed for libraries too).

## Lint Baseline

The single lint baseline of the Rust profile; `architect.md`, `arch-inspect.md`, `security-audit.md`, `security.md`, and `toolchain.md` link here instead of restating it. `init-project` audits a project against it and reports gaps; it never edits manifests or lint configs. The scaffolded `verify` skill runs `cargo clippy --workspace --all-targets --all-features -- -D warnings` as its Lint step, and Claude Code runs that skill before each commit (2.1.286+), so the baseline gates commits without an extra hook.

```toml
# Cargo.toml
[workspace.lints.rust]
unsafe_code = "deny"
missing_docs = "warn"

[workspace.lints.clippy]
all = { level = "warn", priority = -1 }
pedantic = { level = "warn", priority = -1 }
unwrap_used = "warn"
expect_used = "warn"
undocumented_unsafe_blocks = "warn"
allow_attributes = "deny"
allow_attributes_without_reason = "deny"
```

```toml
# clippy.toml: EVERY clippy.toml in the repo (clippy uses the nearest file, with no inheritance)
allow-unwrap-in-tests = true
allow-expect-in-tests = true
```

```toml
# .cargo/config.toml (Cargo >= 1.97, rust-lang/cargo#16796; not part of the fingerprint)
[build]
warnings = "deny"
```

- **Group priority**: lint groups carry `priority = -1`; without it clippy reports `lint_groups_priority` once a member lint of the group is set in the same table.
- **Suppression** is `#[expect(lint, reason = "...")]` only; `#[allow]` and `#![allow]` are forbidden ([Lint Policy](toolchain.md#lint-policy)). Both lints are `deny`, not `warn`, so the ban holds in every clippy run, also without `-D warnings`. Neither lint catches an inner `#![allow]` that carries a `reason`: the audit searches for it with the command in the Lint Policy and lists every hit as a gap. `#[expect]` and `reason` need MSRV >= 1.81; a lower MSRV is itself a gap, not a licence for `#[allow]`.
- **`unsafe`**: workspace `deny`; a legitimate `unsafe` module carries `#[expect(unsafe_code, reason = "...")]`. A crate with no `unsafe` also gets `#![forbid(unsafe_code)]`; the workspace level stays `deny` because `forbid` cannot be relaxed by `#[expect]`.
- **Members** opt in with `[lints] workspace = true`; such a member cannot also have its own `[lints.*]` tables, so per-crate policy goes in a crate attribute.
- **`build.warnings = "deny"`**: while work is in progress, `cargo check --config build.warnings=warn` relaxes it.

Audit every item against the project and list each gap as an unchecked item.
