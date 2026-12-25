# Workflow: Dependency Bump

The `dependency` chain of `team-develop`. The lead reads this file after Step 0 confirms the chain; step numbers refer to the team-develop `SKILL.md`.

`developer → (security, tester, impl-critic) → reviewer → commit`. Security audit is mandatory (new advisories can ship with bumps); full test suite must pass; critic validates any API-breakage adapter code.

| Task | Owner | Description |
|---|---|---|
| update | developer | Apply bump in the manifest (`Cargo.toml`, `package.json`, `pyproject.toml`, `go.mod`, `wally.toml`, `pesde.toml`, `*.rockspec`, `lakefile.toml`/`lakefile.lean`), regenerate the lockfile (`lake update <name>` rewrites `lake-manifest.json`), resolve compile and type errors |
| audit | security | Dependency audit from the stack profile (`cargo deny check` / `cargo audit`, `npm audit` / `pnpm audit`, `govulncheck ./...`, the manual review for ecosystems without an advisory database such as Luau and Lean): new advisories (RUSTSEC, GHSA, GO), yanked, retracted, or deprecated packages, and the post-quantum check from `toolchain.md` when the bump touches a cryptographic dependency |
| validate-tests | tester | Full workspace test suite, integration tests, and doctests pass on this code (check records); report gaps the bump exposes |
| validate-critique | impl-critic | **Adversarial critique of API-breakage adapters: incorrect migration, behavior drift, missed edge cases (MANDATORY)** |
| review | reviewer | Review diff of the manifest and lockfile, any API breakage adapters |
| fix-issues | developer | Conditional |
| re-review | reviewer | Conditional |
| commit | team-lead | Commit and PR |

```
TaskUpdate(taskId: "audit",             addBlockedBy: ["update"])
TaskUpdate(taskId: "validate-tests",    addBlockedBy: ["update"])
TaskUpdate(taskId: "validate-critique", addBlockedBy: ["update"])
TaskUpdate(taskId: "review",            addBlockedBy: ["audit", "validate-tests", "validate-critique"])
TaskUpdate(taskId: "fix-issues",        addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",         addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "commit",            addBlockedBy: ["re-review"])
```

Spawn order:

1. `Agent(developer, "Bump: {package@version, `cargo update`, or `npm update`}")` — WAIT.
2. Spawn `security-maintenance`, `testing-engineer`, and `critic` (name: "impl-critic", critique API-breakage adapters — report only) **in parallel** after developer. WAIT for all three handoffs.
3. `Agent(code-reviewer)` with all four handoffs as parents. WAIT.
4. Fix-review cycle if needed; commit; shutdown.

For major version bumps (semver-breaking): escalate to `refactoring` chain — API breakage usually needs architect-level decisions on adapter shape.
