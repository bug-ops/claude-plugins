# Formal Verification Steps

Conditional steps for repositories that use `lean-verify`. Step 0 keeps its nine chains; these steps slot into them. Without a trigger, none of this applies and the chains run unchanged.

Load the knowledge first: `Skill(skill: "dev-agents:lean-verify")` (without the `Skill` tool, Read `${CLAUDE_PLUGIN_ROOT}/skills/lean-verify/SKILL.md`). Scripts below are the project's vendored copies under `formal/scripts/`.

## Triggers

- **Formal spec**: `{spec}` (or the spec-driven `specify` output) has a requirement with a `**Formal**:` line. Adds the formalize steps.
- **Formal code**: the change touches a traced module. Pipe the plan's or diagnosis's file list, and later `git diff --name-only {base}...HEAD` plus uncommitted paths, into `python3 formal/scripts/trace-check.py touched`; any output line is a hit. Adds the proof gate. Check after the plan (or diagnosis) and again before Step 7.

When a formal spec appears and `formal/` does not exist, ask the user with `AskUserQuestion` whether to create it (`bash "${CLAUDE_PLUGIN_ROOT}/skills/init-project/scripts/scaffold-formal.sh"`: the Lean package, the vendored gate, and `.github/workflows/formal.yml`). On no, tell `sdd-orchestrator` to drop the `Formal` lines and run the chain without these steps.

## Tasks

| Task | Owner | Description |
|---|---|---|
| formalize | sdd-orchestrator | Model, oracle ops, statements, witnesses, proof stubs, `trace.yaml`; events `formal_candidates_marked`, `formal_model_drafted`, `formal_statements_proposed` |
| critique-formal | critic | Dimension `spec_strength` on the proposed statements (MANDATORY after formalize) |
| approve-statements | team-lead | The user reviews the statements; the lead records the answer |
| proof-gate | team-lead | `check-gate.sh` on the final tree, before review and after every fix round |

```
TaskUpdate(taskId: "critique-formal",    addBlockedBy: ["formalize"])
TaskUpdate(taskId: "approve-statements", addBlockedBy: ["critique-formal"])
TaskUpdate(taskId: "proof-gate",         addBlockedBy: [every validate-* task])
TaskUpdate(taskId: "review",             addBlockedBy: ["proof-gate"])
TaskUpdate(taskId: "commit",             addBlockedBy: ["approve-statements"])
```

The approval blocks only the commit, not the implementation: in `new-feature`, Steps 4.6–6 may run while the user reviews.

**Code ownership** additions: `sdd-orchestrator edits only formal/ (never formal/scripts/ or formal/events/ by hand) and the spec package; no other agent edits formal/<Pkg>/Model.lean or formal/<Pkg>/Spec/; the tester owns the oracle harness. Only team-lead commits and records approvals.`

## Steps

**formalize.** Resume `sdd-orchestrator` (spec-driven) or spawn it (other chains):

```
Agent(subagent_type: "dev-agents:sdd-orchestrator", name: "sdd-orchestrator",
  prompt: "{template}\n\nFormalize the requirements tagged Formal in {spec} with the lean-verify skill, up to each requirement's Formal target (L0 model and oracle ops, L1 statements, witnesses, proof stubs, trace.yaml). Record formal_candidates_marked, formal_model_drafted, and formal_statements_proposed with trace-check.py event. Finish with `check-gate.sh --allow-unapproved --level L1` green. You run non-interactively.\n\nParents:\n{parents}")
```

**critique-formal.** Resume `critic` (or spawn it):

```
Agent(subagent_type: "dev-agents:critic", name: "critic",
  prompt: "{template}\n\nCritique the proposed formal statements: dimension spec_strength (lean-verify statement-review.md), each statement against its requirement text and the previous approved version. Report only — do NOT edit formal/.\n\nRequirement source: {spec}\n\nParents:\n{formalize handoff}")
```

Verdict gate as in Step 4: `critical` or `significant` → back to `sdd-orchestrator` with the critic handoff, then the critic again, at most 3 rounds.

**approve-statements.** Follow `lean-verify` §7: show the user, per requirement, the spec text, the `Prop`, the witness, the critic's `spec_strength` findings, and the diff against the previous approval. Then one `AskUserQuestion` with the statement-review checklist in the question text: `approve`, `reject` (the user's reason goes into the event), `adjust` (the answer goes to `sdd-orchestrator`, then critique-formal again). Record the answer at once:

```bash
python3 formal/scripts/trace-check.py approve --decision approved --method ask-user-question --requirements FR-001,FR-002
python3 formal/scripts/trace-check.py approve --decision rejected --method ask-user-question --requirements FR-001 --reason "<the user's words>"
```

Record only what the user answered; never approve on an agent's verdict. Note the review time for the run summary.

**proof-gate.** After the validators and Step 6.5, before Step 7, and again after every fix round that changes code or `formal/`:

```bash
bash formal/scripts/check-gate.sh --emit-dir .local/formal/events
```

On `proof_failed`, route each failure like a review finding: model, statement, trace, or missing-witness failures to `sdd-orchestrator`; a missing approval to approve-statements; a requirement at `target: L2` still holding `sorry` to the user (assign the proofs to the developer explicitly, an experimental role until the pilot, or lower the target with the user's consent). Pass the `proof_checked` path to the reviewer in a `Formal gate:` line of its prompt.

## Per Chain

- **spec-driven**: after `specify`, when the spec has `Formal` lines: formalize → critique-formal → approve-statements, then the reviewer reviews the spec and `formal/` together (its prompt adds: "and formal/: run `trace-check.py check`; the statements must match the spec text"). `commit-spec` stages `formal/` with the spec, `formal/events/` included.
- **new-feature**: when `{spec}` has formal requirements without a trace entry or without a current approval, run formalize → critique-formal → approve-statements after Step 4.5. In Step 4.6 the tester also writes the differential harness ([differential-testing](../../lean-verify/references/differential-testing.md)) as protected acceptance tests. Developer prompts add: "Do not edit formal/." Proof-gate before Step 7.
- **bug-fix**: when the bug's files are traced, after `diagnose` the tester first adds the counterexample to the harness's `REGRESSIONS` and confirms it fails for the diagnosed reason, and records `oracle_divergence_found`. Verdict `code` → the developer fixes the code; `model` → formalize (model fix), critique-formal, and approve-statements before the developer; `undecided` → the user. Proof-gate before review.
- **refactoring**: when the refactored files are traced, run proof-gate (and the harness, when it exists) before the developer starts: a red baseline stops the chain and goes to the user, because behaviour preservation cannot be shown against it. Run both again before review.
- **Other chains**: on a formal-code hit, proof-gate before review; nothing else changes.

The tester runs the harness in its validation whenever it exists (`lake build` in `formal/`, then the harness command from differential-testing). The commit (Step 9) stages `formal/` changes and new files under `formal/events/`; never `.local/formal/events/`.

## Handoff Parents

```
formalize:        architect, critic (new-feature); the specify handoff (spec-driven); debugger (bug-fix, verdict model)
critique-formal:  formalize
formalize (redo): critique-formal, or the user's adjust answer
reviewer:         as in its chain; the proof_checked event goes in its `Formal gate:` line, not in Parents
```

`sdd-orchestrator` and the plan `critic` stay alive until approve-statements is settled.
