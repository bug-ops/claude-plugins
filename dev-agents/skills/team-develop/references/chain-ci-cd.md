# Workflow: CI/CD

The `ci-cd` chain of `team-develop`. The lead reads this file after Step 0 confirms the chain; step numbers refer to the team-develop `SKILL.md`.

`cicd → reviewer → commit`. CI/CD engineer edits workflows/tooling directly. No developer — these changes don't touch source code.

| Task | Owner | Description |
|---|---|---|
| change | cicd | Edit workflows / configs |
| review | reviewer | Review YAML/config diff; verify on a test branch where possible |
| fix-issues | cicd | Conditional |
| re-review | reviewer | Conditional |
| commit | team-lead | Commit and PR |

```
TaskUpdate(taskId: "review",     addBlockedBy: ["change"])
TaskUpdate(taskId: "fix-issues", addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",  addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "commit",     addBlockedBy: ["re-review"])
```

Spawn order:

1. `Agent(subagent_type: "dev-agents:cicd-devops", name: "cicd", ...)` — apply changes. WAIT for handoff.
2. `Agent(code-reviewer)` with cicd handoff. Reviewer should validate YAML with `fy lint`. WAIT.
3. Fix-review cycle (route fix messages to `cicd`, not `developer`); commit; shutdown.

If the CI change also touches source code (e.g. adding a new lint that triggers code fixes), escalate to `refactoring` — `cicd` does not edit application sources.
