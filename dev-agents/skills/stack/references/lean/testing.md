# Lean — Testing Rules

Test code is Lean code: it builds with the pinned toolchain and the lakefile's `leanOptions` (the test library turns off only `linter.missingDocs`, per the [Lakefile Baseline](init.md#lakefile-baseline)), and it passes `lake build --wfail`. Lean has two kinds of checks: tests that run code on chosen inputs, and theorems the kernel checks for all inputs. Prefer the theorem where the property is crisp; keep tests for behaviour that reaches `IO`, for code that does not reduce, and for documented examples. In a `lean-verify` formal package the gate script and the differential harness decide ([../../../lean-verify/references/differential-testing.md](../../../lean-verify/references/differential-testing.md)); this file covers the Lean side only.

## Tools

Use what the repo configures; for new setups core Lean is enough.

- Runner: `lake test`, which runs the package's `testDriver` (`lake check-test` says whether one exists). A **library** driver is only built: its `#guard_msgs` and `#guard` checks fail the build, so `lake test` fails. An **executable** driver is built and run: its exit code becomes the exit code of `lake test`. Never introduce a second runner.
- Assertions at build time: `#guard_msgs in` before a command compares its messages with the doc comment above it; `#guard <expr>` evaluates a `Bool` or decidable `Prop` with the compiler and fails when it is false; `example : <prop> := by decide` (or `rfl`, `simp`) has the kernel check a closed fact.
- Assertions at run time (executable driver): compare and return a non-zero `UInt32` from `main`, or `throw` (an uncaught exception exits 1). LSpec or another framework only where the lakefile already requires it.
- Property tests: Plausible (`leanprover-community/plausible`, already a Mathlib dependency): the `plausible` tactic and the `#test` command.
- Processes and files: `IO.Process.output { cmd, args }` (fields `exitCode`, `stdout`, `stderr`), `IO.FS.withTempFile`, `IO.FS.withTempDir`.
- Timing: `IO.monoNanosNow` and `hyperfine` on the built executable ([performance.md](performance.md)); there is no benchmark harness in core.
- Coverage and mutation testing: no tool exists (see [Coverage](#coverage) and [Mutation Testing](#mutation-testing)).

Commands that matter:

| Command | Use |
|---------|-----|
| `lake test` | The configured test driver; exit code is the driver's (library driver: build result) |
| `lake build FooTest.Parse` | One test module, faster than the whole suite |
| `lake lean FooTest/Parse.lean` | One test file with the package options, imports built first |
| `lake build --wfail FooTest` | The test library under the warning gate |
| `lake exe <test-exe> [args]` | An executable driver with arguments (a filter the driver implements) |

## Test Layout

- Tests live in their own library next to the sources: `Foo/Parse.lean` → `FooTest/Parse.lean`, collected by `globs = ["FooTest.+"]` and named as `testDriver` ([Lakefile Baseline](init.md#lakefile-baseline)). An executable driver (`[[lean_exe]] name = "test"`, `root = "TestMain"`) is for tests that need `IO`: processes, files, the network.
- Fixtures go to `test/fixtures/` (or the directory the repo uses), read through paths relative to the package root, which is the working directory of `lake test`.
- A small `#guard_msgs` example next to a definition in the library itself is documentation; the test library holds the cases.
- `lake test` builds the library under test first; a test module imports only the modules it tests.

**Acceptance tests** (dedicated test files the developer never edits): `FooTest/Acceptance/<Feature>.lean`. Tests against a new function need a signature stub first: the full signature, its doc comment, unused parameters prefixed with `_`, and the body `panic! "TODO(#<issue>): not implemented"` (the result type needs an `Inhabited` instance). The stub passes `lake build --wfail`; the acceptance `#guard_msgs` fails on it, because `#eval` prints a `PANIC at …` message and the default value instead of the expected output. A `sorry` body does not work as a stub: the build warns, and `#eval` refuses to run code that depends on `sorry` ("Aborting evaluation since the expression depends on the 'sorry' axiom").

**Naming**: one test module per source module, `FooTest/<Module>.lean`; inside it, a doc comment or a `-- scenario:` line above each check names the case, because `#guard_msgs` checks have no names of their own. Theorems that serve as tests are named for the property (`parse_print_roundtrip`).

```lean
-- Foo/Port.lean
/-! # Ports -/

/-- Errors of `parsePort`. -/
inductive PortError where
  /-- Not a decimal number. -/
  | notANumber (raw : String)
  /-- Zero or above 65535. -/
  | outOfRange (n : Nat)
  deriving Repr, DecidableEq

/-- A TCP port, never zero. -/
structure Port where
  /-- The number. -/
  val : Nat
  /-- In range and not zero. -/
  valid : val < 65536 ∧ val ≠ 0

/-- Parses a decimal port number. -/
def parsePort (raw : String) : Except PortError Port :=
  match raw.toNat? with
  | none => .error (.notANumber raw)
  | some n => if h : n < 65536 ∧ n ≠ 0 then .ok ⟨n, h⟩ else .error (.outOfRange n)
```

```lean
-- FooTest/Port.lean
import Foo.Port

-- scenario: plain port
#guard (parsePort "80").toOption.map (·.val) == some 80

-- scenario: zero is rejected
/-- info: Except.error (PortError.outOfRange 0) -/
#guard_msgs in
#eval (parsePort "0").map (·.val)

-- scenario: not a number
/-- info: Except.error (PortError.notANumber "x") -/
#guard_msgs in
#eval (parsePort "x").map (·.val)
```

- `#guard_msgs` compares the whole message text; filter with `#guard_msgs (drop info) in`, `(error) in`, or `(whitespace := lax) in` only when the dropped part is irrelevant to the case.
- A mismatch is a build error that prints the expected and the actual text (`- info: …` / `+ info: …`); read both before changing the expectation.
- `#guard` and `#eval` run through the compiler and interpreter, so they work on functions that do not reduce in the kernel (`String.toNat?`, well-founded recursion); `decide` and `rfl` do not ([Compile-Time Checks](#compile-time-checks)).

## Type-Guaranteed Inputs

The elaborator and the kernel prove these, so they get no runtime test: an argument of the wrong type, a missing or extra argument, a non-exhaustive `match` on an inductive, a value that violates a proof field of a structure or subtype (`Port` with `val = 0` cannot be built), an out-of-bounds index written with a bound proof, a `Fin n` outside `0..n-1`, a `Vector α n` of the wrong length, a function that does not terminate (unless `partial`).

- Test a checked constructor once (`parsePort`, `Email.parse`); functions taking the result never re-test invalid values — they cannot receive one.
- Constructors handled by one match arm share a test; give a constructor its own test only when its branch differs.
- No tests for structure projections, derived `Repr`, `DecidableEq`, `BEq`, or `Hashable` instances.
- What Lean does not prove: the behaviour of `partial def`, `unsafe`, `implemented_by`, and `@[extern]` code; `!`-accessors and `panic!` (they continue with `default`); `Nat` subtraction and division semantics (`a - b = 0` when `b > a`, `n / 0 = 0`) where the code models machine arithmetic; `Float`; `IO`. These keep runtime tests.
- Trust boundaries keep their runtime tests: argument parsing, file and JSON input (`Lean.FromJson`), environment variables, process output. Test the parser with every invalid class (missing field, wrong type, extra field when the format rejects it, empty input, oversized input).

## Proofs as Tests

A theorem replaces a family of tests: `theorem parse_print (p : Port) : parsePort (toString p.val) = .ok p` covers every port, where a test covers the ones you picked.

- Before proving, test the statement: `plausible` searches for a counterexample on random inputs. A counterexample means the statement (or the code) is wrong — fix that, do not start the proof.
- `plausible` on a statement it cannot refute prints `Unable to find a counter-example` and **closes the goal with `sorry`** (`declaration uses 'sorry'`). It is a test, never a proof: replace it with a real proof, or move the check to `#test` in the test library.
- Prefer statements about the public API over statements about helpers; a theorem pinned to an internal shape breaks on every refactor.
- A proof that needs `sorry`, a new `axiom`, or `native_decide` is not a test that passes ([Type Safety Policy](toolchain.md#type-safety-policy)); report the open goal instead.
- Check each new theorem with `#print axioms` (only `propext`, `Classical.choice`, `Quot.sound`).

## Integration Tests

Tests that touch files, processes, or the network run in the executable driver:

```lean
-- TestMain.lean
import Foo

/-- Runs the built CLI and checks its exit code and stderr. -/
def cliRejectsBadInput : IO Bool := do
  let out ← IO.Process.output { cmd := ".lake/build/bin/foo", args := #["--port", "x"] }
  return out.exitCode != 0 && (out.stderr.splitOn "not a number").length > 1

/-- Round-trips a config file through a temporary file. -/
def configRoundTrip : IO Bool :=
  IO.FS.withTempFile fun h path => do
    h.putStrLn "port = 8080"; h.flush
    return (← Foo.loadConfig path).toOption.isSome

/-- Test driver: non-zero exit when any check fails. -/
def main : IO UInt32 := do
  let results ← [("cli rejects bad input", cliRejectsBadInput),
                 ("config round trip", configRoundTrip)].mapM fun (name, t) => do
    let ok ← t
    unless ok do IO.eprintln s!"FAIL: {name}"
    return ok
  return if results.all id then 0 else 1
```

- The driver builds the executable it runs only when the lakefile says so: list the program among `defaultTargets` or build it in CI before `lake test`.
- Each test creates its own temporary files and directories (`IO.FS.withTempFile`, `IO.FS.withTempDir`); never a fixed path under `/tmp` or the repository.
- Real services (a database, an HTTP endpoint) come from a container the CI job starts; a unit test never reaches the network.

## Concurrency and Time Tests

Core Lean has no fake clock and no deterministic scheduler.

- Inject time: pass the clock as a parameter (`now : IO Nat` or a value) instead of calling `IO.monoMsNow` inside domain logic, and pass fixed values in tests.
- Tasks: wait for every task the test starts (`IO.wait`, `IO.waitAny`), and give each wait an upper bound the test enforces; a dropped task's exception is lost.
- Pure code needs no concurrency test; keep the concurrent shell thin and test the pure core.

## Test Doubles — Fakes over Mocks

Pass dependencies as a structure of operations (or a typeclass with a test instance) and give the test an in-memory implementation. Never swap a global `IO.Ref` to reach a branch.

```lean
/-- What the service needs from storage. -/
structure UserStore (m : Type → Type) where
  /-- Looks up a user's email. -/
  findEmail : UserId → m (Except StoreError String)

/-- The service under test. -/
def greeting {m : Type → Type} [Monad m] (store : UserStore m) (id : UserId) :
    m (Except StoreError String) := do
  return (← store.findEmail id).map (s!"Hello, {·}")

-- FooTest/Greeting.lean: an in-memory store over `Id`
def memStore (users : List (UserId × String)) : UserStore Id where
  findEmail id := pure <| match users.lookup id with
    | some e => .ok e
    | none => .error (.notFound id)

/-- info: Except.ok "Hello, a@example.com" -/
#guard_msgs in
#eval (greeting (memStore [(⟨"u1"⟩, "a@example.com")]) ⟨"u1"⟩ : Except StoreError String)

#guard (greeting (memStore []) ⟨"u2"⟩ : Except StoreError String) matches .error (.notFound _)
```

- Generic over the monad, the same code runs in `IO` in production and in `Id` (or `StateM`) in tests, without `IO` at all.
- Build test data through the checked constructors; never `⟨…, sorry⟩` to skip a proof field.

## Property-Based Tests (Plausible)

Plausible generates inputs, checks a decidable property, and shrinks a failing input.

```lean
import Plausible
open Plausible

inductive Shape where
  | circle (r : Nat)
  | rect (w h : Nat)
  deriving Repr, Arbitrary, Shrinkable

#test ∀ (xs : List Nat), xs.reverse.reverse = xs
#test ∀ (s : Shape), area s > 0        -- fails: s := Shape.rect 0 0
```

- A failing property is a build error: `Found a counter-example!` with the shrunk input (`(N shrinks)`); fix the code or the statement, then keep the counterexample as a `#guard` regression case.
- Custom types need `Repr`, `Shrinkable`, and `Arbitrary` (or `SampleableExt`): `deriving Repr, Arbitrary, Shrinkable` for inductives; a structure with a proof field needs a hand-written generator that builds valid values (the README of the Plausible package in `.lake/packages/plausible/` shows one).
- Configuration: `plausible (config := { numInst := 500, maxSize := 100, randomSeed := some 42 })`; fix the seed when a run must be reproducible.
- Properties worth testing: round trips (`parse (print x) = x`), agreement with a simple reference implementation, invariants preserved by every operation, only the documented error.
- Plausible is a dependency: add it only when the lakefile already requires it or Mathlib is present ([Dependencies Added](developer.md#dependencies-added)).

## Compile-Time Checks

Checks the elaborator or the kernel evaluates while the test library builds:

```lean
example : (parsePort "0").toOption.isNone = true := by native_decide   -- NO: adds an axiom
#guard (parsePort "0").toOption.isNone                                 -- yes: compiled evaluation
example : [1, 2, 3].reverse = [3, 2, 1] := by decide                   -- yes: the kernel reduces it

/-- error: Unknown identifier `nope` -/
#guard_msgs in
example : Nat := nope                                                  -- a negative test: this must not elaborate
```

- `decide` and `rfl` need definitions that reduce in the kernel; functions defined by well-founded recursion and most `String` functions do not (`Tactic 'decide' failed to reduce`). Use `#guard` for those, or `simp [f]` with the equation lemmas.
- A guarantee that rests on code *not* elaborating (a private declaration, a proof field that rejects a value, a missing instance) is tested with `#guard_msgs` around the failing command and the expected `error:` text.
- Exhaustive matching and termination are the elaborator's job, not a test's.

## Examples

`example` declarations and `#guard_msgs` blocks next to a definition are documentation that the build checks. Keep them short; the test library holds the full case list.

## End-to-End Tests

- CLI: build the executable, run it from the executable driver with `IO.Process.output`, and assert on exit code, stdout, and stderr; a `run (args : List String) : IO UInt32` function behind `main` makes most of it an in-process test.
- Server (`Std.Http`): start it on port `0` or a test port inside the driver, drive it with a client, and stop it at the end.
- Each test sets up its own state; no ordering between tests.

## Coverage

Lean ships no coverage tool: there is no line or branch coverage for compiled or interpreted Lean code. Substitutes:

- For each public function, a theorem or at least one test per match arm; check by reading the match arms against the test module.
- For proofs, `#print axioms` shows what a theorem rests on; a theorem without `sorryAx` covers its statement completely.
- For the executable, the live-tester's flows ([live-tester.md](live-tester.md)).

Never claim a coverage figure for Lean code.

## Benchmarks

No harness in core: time the built executable with `hyperfine`, or measure inside it with `IO.monoNanosNow` around the work and print the result to stderr ([performance.md](performance.md)). Benchmarks are executables of their own, never part of `lake test`.

## DRY in Tests

- Repeated cases → one list of `(input, expected)` pairs checked with `#guard (cases.all fun (i, e) => f i == e)`, or one `#test` property
- Repeated setup → a `def` in a shared `FooTest/Common.lean` module the test modules import
- One fake per dependency structure, one generator per domain type

## Redundancy Audit Commands

| Step | Command |
|------|---------|
| Enumerate the suite | `rg -n '^(#guard_msgs|#guard |#test |example|theorem)' FooTest/` (checks have no names; the file and line identify them) |
| Unit-test sweep scope | the touched module's test module plus test files that import it (`rg -l '^import Foo\.Parse' FooTest/`) |
| Per-module timing | `lake build FooTest` prints each module's build time (`Built FooTest.Parse (182ms)`); `set_option profiler true in` on a slow check |
| Coverage diff | none: compare the match arms and theorems a suspected duplicate exercises by reading them |
| Slow-test quarantine | move the slow checks to a separate test module built only by a nightly job (its own `lean_lib` or a `lake build FooTest.Slow` step); never comment them out |

Lean forms of the redundancy types: type-guaranteed tests re-check that a checked constructor's result is valid, or test derived instances; placeholders are `#guard true`, an `#eval` without `#guard_msgs` (it prints but checks nothing), an `example : True := trivial`; library tests check core behaviour (`List.reverse`, `String.splitOn`); parametric duplicates are several `#guard_msgs` blocks differing only in the input; a test case implied by a proved theorem with the same statement is overlap — keep the theorem; a `#test` property that subsumes enumerated `#guard` cases makes them redundant unless they pin regressions.

Report example:

```
FooTest/Port.lean
  L30 — `#guard_msgs` for parsePort "0" [exact duplicate]
    Same input and expected message as L12.
    Recommendation: drop.

  L40..L70 — five `#guard` lines for parsePort "1" … "5" [parametric duplicate]
    Differ only in the input value.
    Recommendation: one `#guard` over a list of cases.

FooTest/Codec.lean
  L18 — `#guard (decode (encode p)) == some p` for three fixed ports [subsumed]
    `Foo.decode_encode` (Foo/Codec.lean L54) proves it for all ports.
    Recommendation: drop; keep the theorem.
```

## Mutation Testing

No mutation tool exists for Lean. For a function the change touches whose correctness matters, mutate by hand in a scratch copy, never in the working tree: copy the package to `.local/mutants/<name>/` (without `.lake/`), change one operator, comparison, constant, or match arm in the function, run `lake build` and `lake test` there, and record whether a test or theorem breaks. A surviving mutant is a finding (file, line, the mutation, the missing check). A mutant that breaks a theorem's proof is killed; one that only breaks a `#guard_msgs` expectation is killed too. Delete the scratch copy after the run.

## Anti-patterns

- `plausible` left in a delivered proof (it closes the goal with `sorry`), or treated as evidence that a theorem holds
- `#eval` without `#guard_msgs` or `#guard` in the test library: it prints and checks nothing
- `native_decide` to make a test example pass; `decide` on a function that does not reduce, "fixed" by raising `maxRecDepth`
- An acceptance stub with a `sorry` body instead of `panic!`
- `#guard_msgs` expectations rewritten to match new output without reading the diff
- Tests that depend on file order inside a module or on a previous test's side effects; fixed paths under `/tmp`
- A global `IO.Ref` swapped to reach a branch instead of passing a fake
- Test data built with `⟨value, sorry⟩` to skip a proof field
- One test per constructor when the constructors share a match arm; tests of derived instances
- Real network calls in the test library
- A coverage number claimed for Lean code
