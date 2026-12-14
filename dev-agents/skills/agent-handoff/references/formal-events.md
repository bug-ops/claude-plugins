# Formal Events

Events of the `lean-verify` workflow, used only in repositories with `formal/trace.yaml`. Unlike a handoff, an event is a standalone YAML file that never changes after it is written: a newer event supersedes an older one. Every event names the statements digest it refers to, so an approval or a gate result is always bound to one exact version of the model and statements.

Agent events and human decisions are committed under `formal/events/`. Gate events bind to a commit and the inputs digest, so they are never committed: CI uploads them as an artifact, local runs write them to `.local/formal/events/`. `trace-check.py` writes every event (agents through `event`, the lead through `approve` after the user's answer, the gate through `audit`) and validates the committed ones; agents never write an event file by hand. A handoff names the events its agent recorded in its Output.

## Common Fields

```yaml
event: proof_checked            # one of the nine types below
id: evt-2026-12-14T10-22-31Z-proof_checked   # also the file name, without .yaml
created: "2026-12-14T10:22:31Z" # UTC
package: Pjs                    # the Lean package in formal/
requirements: [FR-012, FR-013]  # spec requirement ids
statements_sha256: "9f2c…e1"    # digest of formal/<Pkg>/Model*.lean and Spec/
commit: 4b1d9a7…                # HEAD when the event was written
dirty: false                    # tracked changes on top of commit
produced_by: sdd-orchestrator   # agent name, the human's name, check-gate.sh, or ci/<workflow>/<job>
```

## Types

| Event | Written by | When | Extra fields | Next |
|---|---|---|---|---|
| `formal_candidates_marked` | sdd-orchestrator | the spec tags requirements `Formal` | `spec` (path) | formalize |
| `formal_model_drafted` | sdd-orchestrator | the model builds and the oracle answers | `oracle_ops` | testing-engineer builds the harness |
| `formal_statements_proposed` | sdd-orchestrator | statements and witnesses build, stubs hold `sorry` | `statement_files` | critic, dimension `spec_strength` |
| `statements_approved` | the user, recorded by the lead | the user approved with the statement-review checklist | `approved_by`, `method` (`ask-user-question` or `cli`), `previous_approval` | spec review, implementation |
| `statements_rejected` | the user, recorded by the lead | the user rejected | `approved_by`, `method`, `reason` | back to formalize |
| `oracle_divergence_found` | testing-engineer, developer | code and model disagree | `op`, `input`, `code_output`, `model_output`, `verdict` (`code`, `model`, `undecided`) | bug fix: code or model |
| `proof_checked` | gate script | `check-gate.sh` passed | see below | code review |
| `proof_failed` | gate script | `check-gate.sh` failed | as `proof_checked`, plus `failures` | back to the author of the failing part |
| `formal_drift_detected` | gate script | L3 only: extracted code diverged from the model | reserved; not produced before L3 | merge blocked, bug fix |

## Gate Event

```yaml
event: proof_checked
id: evt-2026-12-14T10-22-31Z-proof_checked
created: "2026-12-14T10:22:31Z"
package: Pjs
commit: 4b1d9a7…
dirty: false
produced_by: ci/formal/formal-build
level: L2
requirements: [FR-012, FR-013]
statements_sha256: "9f2c…e1"
approved_by_event: evt-2026-12-10T09-03-11Z-statements_approved
inputs_sha256: "77ab…05"        # trace-check.py fingerprint: formal/ sources, trace, events, traced modules
lean_toolchain: "leanprover/lean4:v4.36.0"
theorems:
  - name: Pjs.Proofs.reconstructComplete
    requirement: FR-012
    role: theorem               # or witness
    level: L2
    status: proved              # proved | stated (sorry, L1 only) | failed | unchecked
axioms: [propext, Classical.choice, Quot.sound]
sorry_count: 0
```

A gate event is current when its `inputs_sha256` equals `trace-check.py fingerprint` on the working tree being reviewed (or its `commit` is the PR head in CI) and its `approved_by_event` approves its `statements_sha256`.
