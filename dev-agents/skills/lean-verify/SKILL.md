---
name: lean-verify
description: "Opt-in formal verification of spec requirements in Lean 4 for dev-agents (experimental): an executable Lean model used as a differential-testing oracle (L0), theorem statements traced to requirement ids and approved by a human (L1), proofs (L2), and a mechanical gate script that alone decides what is stated and proved. Agents load it only when the repository has formal/trace.yaml or the spec tags a requirement formal; it is not meant to be invoked by users."
user-invocable: false
---

# Lean Verify

Formal verification on top of SDD, for the few requirements where a bug is expensive and the property is crisp. A Lean model of the behaviour runs as an oracle against the real code, and Lean statements of the requirements, read and approved by a human, are checked by the Lean kernel. Nothing here applies to a repository without `formal/trace.yaml` or a spec without `Formal` tags: stop reading and carry on without it.

Paths below: `${CLAUDE_SKILL_DIR}` is this skill's directory. The project's vendored copies of the scripts (`formal/scripts/`) win over the plugin's when both exist, so local runs match CI.

## 1. Principles

- **The kernel and the gate script decide.** "Stated" and "proved" come from `check-gate.sh` and the Lean kernel, never from an agent. You never write `proof_checked` or `proof_failed`, and you never claim a theorem is proved because it "looks done".
- **Humans approve statements, not proofs.** A statement that says the wrong thing is the real risk; a proof the kernel accepts needs no review. Changing an approved statement or the model voids the approval mechanically.
- **Levels stop anywhere.** Each level pays off alone; most requirements stay at L0 or L1.
- **No Lean in the code build.** `cargo build` (or the stack's build) never needs Lean; the oracle tests are opt-in and run in their own CI job.

## 2. Levels

| Level | Work | Artifact | Gate |
|---|---|---|---|
| L0 oracle | Executable Lean model; the code is compared with it on random inputs | `formal/<Pkg>/Model.lean`, `formal/Oracle.lean` (JSON Lines), differential harness | `lake build`, 0 divergences on N cases in CI |
| L1 statements | One `Prop` per requirement clause in `Spec/`, witnesses, proof stubs with `sorry` in `Proofs/` | `formal/<Pkg>/Spec/*.lean`, `Proofs/*.lean`, `trace.yaml` | gate green at L1 plus a `statements_approved` event for the current statements digest |
| L2 proofs | Every `sorry` in `Proofs/` replaced | same files | gate at L2: no `sorry`, only whitelisted axioms |
| L3 code link | Charon/Aeneas extraction and refinement proofs | — | not supported yet: planned after the pilot |

Entry and exit criteria per level, with a worked example: [references/levels.md](references/levels.md).

## 3. Layout

```
formal/
├── lean-toolchain          pinned Lean release (no Mathlib unless a requirement needs it)
├── lakefile.toml           lean_lib <Pkg>, lean_exe oracle, autoImplicit off
├── lake-manifest.json      written by the first `lake build`: commit it
├── trace.yaml              requirement id → statements, witnesses, code modules, oracle ops
├── <Pkg>.lean              library root: imports every module below
├── <Pkg>/Model.lean        the model (hashed: part of what a human approves)
├── <Pkg>/Spec/<Area>.lean  statements as `def … : Prop` and witnesses (hashed)
├── <Pkg>/Proofs/<Area>.lean  `theorem t : <Pkg>.Spec.t` (not hashed: proofs never void approval)
├── Oracle.lean             JSON Lines server over the model
├── events/                 committed events: agent events and human decisions
└── scripts/                vendored check-gate.sh and trace-check.py
```

`init-project --formal` creates it from [templates/](templates/); for a per-area file copy `templates/Spec.lean.tmpl` and `templates/Proofs.lean.tmpl` and fill every `{{…}}`.

`trace.yaml` (schema enforced by `trace-check.py check`):

```yaml
version: 1
package: Stack
requirements:
  FR-002:                         # the spec's requirement id, unchanged
    source: specs/stack/spec.md   # file with a `### FR-002` heading
    kind: invariant               # invariant | policy | algorithm
    target: L1                    # the spec's Formal target: L0 | L1 | L2
    modules: [src/stack.rs]       # code that implements it: triggers the formal steps
    oracle_ops: [pop]             # Oracle.lean cases the harness calls
    statements:
      - prop: Stack.Spec.popNonEmpty      # def in Spec/
        theorem: Stack.Proofs.popNonEmpty # theorem in Proofs/ whose type is exactly the prop
    witnesses: [Stack.Spec.popNonEmpty_witness]  # or `unconditional: true` when there is no premise
exceptions:
  native_decide: []               # traced theorems allowed to depend on native_decide
  implemented_by: []              # declarations allowed implemented_by / extern
```

## 4. Who Does What

| Role | Duty | When |
|---|---|---|
| sdd-orchestrator | Tags requirements (`Formal`, `Formal target`), writes the model, oracle ops, statements, witnesses, proof stubs, and `trace.yaml`; records `formal_candidates_marked`, `formal_model_drafted`, `formal_statements_proposed` | the spec has `Formal` tags |
| architect | Separates a pure core with no I/O, proposes candidates against [when-to-formalize](references/when-to-formalize.md), justifies going over the limit | new feature, or an audit of a traced module |
| critic | Dimension `spec_strength` on the proposed statements ([statement-review](references/statement-review.md)) | `formal_statements_proposed` |
| team lead + user | The user reviews statements with the checklist; the lead records the answer with `trace-check.py approve` | after the critic |
| testing-engineer | Differential harness against the oracle; every divergence becomes a fixed regression case and an `oracle_divergence_found` event | L0 and up |
| code-reviewer | Blocks a change to a traced module without a current `proof_checked` | the diff touches `trace.yaml` modules or `formal/` |
| cicd-devops | `formal-build` and `formal-diff` jobs, `.lake` cache, pinned versions | `formal/` exists |

## 5. Gate

```bash
bash formal/scripts/check-gate.sh [--level L0|L1|L2] [--emit-dir DIR] [--allow-unapproved]
```

It runs `lake build`, validates the trace, scans the sources, compiles a gate file with `example : <prop> := <theorem>` and `#print axioms` for every traced theorem and witness, and writes `proof_checked` or `proof_failed` to `--emit-dir` (`.local/formal/events/` locally, an artifact in CI; gate events are never committed). Each requirement is checked at its `target`; `--level` caps all of them. `--allow-unapproved` is the drafting self-check and emits nothing.

The gate fails on any of:

- `lake build` errors, or a theorem whose type is not exactly its traced statement (a weakened theorem does not type-check against the approved `Prop`).
- An axiom outside `propext`, `Classical.choice`, `Quot.sound`; `sorryAx` is tolerated only in a theorem at effective level L1, never in a witness. Compiler-trust axioms (`native_decide` adds one per use, named `<decl>._native.native_decide.ax_…`; older releases used `Lean.ofReduceBool`) only for theorems in `exceptions.native_decide`.
- An `axiom` declaration, `set_option debug.skipKernelTC`, `implemented_by` or `extern` outside `exceptions.implemented_by`, `sorry` in the model, statements, or oracle.
- A dangling link: a requirement id without its heading in `source`, a missing module, an undeclared or private traced name, an oracle op that `Oracle.lean` does not handle, a `.lean` file the library root does not import, a statement file importing proofs.
- A missing witness for a requirement at L1 or above (or `unconditional: true`).
- No `statements_approved` event for the current statements digest (`trace-check.py hash`: model plus `Spec/`), or one that does not cover every L1+ requirement, or a later rejection of that digest.
- A committed event that was edited or deleted, or a gate event committed under `formal/events/`.

`trace-check.py` subcommands: `check` (the static part, no Lean needed), `hash`, `fingerprint` (the inputs digest a gate event is bound to), `touched` (paths on stdin → traced requirements they touch), `gate-file`, `audit`, `approve`, `event`. The negative tests in `${CLAUDE_SKILL_DIR}/tests/run.sh` must stay green after any change to the scripts.

## 6. Events

Formal events are YAML files with the schema in the handoff protocol: [formal-events.md](../agent-handoff/references/formal-events.md). Agents record theirs with:

```bash
python3 formal/scripts/trace-check.py event formal_statements_proposed --by sdd-orchestrator \
  --requirements FR-001,FR-002 --field statement_files=Stack/Spec/Stack.lean
```

and name the event path in the handoff Output. `statements_approved` and `statements_rejected` come only from a human decision (§7); `proof_checked`, `proof_failed`, and `formal_drift_detected` only from the gate.

## 7. Statement Approval

The lead shows the user, for every requirement: the spec text, the `Prop`, the witness, the critic's `spec_strength` findings, and `git diff <previous approval commit> -- formal/<Pkg>/Model.lean formal/<Pkg>/Spec` when an earlier approval exists. The user answers with the [statement-review](references/statement-review.md) checklist. Only after an explicit answer from the user:

```bash
python3 formal/scripts/trace-check.py approve --decision approved --method ask-user-question \
  --requirements FR-001,FR-002            # rejected: --decision rejected --reason "..."
```

The event goes into the same commit as the statements. No agent runs `approve` on its own judgement, and an approval never carries over to edited statements: the digest changes and the gate asks again.

## 8. Working Loop

1. Read [lean-pitfalls](references/lean-pitfalls.md) before writing Lean; the toolchain is pinned in `formal/lean-toolchain`, and you never change it in a feature task.
2. Edit, then `lake build` in `formal/` (or `lake lean <file>` for one file — not `lake env lean`, which drops the lakefile options); read the first error, fix it, repeat. `#check name` before using a library lemma: a name you remember may not exist in this release.
3. Run `check-gate.sh --allow-unapproved --level L1` before you report statements; report the gate output, not your reading of it.
4. Hand off with the events you recorded and the open `sorry` count per requirement.

## References

- [when-to-formalize.md](references/when-to-formalize.md) — which requirements to tag, kinds, the per-feature limit
- [levels.md](references/levels.md) — L0–L2 inputs, outputs, done criteria, worked example
- [statement-review.md](references/statement-review.md) — the human and critic checklist for statements
- [lean-pitfalls.md](references/lean-pitfalls.md) — `sorry`, axioms, `native_decide`, termination, Lean 3 habits
- [differential-testing.md](references/differential-testing.md) — oracle protocol and the proptest harness
