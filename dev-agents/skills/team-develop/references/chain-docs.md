# Workflow: Documentation

The `docs` chain of `team-develop`. The lead reads this file after Step 0 confirms the chain; step numbers refer to the team-develop `SKILL.md`.

`tech-writer → reviewer → commit`. No developer (tech-writer edits docs directly), no tester/security/perf — documentation does not affect runtime behavior. Applies to README, mdBook chapters, API doc comments (rustdoc, TSDoc), CHANGELOG narrative.

| Task | Owner | Description |
|---|---|---|
| write | writer | Write or edit documentation |
| review | reviewer | Verify accuracy against code, check links/examples build |
| fix-issues | writer | Conditional |
| re-review | reviewer | Conditional |
| commit | team-lead | Commit and PR |

```
TaskUpdate(taskId: "review",     addBlockedBy: ["write"])
TaskUpdate(taskId: "fix-issues", addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",  addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "commit",     addBlockedBy: ["re-review"])
```

Spawn order:

1. `Agent(subagent_type: "dev-agents:tech-writer", name: "writer", ...)` — write/edit docs. WAIT for handoff. The writer (not developer) handles fix-issues; reassign ownership in the fix-review cycle (Step 8) accordingly.
2. `Agent(subagent_type: "dev-agents:code-reviewer", name: "reviewer", ...)` — verify accuracy against current code, run the stack profile's doc gate (e.g. `cargo doc --no-deps` without broken intra-doc links and passing doc-tests for Rust, a TypeDoc/`tsc` build for TypeScript, the docs build or the type check plus doctests for Python, `go vet` plus the `Example` tests for Go, the Luau type check for Luau, `lake build --wfail` with `linter.missingDocs` for Lean). WAIT.
3. Fix-review cycle (Step 8) — but route fix messages to `writer` instead of `developer`.
4. Commit (Step 9), shutdown (Step 10).

If the change is API-doc-only and includes new runnable examples (Rust doctests, Python doctests, Go `Example` functions, Lean `#guard_msgs` checks), also spawn `Agent(testing-engineer)` between writer and reviewer to confirm they pass (`cargo test --doc`, `pytest --doctest-modules`, `go test -run '^Example' ./...`, `lake test`).
