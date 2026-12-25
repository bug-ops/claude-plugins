# Rust Toolchain Profile

## Project Facts

- **Manifest**: `Cargo.toml`. A `[workspace]` table means a workspace; members live under `members = [...]`.
- **Edition**: read `edition` from the manifest (2024 for new code).
- **Version policy (MSRV)**: `rust-version = "X.Y"` in `Cargo.toml` (or `[workspace.package]`). Never use an API, syntax, or lint newer than the declared MSRV. Raising MSRV is a breaking change.
- **Dependencies**: in a workspace, versions are declared once in the root `[workspace.dependencies]` and crates use `dep = { workspace = true }`; keep entries alphabetical. Check the latest version (context7 or crates.io) before adding one.
- **Dependency APIs**: never call one from memory. Check the version pinned in `Cargo.toml`/`Cargo.lock`, then verify the signature with `cargo doc --open`, docs.rs for that exact version, or the compiler. When `cargo check` disagrees with your memory, the compiler is right.

## Commands

| Purpose | Command |
|---------|---------|
| Fast compile check | `cargo check --workspace --all-targets` |
| Format check / fix | `cargo +nightly fmt --check` / `cargo +nightly fmt` |
| Lint | `cargo clippy --all-targets --all-features --workspace -- -D warnings` |
| Tests | `cargo nextest run --workspace --all-features` (unit, binary, and `tests/` integration targets) |
| Doc tests | `cargo test --doc --workspace --all-features` |
| Doc gate | `RUSTFLAGS="-D warnings" RUSTDOCFLAGS="--deny rustdoc::broken_intra_doc_links" cargo doc --no-deps --workspace --all-features` |
| Dependency audit | `cargo deny check` (fallback: `cargo audit`) |
| Unused dependencies | `cargo machete` |
| Public API breakage | `cargo semver-checks` |
| Feature combinations | `cargo hack check --feature-powerset --no-dev-deps` |
| Macro expansion | `cargo expand module::path` |

**Quick check set** (while editing): `cargo clippy -p <crate> --all-targets --all-features -- -D warnings` (it compiles too, so no separate `cargo check`) and `cargo nextest run -p <crate> --all-features`, narrowed with `-E 'test(<name>)'` while one test is in focus. Add the crates that depend on a changed public API.

**Full check suite** (once, on the final code before handoff; must match CI): format check, lint, tests, doc tests, doc gate. When `.claude/rules/branching.md` or the CI workflow defines its own feature set or env vars, use those exactly.

## Documentation Conventions

- Every `pub` item gets a `///` doc comment that explains *what* and *why*.
- Non-trivial public APIs include an `# Examples` section with a runnable doctest.
- Module docs (`//!`) describe the module's responsibility and place in the architecture.
- Trait docs state the contract: what implementors guarantee, what callers may assume.
- Feature-gated items: `#[cfg_attr(docsrs, doc(cfg(feature = "...")))]`.

## Markers and Comment Syntax

- Line comments: `// TODO(#123): ...`, `// TODO(review): ...`, `// ASSUMPTION: ...`.
- `unsafe` blocks carry `// SAFETY: <invariant>` on the line above, enforced by `undocumented_unsafe_blocks` (see [Lint Policy](#lint-policy)).
- An `unwrap()`/`expect()` in library code that cannot panic carries `#[expect(clippy::unwrap_used, reason = "...")]` (or `expect_used`); see [Lint Policy](#lint-policy).

## Lint Policy

The lints, `clippy.toml`, and `.cargo/config.toml` baseline live in [init.md](init.md#lint-baseline). Coding rules that follow from it:

- **Markers are lints**: `undocumented_unsafe_blocks` enforces `// SAFETY:`; the `reason` of `#[expect(clippy::unwrap_used, reason = "...")]` is the "cannot panic" comment, and the compiler checks it. Reviews judge the reason's quality, not its presence.
- **Suppression**: `#[allow]` and `#![allow]` are forbidden in every position: item, module, crate root, and inside `cfg_attr`. A lint is suppressed only with `#[expect(lint, reason = "...")]` (or `#![expect(lint, reason = "...")]`), and `reason` is mandatory. Put it on the narrowest item that triggers the lint, and delete it when `unfulfilled_lint_expectations` reports that the lint no longer fires. An `#[allow]` you meet in code you change is converted, never copied.
- **What the lints catch**: `allow_attributes` flags outer `#[allow]` only; `allow_attributes_without_reason` flags `allow` and `expect` without `reason` in both forms. An inner `#![allow(lint, reason = "...")]` passes both, so it is found by search: `rg -n '#!?\[(cfg_attr\(.*, *)?allow\b' --type rust`.
- **`clippy.toml` lookup**: clippy uses the nearest `clippy.toml` with no inheritance. An entry in a crate-level file does not apply to sibling crates, and root settings do not reach a crate that has its own file.
- **API bans**: when a bug class is "called API X where Y was required" (wrong constructor, char vs byte index, path-based `std::fs`, blocking call in async), the first-choice structural fix is a `disallowed-methods` / `disallowed-types` entry in `clippy.toml` with `reason = "<why> (#issue); use <replacement>"`, plus the replacement API if it does not exist yet. On a `disallowed_methods` error, follow the reason; the only exception form is `#[expect(clippy::disallowed_methods, reason = "<why this call site differs>")]`.

## Language Server

Rust form of the language-server rule in `stack/SKILL.md`. `.rs` files go through `scripts/rust-lsp.sh`.

- **Server**: rust-analyzer of the project's toolchain. When `rust-toolchain.toml` pins a toolchain without the `rust-analyzer` component, the launcher falls back to the default toolchain's and says so on stderr.
- **Diagnostics**: the server checks with `cargo clippy` over all features, with build scripts and proc macros enabled, so clippy findings arrive together with compiler errors — for the host target only.
- **What to ask**: hover for the inferred type of a binding or closure, the resolved type behind a generic or an associated type, and the signature and docs of a dependency item at its locked version; go to definition into the registry source before relying on an API; find references before changing a signature, a trait method, or a `pub` item; go to implementation on a trait or trait method for its implementors.
- **Limits**: code generated by macros and code behind a `cfg` for another target or feature combination can be missing or stale; the first analysis of a large workspace takes minutes, and an answer given before it finishes is incomplete. The commands above stay the gate.

## Post-Quantum Cryptography

Rust forms of the post-quantum rule in `stack/SKILL.md`. Versions are those of December 2026; check the current ones before you rely on them.

- **TLS**: `rustls` >= 0.23.48 with the `aws-lc-rs` (default) or `rustls-graviola` provider. With `default-features = false`, enable `prefer-post-quantum` explicitly.
- **`ring`**: no post-quantum support. Never add it; replace existing use, transitive included. Crates that enable it by default: `quinn`/`quinn-proto` (use `rustls-aws-lc-rs`), `rcgen` (use `aws_lc_rs`), `ureq` before 3.6.0 (3.6.0 defaults to `aws-lc-rs`).
- **`reqwest`**: >= 0.13 with the `rustls` feature (its default TLS backend).
- **`openssl` / `native-tls`**: OpenSSL 3.5+ (`openssl-sys` >= 0.9.110). `native-tls` has no post-quantum support on macOS; do not use it there.
- **Primitives outside TLS**: `aws-lc-rs`, or the RustCrypto `ml-kem`, `ml-dsa`, and `slh-dsa` crates.

```bash
cargo tree -i ring --workspace --all-features --target all   # pass: "did not match any packages"
cargo tree --workspace --all-features --target all --prefix none -f "{p} {f}" | sort -u \
  | grep -E '^(rustls|openssl-sys|native-tls|reqwest|quinn|quinn-proto|ureq|rcgen) '   # versions and enabled features
```

In the second listing, a `rustls` line without `prefer-post-quantum` or with `ring`, `openssl-sys` below 0.9.110, and `native-tls` in a macOS build are gaps to investigate. A statically linked OpenSSL is checked in the binary: `strings <binary> | grep 'OpenSSL 3\.'`. The dependency gate is the `ring` ban in `deny.toml` ([security.md](security.md#post-quantum-cryptography)).

## Knowledge Skills

- `rust-modern-apis` — stable Rust APIs added in 1.89–1.101 with a trigger-pattern table. Loaded by the roles `stack/SKILL.md` lists (architect, developer, code-reviewer, arch-analyst); respect the MSRV when applying it.
