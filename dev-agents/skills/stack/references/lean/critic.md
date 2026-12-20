# Lean — Critic Targets

The kernel checks proofs, not intentions: every claim of the form "this is proved" or "the type guarantees X" must survive the axiom audit, the escape hatches of the [Type Safety Policy](toolchain.md#type-safety-policy), and the question whether the statement says what the requirement says. Check that the [Lakefile Baseline](init.md#lakefile-baseline) (`autoImplicit` off, `--wfail`) is what actually builds the code in question, and read `lean-toolchain` before judging a claim about a tactic or lemma. In a formal package, statement strength is the `spec_strength` dimension of the `lean-verify` skill: apply its statement-review checklist there.

## Counterexample Targets

- **The statement, not the proof** — a theorem that is proved but says less than claimed: a hypothesis that is never satisfiable (vacuous), an implication where an equivalence was meant, a quantifier over the wrong type, a definition changed so the theorem became trivial, a lemma about `default` because the function uses `!`-accessors. Ask for a witness that the hypotheses can hold together.
- **Axioms behind "proved"** — `sorry`, `admit`, an `axiom` declaration, `native_decide`, or a dependency's axiom reached transitively. `#print axioms` on the claimed theorem settles it; anything beyond `propext`, `Classical.choice`, `Quot.sound` is a finding.
- **`autoImplicit` typos** — with `autoImplicit` on (a file with `set_option autoImplicit true`, or a check run through `lake env lean`, which drops the lakefile options), a misspelled name in a signature becomes a fresh universally quantified variable and the theorem states something else.
- **`Nat` is not a machine integer** — `a - b` is `0` when `b > a`, `n / 0 = 0`, nothing overflows. A model on `Nat` for code that runs on `UInt64` or `Int64` hides overflow and underflow; `((3 - 5 : Nat) : Int)` is `0` while `(3 : Int) - 5` is `-2`, so the place of a coercion changes the result.
- **Fixed-width wrapping** — `UInt8`/`UInt64` arithmetic wraps (`(255 : UInt8) + 1 = 0`) without a panic; `Int` division rounds toward negative infinity for a positive divisor (`-7 / 2 = -4`, `-7 % 2 = 1`), unlike C and Rust.
- **Panicking accessors** — `xs[i]!`, `get!`, `head!`, `toNat!`, `panic!` print and continue with `default` in compiled code: which input reaches them, and what does the program do with the default value afterwards? `LEAN_ABORT_ON_PANIC=1` turns the silent continuation into a crash for a reproducer.
- **`partial` and termination** — a `partial def` cannot be unfolded in proofs (`simp [f]` makes no progress), so any theorem "about it" is about something else; a non-terminating input of an outermost loop; deep non-tail recursion that aborts with `Stack overflow detected. Aborting.` on large input.
- **Strings** — `String.Pos` is a UTF-8 byte offset: a raw position computed from a character count lands inside a multi-byte character and reads a default character without an error; `String.length` counts characters, `utf8ByteSize` bytes.
- **`Float`** — no theory (nothing about it can be proved), `NaN == NaN` is `false`, and results depend on the platform's floating point: a claim proved on a `Nat` or `Int` model does not transfer.
- **Lawless instances** — a `BEq` and `Hashable` that disagree make `Std.HashMap` miss keys that are present; `deriving DecidableEq, BEq, Hashable` gives no `LawfulBEq`; two instances for one class on one type make elaboration pick by priority and import order.
- **`Inhabited` defaults** — a `default` that is a valid domain value (`0`, `""`) turns every panic and every `getD` into a plausible-looking wrong answer.
- **Effects in tasks** — `IO.asTask` returns `Task (Except IO.Error α)`: an error in a task nobody waits for is lost; a global `IO.Ref` written from several tasks without `Std.Mutex` loses updates; `IO.cancel` only requests cancellation — the task stops only if it polls `IO.checkCanceled`.
- **FFI and `implemented_by`** — the compiled code differs from the definition the proofs see: a theorem about the reference definition says nothing about the C function. Where is the test that compares them?
- **Exhaustiveness** — a wildcard match arm: what happens when a new constructor arrives? An `inductive` with a catch-all `other : String → T` constructor makes every match accept unknown data.
- **Decidability at scale** — `decide` on a proposition that is closed today but grows with the input (`(List.range 5000).length = 5000` already hits `maxRecDepth`); a proof that works on the test instance and times out on the real one.

## Scalability Red Flags

- `List` used as an indexed collection (`get`, `length`, `++` in a loop are linear); `l ++ [x]` in a fold (quadratic)
- An `Array` updated while another reference holds it: every `set!`/`push` copies the whole array (`dbgTraceIfShared` reports it); in-place updates need a unique reference
- Non-tail recursion over user-sized input in compiled code (stack overflow aborts the process)
- `String` built with repeated `++` in a loop instead of a `String` accumulator pushed in place or `String.join`
- Unbounded `IO.asTask` fan-out over input; a global cache in an `IO.Ref` without eviction
- Elaboration cost: `decide` or `simp` on goals that grow with a parameter, typeclass searches that time out (`maxHeartbeats` raised to pass), `import Mathlib` in a library (every importer rebuilds against all of Mathlib)
- `maxHeartbeats`/`maxRecDepth` raised on many declarations — the build time grows with each toolchain bump

## Completeness

- Every public definition has its characterising lemmas or `#guard_msgs` checks; every public theorem names the requirement it states.
- Error types are inductives with the data callers need; `main` maps each to a message and an exit code.
- Structures carry the instances callers need (`Repr` for tests and `#eval`, `DecidableEq`/`Hashable` for keys, `ToString` or `Repr` for messages, `Lean.FromJson`/`ToJson` for wire types).
- Termination of every recursive function is by structure or `termination_by`, not `partial`; the outermost `IO` loop handles shutdown.
- External input is parsed at the edge with every failure mapped; the parser rejects what the type cannot represent.
- The axiom audit covers every public theorem; the lean-action workflow runs it in CI, not only locally.
- Consumers: the toolchain tag consumers use, and the Mathlib tag in Mathlib mode, are built in CI.

## Dependency Risk

- Is every dependency pinned (`rev` is a tag or commit in the lakefile and a commit in `lake-manifest.json`), or does `lake update` pull a moving branch?
- Was the dependency's tag made for the project's toolchain? Lake builds every dependency with the root `lean-toolchain` and ignores theirs, so a tag for another release may fail to build or behave differently; a toolchain bump forces every dependent to move.
- Does the dependency ship a `lakefile.lean`? It is Lean code that runs on every `lake` invocation of every developer and CI job.
- Mathlib mode: how many lemma names and `simp` normal forms does the project rely on that Mathlib renames on its monthly bumps (deprecations last a limited time)?
- Does a dependency add axioms (`#print axioms` on a theorem that uses it), `native_decide`, `implemented_by`, or FFI code into the trusted base?
- Is the package the intended one (Reservoir scope and name, the repository URL in `lake-manifest.json`), maintained, and tagged for the current toolchain?
- Which dependencies or FFI bindings provide cryptography, and do they give post-quantum support ([toolchain.md](toolchain.md#post-quantum-cryptography))?

Investigation commands (read-only):

```bash
jq -r '.packages[] | "\(.name) \(.rev) \(.inputRev // "-") \(.url // .dir // "-")"' lake-manifest.json   # pinned revisions
cat .lake/packages/<name>/lean-toolchain                                     # the toolchain a dependency was tagged for (the root one builds it)
ls .lake/packages/*/lakefile.lean 2>/dev/null                                # dependencies whose configuration is code
git ls-remote --tags <url>                                                   # published tags of a dependency
curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>       # Reservoir metadata (404 = unknown)
```

## Second-Order Effects

- API evolution: a new constructor breaks every exhaustive match downstream; a renamed or restated theorem breaks every proof that cites it; adding or removing `@[simp]` changes what `simp` does in every importer; `@[expose]` added or removed changes what importers can unfold.
- Toolchain: a `lean-toolchain` bump changes tactics, lemma names, and the compiler at once, and forces every dependent package to move in step.
- Instances: a new global instance changes elaboration (and possibly which instance a proof unfolds) in every importer.
- Build time: a heavy import or an expensive `decide`/`simp` in a widely imported module slows every downstream build and every language-server session.
- Proof maintenance: unfiltered non-terminal `simp`, `decide` on growing goals, and `maxHeartbeats` raises are the proofs that break first on the next bump.
- Stored data: renamed fields of a `Lean.FromJson` structure break stored JSON; a reordered `inductive` changes derived `Ord` and serialized constructor indices.

## Scope and Bloat Signals

- New public declarations, theorems, namespaces, `lean_exe` targets, or `@[expose]` bodies the plan does not name — public lemmas and exposed bodies are a compatibility commitment
- New `[[require]]` entries the plan does not call for; Mathlib added for one lemma or one tactic core already has (`omega`, `grind`, `decide`, `simp`)
- A typeclass with one instance and no second use; a macro or custom tactic for a proof pattern used twice; an inductive family where a structure with a proof field suffices
- Theorems nobody states as a requirement and no other proof uses; `@[simp]` lemmas added "just in case"
- Runtime checks of facts a proof field or a `Fin` index already guarantees
- Compatibility shims for toolchains other than the pinned one

## Reproducers

A throwaway file under `.local/` that imports the module under test, run with `lake lean .local/Scratch.lean` (never `lake env lean`, which drops the lakefile options); delete it afterwards. Use `#eval` for a concrete counterexample, `example : f x = y := by decide` (or `rfl`) to pin a value the kernel confirms, `#print axioms <thm>` for "is it really proved", and `example (h : P) : False := ...` or a witness to show a hypothesis set is (or is not) satisfiable. For input-space claims, `by plausible` (with the Plausible package available, always in Mathlib mode) searches for a shrunk counterexample; when it finds none it closes the goal with `sorry`, so it is evidence, never a proof. For runtime claims, build the executable and run it with `LEAN_ABORT_ON_PANIC=1`. Never commit the reproducer.
