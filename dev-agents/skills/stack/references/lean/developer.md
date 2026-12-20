# Lean — Developer Rules

## Code Quality Requirements

**Every public declaration**: clear single responsibility, a doc comment ([Documentation Conventions](toolchain.md#documentation-conventions)), and a check — a theorem about it, an `example`, or a `#guard_msgs` test.

**Types first**:
- Put invariants into types: a structure with a proof field or a subtype for a constrained value, `Fin n` or an index with a bound proof, `Vector α n` for a sized collection. A smart constructor returns `Option` or `Except`; code that holds the value never re-checks it.
- Model alternatives as an `inductive` and match on it exhaustively — Lean rejects a missing case, so never add a wildcard `| _ => ...` that would swallow a constructor added later, unless every remaining constructor really behaves the same.
- Ids and unit-bearing values are a `structure` with one field (`structure OrderId where val : String deriving DecidableEq, Hashable, Repr`), not a bare `String` or `Nat`; an `abbrev` adds no type safety.
- Functions are total: structural recursion, or `termination_by` with `decreasing_by` when the measure is not found automatically. `partial def` only for an outermost `IO` loop, with the reason comment.
- Indexing with a proof (`xs[i]` with `h : i < xs.size` in scope, `for h : i in [:xs.size]`), `xs[i]?`, or pattern matching — never `xs[i]!`, `get!`, `head!`, or `panic!` in domain code ([Type Safety Policy](toolchain.md#type-safety-policy)).
- Derive instances (`deriving Repr, DecidableEq, Hashable, Ord, Inhabited`; with `DecidableEq` do not also derive `BEq`, which replaces the lawful one) instead of writing them; a hand-written `BEq` or `Hashable` comes with its lawfulness proof or is not used as a map key.
- Generic code takes the narrowest typeclass (`[BEq α]` before `[DecidableEq α]` before `[Ord α]`); `Type u` universe parameters stay explicit in library code that others instantiate.
- External input (arguments, files, JSON, environment variables) is parsed once into a typed structure at the edge; a raw `Lean.Json` or `String` never travels into the domain.
- Use `Array` for data built and read in code and `List` for data you reason about by induction; convert at the boundary, not back and forth inside a loop.

**Proofs**:
- State the theorem first, then prove it; a statement you weaken to make a proof go through is a different theorem — say so in the handoff.
- Prefer robust automation over brittle term proofs: `simp only [...]` with the lemma list (`simp?` prints it), `omega` for linear arithmetic over `Nat`/`Int`, `decide` for small closed propositions, `grind` where the release has it. An unfiltered `simp` in the middle of a proof breaks when the simp set changes; close a goal with it or use `simp only`.
- Name `@[simp]` lemmas only when the left side is strictly more complex than the right and the lemma cannot loop; the simp-normal form is part of the API.
- `rfl` and `decide` only work on definitions that reduce: well-founded recursion does not — prove facts about such functions with `simp [f]`, `unfold f`, or the equation lemmas (`f.eq_def`).
- Nothing in delivered code depends on `sorryAx` or a new axiom; check `#print axioms` for each theorem you add.

**Error handling**:
- Domain failures are `Except ε α` with `ε` an inductive error type that carries the data a caller needs; `ExceptT ε IO` when the code also does `IO`.
- `IO.userError` and `throw` with a message only at the program edge; `main` maps errors to a message and a non-zero exit code (`IO UInt32` return or `IO.Process.exit`).
- Release resources with `try ... finally` (or a `with`-style helper the project has); file handles from `IO.FS.Handle.mk` close when dropped, but locks, child processes, and temporary files do not.
- A `panic!` is a bug report, not control flow: it prints and continues with `default`, so the program keeps running on a wrong value.

**Concurrency rules**:
- Tasks (`Task`, `IO.asTask`, `Std.Async`) have an owner that waits for them (`IO.wait`, `IO.waitAny`) and a cancellation path (`IO.cancel`, `IO.checkCanceled` in long loops); a dropped task's exception is lost.
- Shared mutable state lives in an `IO.Ref` or a `Std.Mutex` (`import Std.Sync.Mutex`) owned by one module, never in a global `initialize` ref used from several tasks without a lock.
- Bound the number of concurrent tasks over user-sized input.

## DRY Extraction Targets

- Same definition for several types → one definition over a typeclass, or a structure parameter
- Same proof steps in 2+ theorems → a lemma (often `@[simp]`) or a local `theorem` in a `section`
- Same hypotheses on many theorems → `variable` in a `section` (the `linter.unusedSectionVars` linter catches ones a theorem does not use)
- Same tactic sequence in 2+ proofs → a `macro` only when it is stable and documented; otherwise a lemma
- Same validation of external input → one parser into the typed structure

## Lean 3 and Mathlib Habits

What goes wrong when you write Lean 4 from Lean 3 or Mathlib memory:

| Wrong (Lean 3 or Mathlib) | Lean 4 |
|---|---|
| `begin … end` | `by` followed by an indented tactic block |
| `λ x, e`, `assume h,` | `fun x => e` (Mathlib prints `fun x ↦ e`), `intro h` |
| `cases h with x hx` | `obtain ⟨x, hx⟩ := h`, or `cases h with \| intro x hx => …` |
| `induction n with n ih` | `induction n with \| zero => … \| succ n ih => …` |
| `{ tac }` focus blocks | `· tac` |
| `rw foo`, `refl` | `rw [foo]`, `rfl` |
| `nat.succ`, `list.map` | `Nat.succ`, `List.map` |
| `import data.list.basic` | core has `List`, `Array`, `Option`, `Nat`, `Int`, `String`; Mathlib modules are `Mathlib.Data.List.Basic` |
| `lemma` | `theorem` (`lemma` exists only with Mathlib) |
| `norm_num`, `linarith`, `ring`, `positivity`, `aesop`, `field_simp` | Mathlib (or Aesop) only; in core mode use `omega`, `decide`, `simp`, `grind` |

In core mode, a tactic the parser rejects does not exist in the pinned release: do not guess another name, use one that `#check`s or that the build accepts.

## Incremental Verification

The language server reports elaboration errors after each edit ([toolchain.md](toolchain.md#language-server)): fix them before the next edit. After each definition or theorem run `lake lean <file>` (never `lake env lean`, which drops the lakefile options), read the first error only, fix it, and repeat; put exploratory `#eval`, `#check`, `#print axioms`, and `exact?` lines in a scratch file under `.local/`. Run `lake build --wfail` and `lake test` before handing off; the full check suite from [Commands](toolchain.md#commands) is the gate.

## Never Weaken Checks — Lean Forms

- Do not add `sorry`, `admit`, `axiom`, `decreasing_by sorry`, or `native_decide` to close a goal you cannot prove; report the open goal instead
- Do not weaken a theorem's statement, add a hypothesis that makes it vacuous, or change a definition so a proof becomes trivial without saying so in the handoff
- Do not switch `autoImplicit` back on, raise `maxHeartbeats` to `0`, or add `set_option debug.skipKernelTC`
- Do not suppress a linter file-wide or in the lakefile, or run `lake lint --record-exceptions`; the only accepted form is a reasoned `set_option linter.<name> false in` or `@[nolint <name>]` on one declaration
- Do not turn a total function into a `partial def` or a checked accessor into a `!` accessor to get past the termination checker or a missing proof
- Do not delete or loosen a `#guard_msgs` expectation without confirming the new output is correct, or move a failing test out of the test driver
- Do not drop `--wfail` from a build command or mark a CI step `continue-on-error`

## Dependencies Added

In the handoff list the package, scope, the `rev` pinned (a tag matching the toolchain, or a commit), the modules you import from it, and the reason. Add a `[[require]]` entry (or a `require` line), run `lake update <name>`, and commit the lakefile and `lake-manifest.json` together; in Mathlib mode run `lake exe cache get` after it. Lake builds every dependency with the root's toolchain and ignores the dependency's `lean-toolchain`, so pick the tag made for the pinned release; a tag made for another release may fail to build — say so instead of changing the project's toolchain.

A dependency or FFI binding that provides cryptography (TLS, key exchange, signatures, encryption, tokens) is added or bumped only with the checks in [toolchain.md](toolchain.md#post-quantum-cryptography) passing. A gap you cannot close goes into the handoff as a `PQC gap` with a `security` Follow-up.

## Anti-patterns

- `sorry`, `admit`, `axiom`, or `native_decide` in a delivered declaration; a theorem whose `#print axioms` shows more than `propext`, `Classical.choice`, `Quot.sound`
- `xs[i]!`, `Option.get!`, `List.head!`, `panic!` in domain code; a `partial def` that is not the outermost `IO` loop
- `String` or `Nat` as an id; an `abbrev` used as if it were a new type; a raw `Lean.Json` passed through the domain
- A wildcard match arm that hides new constructors; an `inductive` with a catch-all `other : String → Foo` constructor
- `Nat` arithmetic for values that are machine integers elsewhere (`a - b` is `0` when `b > a`, nothing overflows): use `UInt64`, `Int`, or `BitVec n` when the behaviour must match
- `Float` in code that proofs reason about (it has no theory)
- An unfiltered `simp` in the middle of a proof; a `@[simp]` lemma that loops or rewrites to a more complex term
- `set_option maxHeartbeats` raised file-wide or to `0`; `set_option linter.<name> false` without `in`
- A hand-written `BEq`/`Hashable` without lawfulness used as a `HashMap` key
- `String` error values in domain code; `IO.userError` below `main`
- `IO.asTask` without anyone waiting for the result; a global `IO.Ref` mutated from several tasks without a lock
- A hand-written public-key primitive, or an FFI binding that drops `X25519MLKEM768`
