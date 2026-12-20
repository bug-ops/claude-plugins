# Workflow: Spec-Driven

The `spec-driven` chain of `team-develop`. The lead reads this file after Step 0 confirms the chain; step numbers refer to the team-develop `SKILL.md`.

`architect → critic → sdd-orchestrator → reviewer → commit-spec → follow-up issue`. Design-only mode: no implementation code is written. The chain produces a versioned specification under `specs/{feature-slug}/` and a GitHub issue that hands the spec off to a future implementation pass (usually a `new-feature` team-develop run that picks up the spec from `specs/`).

| Task | Owner | Description |
|---|---|---|
| plan | architect | Architecture plan — design only, no code. State assumptions, alternatives, trade-offs |
| critique | critic | **Adversarial critique of the plan (MANDATORY)** |
| specify | sdd-orchestrator | Convert plan + critic findings into a spec package under `specs/{feature-slug}/`: spec, plan (with Contracts), and tasks by default; BRD / SRS / NFR only when the task asks for them or the work is a new system |
| review | reviewer | Final spec review: completeness, traceability (BRD→SRS→spec→tasks), consistency, acceptance criteria coverage, no implicit assumptions |
| fix-issues | sdd-orchestrator | Conditional — refine spec per reviewer findings |
| re-review | reviewer | Conditional |
| commit-spec | team-lead | Commit `specs/{feature-slug}/`, push the branch, open the spec PR |
| create-issue | team-lead | Open follow-up implementation issue with spec link, spec PR, and recommended chain |

```
TaskUpdate(taskId: "critique",     addBlockedBy: ["plan"])
TaskUpdate(taskId: "specify",      addBlockedBy: ["critique"])
TaskUpdate(taskId: "review",       addBlockedBy: ["specify"])
TaskUpdate(taskId: "fix-issues",   addBlockedBy: ["review"])
TaskUpdate(taskId: "re-review",    addBlockedBy: ["fix-issues"])
TaskUpdate(taskId: "commit-spec",  addBlockedBy: ["re-review"])
TaskUpdate(taskId: "create-issue", addBlockedBy: ["commit-spec"])
```

**Code ownership for this chain** (the `Code ownership:` line of the spawn template):

```
Code ownership: no source files are edited in this chain; only sdd-orchestrator writes, and only spec artifacts under specs/{feature-slug}/. Only team-lead commits and opens issues.
```

Spawn order:

0. Run Step 2.5 (Clarify) and pass the answers to `architect` and `sdd-orchestrator` in a `Clarifications:` line.
1. `Agent(subagent_type: "dev-agents:architect", name: "architect", ..., "Design plan only — NO implementation code, NO edits to source files. Produce a written plan covering: scope, assumptions, alternatives considered, trade-offs, open questions. Target: {desc}")` — WAIT for handoff.
2. `Agent(subagent_type: "dev-agents:critic", name: "critic", ..., "Critique the plan. Report findings — do NOT write code.\nParents:\n{architect}")` — WAIT. Apply the same verdict gate as Step 4 of the full pipeline: `critical` or `significant` → pass critic handoff back to architect, re-run critic; `approved` or `minor` → proceed to sdd-orchestrator.
3. `Agent(subagent_type: "dev-agents:sdd-orchestrator", name: "sdd-orchestrator", ..., "Convert the approved plan and critic findings into a complete spec package under specs/{feature-slug}/. Produce spec → plan (with Contracts) → tasks; run BRD → SRS → NFR first only when {the task text asks for them, or the work is a new system — otherwise omit this clause}. When a capability spec already exists under specs/, write a delta file per the sdd skill's Delta Model instead of rewriting it. Cite the architect plan and critic concerns as inputs in the spec body. You run non-interactively: follow your Non-Interactive Mode. Spec root: specs/{feature-slug}/ (no NNN prefix, no MOC or constitution links). Do NOT write or edit any source files outside specs/{feature-slug}/.\nParents:\n{architect, critic}")` — WAIT.
4. `Agent(subagent_type: "dev-agents:code-reviewer", name: "reviewer", ..., "Final review of the spec at specs/{feature-slug}/. Check: completeness (every spec requirement traced to the plan and to tasks; BRD and SRS links only when those documents exist), internal consistency, acceptance criteria are testable, NFRs are measurable, open questions are explicit, no implicit assumptions. Verify spec files are well-formed (fy lint on any YAML, links resolve). Do NOT review for code quality — there is no code yet.\nParents:\n{sdd-orchestrator}")` — WAIT.
5. **Fix-review cycle** (Step 8) — but route fix messages to `sdd-orchestrator` instead of `developer`. Reassign `fix-issues.owner` to `sdd-orchestrator` in TaskUpdate. Repeat until the reviewer returns `verdict: approved`, within the Step 8 round limit.
6. **Commit spec** — team-lead stages and commits `specs/{feature-slug}/` only:

   ```bash
   git add specs/{feature-slug}/
   git commit -m "$(cat <<'EOF'
   spec({feature-slug}): add specification

   Spec package produced by team-develop spec-driven chain.
   Follow-up implementation tracked in the linked issue.
   EOF
   )"
   git push -u origin {branch}
   gh pr create --title "spec({feature-slug}): add specification" --body "..."
   ```

   The spec reaches the default branch only through this PR; an implementation run started from the default branch sees `specs/{feature-slug}/` only after it merges.

7. **Create follow-up issue** — `gh issue create` with body that links the spec, summarizes scope, and recommends the next chain:

   ```bash
   gh issue create --title "Implement: {feature title}" --body "$(cat <<'EOF'
   ## Spec
   See `specs/{feature-slug}/`, added by spec PR #{spec-pr}.

   ## Summary
   {one-paragraph scope from the spec}

   ## Acceptance criteria
   {bulleted list lifted from spec — testable items only}

   ## Suggested next step
   After spec PR #{spec-pr} merges, run `/dev-agents:solve-issue` on this issue (new-feature chain); its Step 3 passes `specs/{feature-slug}/` to the architect and developer.
   EOF
   )" --type Feature --label spec-driven --label implementation
   ```

   If the repository does not have the `spec-driven` or `implementation` labels, drop the `--label` flags (do not auto-create labels). Keep `--type Feature` only when the repository has issue types and `gh` supports the flag (`Skill(skill: "dev-agents:github-issues")`, Capabilities).

8. Shutdown (Step 10) — teammates exit gracefully; team directories are cleaned up automatically at session end.

**Escalation from spec-driven**:

- If sdd-orchestrator reports during `specify` that the architect's plan is small enough to implement directly (a few files, no open questions, no architectural choices left) — pause the chain and propose downgrading to `new-feature` per the Escalation Rule. Do not silently produce a spec for a one-day task.
- If the reviewer reports during `review` that the spec is fundamentally incomplete and the architect needs to revisit scope (not just the sdd-orchestrator refining wording) — loop back to architect, not to sdd-orchestrator. Re-run critic and sdd-orchestrator afterward.

Skip the `architect → critic` lead-in (start at sdd-orchestrator) only if the user has already produced an approved plan or RFC and explicitly says "just turn this into a spec". Otherwise the architect+critic gate is mandatory — sdd-orchestrator needs an adversarially-vetted plan as input, not raw user notes.
