import Stack.Model

namespace Stack.Spec
open Stack.Model

/-- FR-001: popping right after pushing `x` returns `x` and the previous stack. -/
def popAfterPush : Prop :=
  ∀ (s : Stack) (x : Nat), pop (push s x) = some (x, s)

/-- FR-002: pop on a non-empty stack returns an element. -/
def popNonEmpty : Prop :=
  ∀ (s : Stack), s ≠ [] → (pop s).isSome

/-- FR-002 is not vacuous: a non-empty stack exists. -/
theorem popNonEmpty_witness : ∃ s : Stack, s ≠ [] :=
  ⟨[0], List.cons_ne_nil 0 []⟩

end Stack.Spec
