import Stack.Spec.Stack

namespace Stack.Proofs
open Stack.Model

theorem popAfterPush : Stack.Spec.popAfterPush := by
  intro s x
  rfl

theorem popNonEmpty : Stack.Spec.popNonEmpty := by
  intro s h
  cases s with
  | nil => exact absurd rfl h
  | cons x s => rfl

end Stack.Proofs
