# Lean Pitfalls

What goes wrong when an LLM writes Lean, and the fix. The project pins one Lean 4 release in `formal/lean-toolchain` and uses no Mathlib unless a requirement needs it: write for that core only, and let `lake build` settle every doubt.

## Lean 3 and Mathlib Habits

| Wrong (Lean 3 or Mathlib) | Lean 4 core |
|---|---|
| `begin … end` | `by` followed by an indented tactic block |
| `λ x, e`, `assume h,` | `fun x => e`, `intro h` |
| `cases h with x hx` | `obtain ⟨x, hx⟩ := h`, or `cases h with \| intro x hx => …` |
| `induction n with n ih` | `induction n with \| zero => … \| succ n ih => …` |
| `{ tac }` focus blocks | `· tac` |
| `rw foo`, `refl` | `rw [foo]`, `rfl` |
| `nat.succ`, `list.map` | `Nat.succ`, `List.map` |
| `import data.list.basic` | nothing: core has `List`, `Option`, `Nat`, `Int`, `String` |
| `lemma` | `theorem` (`lemma` comes from Mathlib) |
| `norm_num`, `linarith`, `ring`, `positivity`, `aesop` | `omega` (linear `Nat`/`Int` arithmetic), `decide`, `simp`, `simp_all`; these five need Mathlib or extra packages |

Core tactics worth knowing: `intro`, `exact`, `apply`, `refine`, `constructor`, `cases`, `rcases`, `obtain`, `induction`, `simp`, `simp_all`, `simp?`, `omega`, `decide`, `rfl`, `unfold`, `split`, `contradiction`, `exfalso`, `funext`, `calc`, `exact?`, `apply?`. A tactic the build reports as unknown does not exist in the pinned release: do not guess another name, use one of these.

## Names

- `#check List.length_append` before using a lemma. Library names change between releases; a remembered name is a hypothesis, `#check` is the fact.
- `exact?` and `apply?` search the environment; `simp?` prints the `simp only` list it used.
- Traced declarations are public and ASCII-named; `example` has no name and cannot be traced, so witnesses are named theorems.

## Things the Gate Rejects

- `sorry` and `admit` both add `sorryAx`. They are allowed only in `Proofs/` at L1.
- `axiom` declarations: never. If you need an assumption, make it a premise of the statement, visible to the reviewer.
- `native_decide` adds an axiom per use (`<decl>._native.native_decide.ax_…`; `Lean.ofReduceBool` in older releases): it trusts the compiler, not the kernel, and every theorem built on it inherits the axiom. Only with an entry in `exceptions.native_decide` and a reason in the PR. `bv_decide` (needs `import Std.Tactic.BVDecide`) is kernel-checked in the pinned release; `#print axioms` settles it for your theorem.
- `implemented_by` and `@[extern]` make the compiled code differ from the definition the proofs see: the oracle would test one function and the theorems another. Only with an entry in `exceptions.implemented_by`.
- `set_option debug.skipKernelTC`: never.

## Model Hazards

- **`partial def` is opaque**: nothing can be proved about it. Model functions are total — structural recursion, or `termination_by` with a measure (`decreasing_by` when the goal is not automatic). Only the oracle's `serve` loop is `partial`.
- **Well-founded recursion does not reduce by `rfl`**: prove facts about such functions with `simp [f]` or `unfold f` and the equation lemmas, not `rfl` or `decide`.
- **`Nat` is not a machine integer**: `a - b` is `0` when `b > a`, `n / 0 = 0`, and nothing overflows. Model Rust's `checked_*` with `Option`, wrapping arithmetic with `UInt32`/`UInt64` or `BitVec n`, signed values with `Int`. A model on `Nat` for `u32` code hides overflow bugs.
- **`Float` has no theory**: avoid it in the model; use `Int` or a scaled integer.
- **Strings**: reason over `List Char` (`s.toList`) when a statement needs character structure.
- **Maps**: model with association lists or sorted lists; `Std.HashMap` has few lemmas.
- **`autoImplicit` is off** in the lakefile: with it on, a typo in a name becomes a new universally quantified variable and silently changes the statement.
- **`decide` needs `Decidable`**: add `deriving DecidableEq, Repr` to model structures; for large instances `decide` hits `maxRecDepth`, so prove with `simp` or `omega` instead.

## Loop

`lake build` from `formal/`, read the first error only, fix, rebuild. `lake env lean Stack/Proofs/Stack.lean` checks one file faster. Put exploratory `#eval`, `#check`, and `#print axioms` lines in a scratch file under `.local/`, run it with `lake env lean`, and never leave them in `formal/`.
