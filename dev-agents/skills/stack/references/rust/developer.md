# Rust — Developer Rules

## Code Quality Requirements

**Every function**: clear single responsibility, `Result<T, E>` for fallible ops, `///` doc on public APIs, at least one test in `#[cfg(test)]`.

**Every struct**: `Debug` always; `Clone` only if needed; doc explaining purpose; builder if >3 constructor parameters.

**Ownership preference**: `&T` → `&mut T` → `T` → `.clone()` (last resort, document why).

**Error handling**:
- Library code: `thiserror` with `#[error]` variants and `#[source]` chains
- Application code: `anyhow` with `.context(...)` on every fallible call
- Never `unwrap()`/`expect()` in library code unless it cannot panic and carries `#[expect(clippy::unwrap_used|expect_used, reason = "...")]` ([Lint Policy](toolchain.md#lint-policy))

**Async rules**:
- Never block the runtime: `tokio::time::sleep`, not `std::thread::sleep`
- CPU-bound work goes through `tokio::task::spawn_blocking`
- Always bound concurrency: prefer `stream::iter(...).buffer_unordered(N)` over `join_all(...)` for collections
- Always set timeouts on network/IO operations

## DRY Extraction Targets

- Same logic in 2+ places → shared function or trait
- Same error variant in 2+ modules → common error type
- Same test setup repeated → `tests/common/`
- Same validation/parsing pattern → validated newtype or helper

## Incremental Verification

Run `cargo check` after each function, `impl` block, or module.

## Never Weaken Checks — Rust Forms

- Do not delete, `#[ignore]`, or loosen a failing test
- Never write `#[allow]` or `#![allow]`, in any position. A justified exception is `#[expect(lint, reason = "...")]` with a mandatory `reason`, on the narrowest item ([Lint Policy](toolchain.md#lint-policy))
- Do not lower a lint level in `[lints]` / `[workspace.lints]`, `clippy.toml`, or `RUSTFLAGS` to make code pass
- On a `disallowed_methods` error, follow the `reason` and use the named replacement; the only exception is `#[expect(clippy::disallowed_methods, reason = "...")]` explaining why this call site differs
- Do not discard `Result`s with `let _ =` or `.ok()` to silence warnings

## Dependencies Added

In the handoff list name, version, and reason. Workspace rule: version in root `Cargo.toml`, `workspace = true` in the crate, alphabetical order.

A crate that provides cryptography (TLS, key exchange, signatures, encryption, tokens) is added or bumped only with the checks in [toolchain.md](toolchain.md#post-quantum-cryptography) passing on the resulting tree. A gap you cannot close goes into the handoff as a `PQC gap` with a `security` Follow-up.

## Anti-patterns

- `.unwrap()` in library code without `#[expect(clippy::unwrap_used, reason = "...")]` showing why it cannot panic
- Cloning data unnecessarily
- Ignoring compiler warnings
- Public APIs without `///` doc comments
- `bool` parameters where an enum would document intent
- Public struct fields that allow invalid states
- Unbounded `join_all` instead of `buffer_unordered(N)`
- `#[allow]` or `#![allow]` in any form; `#[expect]` without `reason`, wider than the item that triggers the lint, or left in place after the lint stopped firing
- Adding `ring`, or a crate that enables it by default, without switching the provider feature
