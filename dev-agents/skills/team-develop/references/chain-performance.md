# Workflow: Performance

The `performance` chain of `team-develop`. The lead reads this file after Step 0 confirms the chain; step numbers refer to the team-develop `SKILL.md`.

`perf → developer → (perf verify, tester, impl-critic) → reviewer → commit`. Performance engineer leads (profiles, identifies hot paths, proposes plan) AND verifies the result (re-profiles after the fix).

| Task | Owner | Description |
|---|---|---|
| profile | perf | Baseline measurements, flamegraph/criterion, identify hot path, propose plan |
| implement | developer | Apply optimization per perf handoff |
| verify | perf | Re-measure; confirm improvement and no regression elsewhere |
| validate-tests | tester | Full suite passes on this code (check records); look for changed semantics the tests miss |
| validate-critique | impl-critic | **Adversarial critique: logical gaps and edge cases introduced by the optimization, correctness vs. readability trade-offs (MANDATORY)** |
| review | reviewer | Review for correctness and clarity (perf code often trades readability) |
| fix-issues | developer | Conditional |
| re-review | reviewer | Conditional |
| commit | team-lead | Commit and PR with before/after numbers |

```
TaskUpdate(taskId: "implement",         addBlockedBy: ["profile"])
TaskUpdate(taskId: "verify",            addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-tests",    addBlockedBy: ["implement"])
TaskUpdate(taskId: "validate-critique", addBlockedBy: ["implement"])
TaskUpdate(taskId: "review",            addBlockedBy: ["verify", "validate-tests", "validate-critique"])
TaskUpdate(taskId: "fix-issues",        addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",         addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "commit",            addBlockedBy: ["re-review"])
```

Spawn order:

1. `Agent(performance-engineer, name: "perf", "Profile and propose plan for: {target}")` — WAIT for baseline + plan in handoff.
2. `Agent(developer)` — apply per perf handoff. WAIT. With N > 1, run [Best-of-N](#best-of-n-opt-in) instead of this step and step 3's `verify`.
3. Resume `perf` with `SendMessage` (new task `verify`; never spawn a second `perf`), and spawn `testing-engineer`, and `critic` (name: "impl-critic", critique optimization for logical gaps and edge cases — report only) **in parallel** after developer. WAIT for all three. Keep `perf` alive until Step 10 for this reason.
4. `Agent(code-reviewer)` with all handoffs. WAIT.
5. Fix-review cycle; commit; shutdown.

Commit body must include the measured before/after numbers from perf's verify handoff. If `verify` shows no improvement or regression, do NOT proceed to review — message developer to retry or escalate to `refactoring` (structural change needed).

## Best-of-N (opt-in)

Default N: 1

N candidates implement competing optimizations, and the measurement picks one; the selector is the `verify` numbers, never more review, so validators and reviewer see only the winner. N > 1 only when the task asks for it (`best of 2`, `--best-of 3`; at most 3) or the default above says so, and only in this chain. Each extra candidate costs about one more developer run plus one more measurement.

1. **Plan.** Spawn `perf` with: "... Propose {N} distinct approaches under a Candidates heading in the handoff (C1..CN: the change, the expected gain, the risk), and the measurement command that will rank them." Fewer distinct approaches than N: take what perf lists; one: run the normal chain.
2. **Implement.** Spawn one developer per candidate as a plain subagent in its own worktree, all in one message so they run in parallel: `Agent(subagent_type: "dev-agents:developer", isolation: "worktree", description: "candidate C{k}", prompt: "{template}\n\nYou run as a plain subagent in a worktree, not as a teammate: return the Handoff block as your final message instead of messaging the lead. Implement candidate C{k} from the perf handoff, nothing else. When done, run git add -A -N and git diff --binary HEAD --output={root}/.local/handoff/{run-id}/c{k}.patch, and write your handoff to {root}/.local/handoff/{run-id}/developer-c{k}.md.\nParents:\n{perf handoff}")`, where `{root}` is the absolute path of the main tree. No `name`: a named call joins the team, and teammates cannot use worktrees (`team-lead` protocol, Naming and Isolation). The `{template}` keeps its relative `Handoff dir:` line, which the usage hook resolves to the main tree. WAIT for all; each result names its worktree path and branch.
3. **Measure.** Resume `perf` with `SendMessage` (task `verify`): "Measure each candidate in its worktree ({paths}) and the base with the same command, run the full test suite in each through the check records, and report one table: candidate, tests pass, metric, change vs base, patch size in lines." WAIT.
4. **Select.** Drop candidates with a failing test or a regression elsewhere. Pick the best metric; when the top two are within the noise perf reports (no noise figure: within 5%), pick the smaller patch. No candidate improves on the base: stop as the chain does when `verify` shows no improvement.
5. **Apply.** In the main tree run `git apply .local/handoff/{run-id}/c{k}.patch` for the winner: a mechanical copy of the developer's change, not lead implementation. Then `git worktree remove --force {path}` and `git branch -D {branch}` for every candidate.
6. **Continue** with step 3's `testing-engineer` and `impl-critic` on the applied change (perf's selection table is the verify handoff), then review. The developer for any fix-issues round is a fresh teammate `developer` with the winner's handoff as a parent.

The commit body adds the selection table, so the losing approaches and their numbers stay on record.
