# Statement Review

A statement is approved by a human and challenged by the critic before that. The proof is never reviewed: the kernel checks it. Read every statement next to the requirement text, never on its own.

## Checklist

1. **Same meaning.** The `Prop` says what the requirement says, no more and no less: same trigger (`WHEN`), same obligation (`SHALL`), same scope. Every noun of the requirement maps to a model term.
2. **Not vacuous.** The premises can hold together: the witness proves it for a concrete input, and the witness's statement matches the premises (a witness for `s ≠ []` says nothing about `s.length > 3 ∧ s = []`). An implication whose premise is `False`, or a model function that ignores its input, makes any conclusion true.
3. **Not weaker than before.** Compare with the previously approved version (`git diff <approval commit>` on `Model.lean` and `Spec/`): no dropped conjunct, no added premise, `=` not relaxed to `≤`, `↔` not relaxed to `→`, no quantifier narrowed.
4. **Error branches covered.** The statement says what happens on invalid input (`none`, `.error`, unchanged state), not only on the happy path. A requirement with an error case and a statement without one is incomplete.
5. **Quantified over everything the requirement promises.** `∀` ranges over every input the requirement covers; a fixed constant, a bounded `List.range 10`, or a type narrower than the real input (`Nat` for a signed value) is a narrowing.
6. **The model is the right model.** Statements are about `Model.lean`, so a model that differs from the code makes a true theorem irrelevant: check it against the code's types, overflow behaviour, and error results, and against the oracle's divergence history.

## Critic Dimension `spec_strength`

The critic applies the checklist to `formal_statements_proposed` and reports each failure as a gap with dimension `spec_strength`:

- Critical: the statement contradicts the requirement, is vacuous, or is weaker than the approved version.
- Significant: an uncovered error branch, a narrowed quantifier, or a model that diverges from the code's types or error behaviour.
- Minor: naming, doc comment not quoting the requirement, a witness that proves less than all premises.

Evidence for vacuity is a proof of the premises' negation or a model term that ignores its input; evidence for weakening is the diff line. The critic may run `lake env lean` on a scratch file under `.local/` to try a counterexample, never on files under `formal/`.

## Human Decision

The user answers `approve`, `reject` (with the reason: it goes into the event), or `adjust` (back to sdd-orchestrator, then the critic again). Review time per feature is recorded in the run summary: review that takes longer than reviewing the spec itself is a signal that the statements are too many or too clever.
