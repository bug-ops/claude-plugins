# Workflow: Bug Fix

The `bug-fix` chain of `team-develop`. The lead reads this file after Step 0 confirms the chain; step numbers refer to the team-develop `SKILL.md`.

`debugger → developer → (tester, impl-critic) → reviewer → commit`. No architect, no perf/security validators.

| Task | Owner | Description |
|---|---|---|
| diagnose | debugger | Root cause, repro steps, fix sketch |
| verify-contract | live-tester | Conditional: verification contract for the bug scenario (Step 4.6 form; only with a runnable surface) |
| implement | developer | Apply the fix |
| validate-tests | tester | Verify the regression test fails without the fix and passes with it; report coverage gaps |
| validate-critique | impl-critic | **Adversarial critique of the fix: missed edge cases, incomplete root-cause coverage (MANDATORY)** |
| validate-live | live-tester | Conditional: run the contract against the built artifact; a failed criterion blocks review |
| review | reviewer | Code review |
| fix-issues | developer | Conditional (changes_requested) |
| re-review | reviewer | Conditional |
| commit | team-lead | Commit and PR |

```
TaskUpdate(taskId: "implement",         addBlockedBy: ["diagnose"])
TaskUpdate(taskId: "verify-contract",   addBlockedBy: ["diagnose"])
TaskUpdate(taskId: "validate-tests",    addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-critique", addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-live",     addBlockedBy: ["implement", "verify-contract"])
TaskUpdate(taskId: "review",            addBlockedBy: ["validate-tests", "validate-critique", "validate-live"])
TaskUpdate(taskId: "fix-issues",        addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",         addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "commit",            addBlockedBy: ["re-review"])
```

Spawn order:

1. `Agent(subagent_type: "dev-agents:debugger", name: "debugger", ...)` — diagnose. WAIT for handoff; `no_change_needed` ends the chain (No-Change Outcome).
2. When the project has a runnable surface (CLI, server, web app, Roblox through Open Cloud probes), spawn `live-tester` (`name: "live-tester"`) to write the verification contract for the bug scenario, as in Step 4.6; skip it for libraries. Then `Agent(subagent_type: "dev-agents:developer", name: "developer", ...)` — pass debugger handoff. WAIT for both.
3. Spawn **in parallel** after developer, all report-only (do NOT edit source):
   - `Agent(subagent_type: "dev-agents:testing-engineer", name: "tester", ...)` — verify the developer's regression test and report coverage gaps.
   - `Agent(subagent_type: "dev-agents:critic", name: "impl-critic", ...)` — critique the fix: missed edge cases, incomplete root-cause coverage.
   - `SendMessage(to: "live-tester", ...)` — run the contract against the built artifact when step 2 spawned it.
   WAIT for ALL handoffs. A failed contract criterion blocks review.
4. `Agent(subagent_type: "dev-agents:code-reviewer", name: "reviewer", ...)` — review, with the tester and impl-critic handoffs as parents. WAIT.
5. Fix-review cycle (Step 8) if needed.
6. Commit (Step 9), shutdown (Step 10).

Skip `diagnose` (start at developer) if the task already names the root cause and proposed fix.
