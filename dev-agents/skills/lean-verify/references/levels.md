# Levels

Each level builds on the previous one; stopping at any level is a valid outcome.

## L0 — Oracle

- **Input**: a requirement tagged `Formal` with a pure core identified by the architect.
- **Work**: write the model in `formal/<Pkg>/Model.lean` as total functions over simple data (`Nat`, `Int`, `Bool`, `String`, `List`, `Option`, structures with `deriving Repr, DecidableEq`); add one `Oracle.lean` case per operation; list the ops under `oracle_ops`. The testing-engineer builds the harness ([differential-testing.md](differential-testing.md)).
- **Done**: `lake build` green, the oracle answers every op, the harness runs N cases (CI: `PROPTEST_CASES`, 2048 by default) with zero divergences, and `formal_model_drafted` is recorded.

## L1 — Statements

- **Input**: the L0 model.
- **Work**: per requirement clause, a `def <name> : Prop` in `Spec/<Area>.lean` whose doc comment quotes the requirement; a named witness theorem for its premises (proved, never `sorry`); a stub `theorem <name> : <Pkg>.Spec.<name> := by sorry` in `Proofs/<Area>.lean`; the trace entry.
- **Done**: `check-gate.sh --allow-unapproved --level L1` green, `formal_statements_proposed` recorded, the critic's `spec_strength` dimension has no unresolved Critical or Significant gap, and a human recorded `statements_approved` for the current digest. After that, `check-gate.sh --level L1` is green with no flag.

## L2 — Proofs

- **Input**: approved L1 statements.
- **Work**: replace each `sorry` in `Proofs/`. Helper lemmas go in `Proofs/` too; nothing in `Model.lean` or `Spec/` changes (that would void the approval).
- **Done**: `check-gate.sh` green with the requirement at `target: L2`: no `sorry`, only whitelisted axioms, every theorem typed exactly as its statement.
- **Role**: proofs are assigned after the pilot; until then L2 is reached only on explicit request.

## L3 — Code link (planned)

Extracting the Rust module with Charon/Aeneas and proving it refines the model. Not supported: `trace-check.py` rejects `target: L3`.

## Worked Example

Spec, FR-002: "WHEN pop is called on a non-empty stack THE SYSTEM SHALL return an element", `Formal: invariant`, `Formal target: L1`.

`formal/Stack/Model.lean`:

```lean
namespace Stack.Model

abbrev Stack := List Nat

def pop : Stack → Option (Nat × Stack)
  | [] => none
  | x :: s => some (x, s)

end Stack.Model
```

`formal/Stack/Spec/Stack.lean`:

```lean
import Stack.Model

namespace Stack.Spec
open Stack.Model

/-- FR-002: pop on a non-empty stack returns an element. -/
def popNonEmpty : Prop :=
  ∀ (s : Stack), s ≠ [] → (pop s).isSome

/-- FR-002 is not vacuous: a non-empty stack exists. -/
theorem popNonEmpty_witness : ∃ s : Stack, s ≠ [] :=
  ⟨[0], List.cons_ne_nil 0 []⟩

end Stack.Spec
```

`formal/Stack/Proofs/Stack.lean` at L1 is `theorem popNonEmpty : Stack.Spec.popNonEmpty := by sorry`; at L2:

```lean
theorem popNonEmpty : Stack.Spec.popNonEmpty := by
  intro s h
  cases s with
  | nil => exact absurd rfl h
  | cons x s => rfl
```

The complete package, used by the gate's negative tests, is in `tests/fixture/` of this skill.
