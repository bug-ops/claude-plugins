# Rust — Code Review Rules

## Checklist Additions

### Error Handling
- [ ] Every `Result` handled; none discarded with `let _ =` or `.ok()` without reason?
- [ ] Every library `unwrap()`/`expect()` carries `#[expect(clippy::unwrap_used|expect_used, reason = "...")]` with a reason that shows it cannot panic ([Lint Policy](toolchain.md#lint-policy))?
- [ ] Bug-fix PRs: could a `disallowed-methods` / `disallowed-types` entry in `clippy.toml` prevent this bug class?
- [ ] Library errors use `thiserror` with `#[source]` chains; application code adds `.context(...)`?

### Lint Suppression
- [ ] No `#[allow]` or `#![allow]` in the diff, in any position (item, module, crate root, `cfg_attr`)? Each one is 🟡 IMPORTANT; clippy does not catch the inner form with a `reason`, so search the diff ([Lint Policy](toolchain.md#lint-policy)).
- [ ] Every `#[expect]` has a `reason` that justifies this site, sits on the narrowest item, and is fulfilled (no `unfulfilled_lint_expectations`)?
- [ ] No lint level lowered in `[lints]` / `[workspace.lints]`, `clippy.toml`, or `RUSTFLAGS`?

### Safety
- [ ] Every `unsafe` block has a `// SAFETY:` comment stating the invariant (`undocumented_unsafe_blocks` checks presence; review checks the invariant)?
- [ ] SQL built with bound parameters (`sqlx::query!`, `bind`), never `format!`?
- [ ] Change touches TLS, key exchange, signatures, encryption, tokens, or a crate that provides them: no `ring` in the tree, `rustls` on a post-quantum provider with `prefer-post-quantum`, every remaining `PQC gap` reported ([toolchain.md](toolchain.md#post-quantum-cryptography))?

### Formatting
- 🔵 NITPICK formatting findings are fixed by running `cargo +nightly fmt`.

## Modern API Review (MANDATORY)

Using the `rust-modern-apis` trigger table, scan the code under review for trigger patterns. Flag an outdated pattern as 🟢 SUGGESTION with a before/after snippet only when the new API is clearly better (shorter, safer, or fixes a subtle bug) and the code is not test code; style-only rewrites and test-only hits are not findings. Respect the project's MSRV — only flag patterns replaceable within the declared `rust-version`.

## Rust-Specific Review Points

### Ownership & Borrowing

```rust
// 🟡 IMPORTANT: Unnecessary ownership transfer
// ❌ BAD
pub fn validate(user: User) -> bool {
    user.email.contains('@')
}

// ✅ GOOD
pub fn validate(user: &User) -> bool {
    user.email.contains('@')
}
```

### Async/Await

```rust
// 🔴 CRITICAL: Blocking in async
async fn bad() {
    std::thread::sleep(Duration::from_secs(1));  // BAD!
}

// ✅ GOOD
async fn good() {
    tokio::time::sleep(Duration::from_secs(1)).await;
}
```

### Comment Hygiene

```rust
// 🟢 SUGGESTION: Redundant comment, no complexity to justify it
// ❌ BAD
// Increment the retry counter by one.
retry_count += 1;

/// Adds two numbers together.
pub fn add(a: i32, b: i32) -> i32 {
    a + b
}

// ✅ GOOD
retry_count += 1;

/// Adds two numbers, saturating instead of overflowing at the integer bounds.
pub fn add(a: i32, b: i32) -> i32 {
    a.saturating_add(b)
}

// ✅ GOOD — warranted: non-obvious invariant, kept to one line
// SAFETY: buf is pre-validated as UTF-8 by the caller above.
let s = unsafe { std::str::from_utf8_unchecked(buf) };
```

## Tools

```bash
cargo expand module::path      # Macro expansion
cargo semver-checks            # API compatibility
cargo clippy --all-targets --all-features --workspace -- -D warnings    # Linting
git diff <base>...HEAD -U0 -- '*.rs' | rg '^\+.*#!?\[(cfg_attr\(.*, *)?allow\b'   # forbidden suppressions added on the branch
```
