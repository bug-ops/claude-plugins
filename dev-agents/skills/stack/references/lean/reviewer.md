# Lean — Code Review Rules

## Checklist Additions

### Proof Integrity
- [ ] No `sorry`, `admit`, `axiom`, `decreasing_by sorry`, or `native_decide` in the diff; `lake build --wfail` clean?
- [ ] Every new or changed public theorem depends only on `propext`, `Classical.choice`, `Quot.sound` (`#print axioms`, [toolchain.md](toolchain.md#type-safety-policy))?
- [ ] Changed theorem statements are the same claim or a stronger one; a weakened statement, a new hypothesis, or a changed definition that makes a proof trivial is called out in the PR?
- [ ] No `set_option debug.skipKernelTC`; no `maxHeartbeats` raised to `0` or file-wide; every raise has its reason comment?
- [ ] Formal package: the `lean-verify` gate is green and no traced statement changed without a new approval?

### Type Safety
- [ ] Ids are one-field structures, not `String`/`Nat` or an `abbrev`; types with an invariant have a private constructor or a proof field?
- [ ] No `xs[i]!`, `get!`, `head!`, `toNat!`, or `panic!` in domain code; bounds come from a proof in scope, `?`-accessors, or pattern matching?
- [ ] Matches over inductives list the constructors instead of a wildcard arm that would absorb a new one?
- [ ] Functions are total; any `partial def` is the outermost `IO` loop and carries its reason comment?
- [ ] `autoImplicit` not switched back on; no new file-level `set_option linter.<name> false`; suppressions are `set_option ... in` or `@[nolint ...]` on one declaration with a reason?
- [ ] External input parsed once into a typed structure; no raw `Lean.Json` or `String` travelling into the domain?
- [ ] `BEq`/`Hashable` instances used as map keys are lawful (`deriving DecidableEq, Hashable`, or `deriving BEq, Hashable, LawfulBEq`); no hand-written instance without its law?
- [ ] No `unsafe`, `implemented_by`, or `@[extern]` outside a module whose purpose it is; each has its invariant comment and a test against the reference definition?

### Errors and Effects
- [ ] Domain failures are `Except` with an inductive error type; `IO.userError` only at the edge; `main` returns a non-zero exit code on failure?
- [ ] Every `IO.asTask`/`Task` has an owner that waits for it and reads its `Except`; concurrency over user-sized input is bounded?
- [ ] Shared `IO.Ref` state is owned by one task or guarded by `Std.Mutex`?

### Safety & Security
- [ ] `IO.Process.spawn`/`output` with an argument array, never a shell string built from input?
- [ ] Paths from input checked against a base directory before `IO.FS` access?
- [ ] Changes to `lakefile.lean` reviewed as code that runs on every `lake` invocation; new `[[require]]` entries pinned to a tag or commit?
- [ ] Change touches TLS, key exchange, signatures, encryption, tokens, or an FFI binding that provides them: no binding that drops `X25519MLKEM768`, no hand-written public-key primitive, every remaining `PQC gap` reported ([toolchain.md](toolchain.md#post-quantum-cryptography))?

### Testing
- [ ] New public behaviour has a theorem, an `example`, or a `#guard_msgs` test in the test driver; no expectation loosened without checking the new output?
- [ ] `plausible` used only as a test (it closes a goal with `sorry` when it finds no counterexample), never left in a delivered proof?

### Formatting
- 🔵 NITPICK formatting findings: Lean has no formatter — match the surrounding style (two-space tactic indentation, `·` focus dots, one declaration per blank-line-separated block); in Mathlib mode the `linter.style.*` linters decide.

## Modern Language Review

There is no knowledge skill; the pinned toolchain is the reference ([Project Facts](toolchain.md#project-facts)). Flag 🟢 SUGGESTION where the toolchain offers a better form than the diff uses, after checking it with `#check` or a build: `grind` or `omega` instead of a long manual arithmetic proof, `simp?`'s `simp only [...]` instead of an unfiltered non-terminal `simp`, `Vector α n` from core instead of a hand-rolled length-indexed list, `for h : i in [:xs.size]` with checked indexing instead of `!`, `Std.HashMap` (`import Std.Data.HashMap`) instead of association lists on hot paths, `Std.Async` instead of hand-managed task lists, `deriving` instead of hand-written `DecidableEq`/`Hashable`/`Repr`/`Ord`, `@[deprecated ... (since := ...)]` instead of silent removal, `f.eq_def` instead of `unfold` chains. On a module-system package, `lake shake` (after a full `lake build`) reports imports the diff no longer needs. Never suggest a tactic or API the pinned toolchain does not have.

## Lean-Specific Review Points

### Panicking Accessor

```lean
-- 🔴 CRITICAL: out of bounds prints an error and continues with 0 — the caller gets a wrong value
-- ❌ BAD
def firstOrZero (xs : Array Nat) : Nat := xs[0]!

-- ✅ GOOD: the absence is visible to the caller, or the bound is a precondition
def first? (xs : Array Nat) : Option Nat := xs[0]?
def first (xs : Array Nat) (h : 0 < xs.size) : Nat := xs[0]
```

### `sorry`, `axiom`, and `native_decide`

```lean
-- 🔴 CRITICAL: the build passes, the theorem is unproved, and every theorem built on it inherits the gap
-- ❌ BAD
axiom insertSorted_length (x : Nat) (l : List Nat) : (insertSorted x l).length = l.length + 1
theorem t : 2 ^ 64 % 7 = 2 := by native_decide

-- ✅ GOOD: proved by the kernel; `#print axioms length_insertSorted` lists none
theorem length_insertSorted (x : Nat) (l : List Nat) :
    (insertSorted x l).length = l.length + 1 := by
  induction l with
  | nil => rfl
  | cons y ys ih => simp only [insertSorted]; split <;> simp [ih]
theorem t : 2 ^ 64 % 7 = 2 := by decide
```

Finding a `sorry`: `lake build --wfail` reports `declaration uses 'sorry'`; an `axiom` or `native_decide` shows only in the axiom audit — run it on every public theorem the diff touches.

### `partial def` in the Domain

```lean
-- 🟡 IMPORTANT: opaque to proofs — `simp [gcdP]` makes no progress, so nothing about it can be proved
-- ❌ BAD
partial def gcdP (a b : Nat) : Nat := if b = 0 then a else gcdP b (a % b)

-- ✅ GOOD: total, with the decreasing measure stated
def gcd' (a b : Nat) : Nat :=
  if h : b = 0 then a
  else
    have : a % b < b := Nat.mod_lt _ (Nat.pos_of_ne_zero h)
    gcd' b (a % b)
termination_by b
```

### Wildcard Match Arm

```lean
-- 🟡 IMPORTANT: a new constructor (`refunded`) silently gets the "Awaiting payment" label
-- ❌ BAD
def label : Payment → String
  | .paid r => s!"Paid ({r})"
  | _ => "Awaiting payment"

-- ✅ GOOD: a new constructor fails elaboration here until it is handled
def label : Payment → String
  | .pending => "Awaiting payment"
  | .paid r => s!"Paid ({r})"
  | .refunded r => s!"Refunded ({r})"
```

### Unfiltered Non-Terminal `simp`

```lean
-- 🟡 IMPORTANT: the next step depends on whatever the simp set produces today; a lemma added upstream breaks it
-- ❌ BAD
theorem len (xs ys : List Nat) (h : xs.length = 2) : (xs ++ ys).length = ys.length + 2 := by
  simp [h]
  omega

-- ✅ GOOD: `simp?` printed the lemma list; the proof states exactly what it relies on
theorem len (xs ys : List Nat) (h : xs.length = 2) : (xs ++ ys).length = ys.length + 2 := by
  simp only [List.length_append, h]
  omega
```

A `simp` that closes the goal is fine unfiltered. Mathlib mode reports the non-terminal case through `linter.flexible`.

### Lawless `BEq` / `Hashable`

```lean
-- 🔴 CRITICAL: keys equal by `==` hash differently — `HashMap.get?` misses a key that is present
-- ❌ BAD
structure Key where
  id : Nat
  label : String
instance : BEq Key := ⟨fun x y => x.id == y.id⟩
instance : Hashable Key := ⟨fun k => hash k.label⟩

-- ✅ GOOD: derived together; `LawfulBEq Key` and `LawfulHashable Key` are inferred
structure Key where
  id : Nat
  label : String
  deriving DecidableEq, Hashable
```

`deriving DecidableEq, BEq, Hashable` loses `LawfulBEq` (the derived `BEq` replaces the one that comes from `DecidableEq`); derive `DecidableEq` without `BEq`, or add `LawfulBEq` to the `deriving` list.

### Comment Hygiene

```lean
-- 🟢 SUGGESTION: a doc comment that restates the name, and a comment narrating the code
-- ❌ BAD
/-- Adds two amounts. -/
def Cents.add (a b : Cents) : Cents :=
  -- add the values
  ⟨a.val + b.val⟩

-- ✅ GOOD
/-- Sums two amounts; `Cents` has no upper bound, so the sum never wraps. -/
def Cents.add (a b : Cents) : Cents := ⟨a.val + b.val⟩
```

## Tools

```bash
lake build --wfail                     # Elaboration, kernel checks, sorry, linters (init.md#lakefile-baseline)
lake test                              # Test driver (#guard_msgs, #guard, executable tests)
lake lint                              # Lint driver and builtin lints
lake shake                             # Unused imports (module-system packages, after a full lake build)
lake lean .local/Axioms.lean           # #print axioms for the theorems the diff touches
```

The language server answers review questions without a build: hover for the elaborated type of a term or the statement of a lemma, find references for every use of a changed theorem or structure field, and go to definition for the version of a library lemma the toolchain actually has ([toolchain.md](toolchain.md#language-server)).
