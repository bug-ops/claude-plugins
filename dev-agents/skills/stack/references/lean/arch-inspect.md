# Lean — Architecture Inspection Rules

Language checklist for the `arch-inspect` protocol. Section numbers match the protocol's focus areas. Lean's escape hatches — `sorry`, `axiom`, `native_decide`, `partial`, `unsafe`, `implemented_by`/`@[extern]`, `!`-accessors and `panic!`, `autoImplicit`, loosened linters and heartbeat limits — are where the kernel stops protecting the domain; audit them first ([Type Safety Policy](toolchain.md#type-safety-policy)). In a formal package (`trace.yaml` next to the lakefile) the `lean-verify` gate is the authority on what is stated and proved; audit the Lean around it, and report a gate failure instead of re-judging it.

## Evidence Commands

Read-only still allows running the toolchain: `lake build` writes only under the ignored `.lake/`, and check files go under `.local/`. Never run `lake shake --fix`, `lake update`, or `lake lint --record-exceptions` (all three edit tracked files), and never write a lakefile option to run an audit — `--linters` on the command line overrides options for the lint build only. In Mathlib mode run `lake exe cache get` first only when the cache is missing; it writes under `.lake/` too.

| Evidence | Command |
|----------|---------|
| Effective options and drivers | `[leanOptions]` and `lintDriver`/`testDriver`/`builtinLint` in the lakefile; `lake check-lint`, `lake check-test`; `rg -n 'set_option' --glob '*.lean' .` for file-level overrides |
| Build warnings (`sorry`, linters, deprecations) | toolchain.md **Build** (`lake build --wfail`); for a full count without stopping at the first failing module: `lake build 2>&1 \| grep -c '^warning'` |
| Builtin lints, all enabled | `lake lint --builtin-only --linters=.all <Module>...` (positional modules; the default roots are the default targets, so an executable-only default lints `Main` alone) |
| Environment lints (Batteries/Mathlib) | toolchain.md **Lint** (`lake lint` with `batteries/runLinter`): `docBlame`, `simpNF`, `unusedArguments`, ... |
| Axioms of every theorem | the `.local/Axioms.lean` check below, run with `lake lean` |
| Escape hatches | the `rg` command below the table |
| Public API snapshot | the `.local/Api.lean` check below; diff it against the same output at the last tag, built in a temporary clone outside the repository |
| Import graph and module size | `rg -n '^(public )?import ' --glob '*.lean' .`; `wc -l $(rg --files -g '*.lean' <Lib>/) \| sort -n \| tail`; unused imports: `lake shake` (module-system packages only, after a full `lake build`) |
| Complexity | long declarations and proofs by line count; `set_option maxHeartbeats`/`maxRecDepth` raises (the `rg` below); Mathlib mode: `#count_heartbeats in <decl>` in a check file, `linter.longDeclaration` |
| Duplication | no tool: compare lemma statements with the language server's workspace symbols and `exact?` (a lemma that `exact?` finds in the library duplicates it) |
| Dead code | no tool: find references on public declarations with the language server; theorems no proof and no requirement cites |
| Dependency hygiene | `jq -r '.packages[] \| "\(.name) \(.rev) \(.inputRev // "-")"' lake-manifest.json`; `inputRev` on a branch (`main`, `master`) is a moving pin |
| Doc coverage | `lake lint --builtin-only --lint-only .missingDocs <Module>...` (count the warnings) |

```bash
# sorry, axioms, compiler trust, opacity, panics, loosened checks, suppressions — outside the test library
rg -n --glob '*.lean' --glob '!<Lib>Test/**' -e '\bsorry\b|\badmit\b|^\s*(private |protected )?axiom\s|native_decide|implemented_by|@\[extern|\bunsafe\b|\bpartial def\b' \
  -e '\]!|\bget!|\bhead!|\btoNat!|panic!' \
  -e 'set_option (autoImplicit|relaxedAutoImplicit|maxHeartbeats|maxRecDepth|synthInstance\.maxHeartbeats|debug\.skipKernelTC|linter\.)' -e '@\[nolint' .
```

```lean
-- .local/Axioms.lean — every theorem of the package whose axioms go beyond the standard three
import Lean
import <Lib>
open Lean Elab Command in
#eval show CommandElabM Unit from do
  let env ← getEnv
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for (mod, data) in env.header.moduleNames.zip env.header.moduleData do
    unless (`<Lib>).isPrefixOf mod do continue
    for n in data.constNames do
      if let some (.thmInfo _) := env.find? n then
        let bad := (← liftCoreM (collectAxioms n)).filter (!allowed.contains ·)
        unless bad.isEmpty do logWarning m!"{n}: {bad}"
```

```lean
-- .local/Api.lean — public declarations with their types; run with `lake lean .local/Api.lean | sort`
import Lean
import <Lib>
open Lean Elab Command in
#eval show CommandElabM Unit from do
  let env ← getEnv
  for (mod, data) in env.header.moduleNames.zip env.header.moduleData do
    unless (`<Lib>).isPrefixOf mod do continue
    for n in data.constNames do
      unless n.isInternal || isPrivateName n do
        if let some ci := env.find? n then
          IO.println s!"{mod} {n} : {← liftCoreM (Meta.MetaM.run' (Meta.ppExpr ci.type))}"
```

## Every-Cycle Specifics

- **Modern APIs** — there is no knowledge skill; the pinned toolchain is the reference. Look for what it offers that the code works around: `grind` and `omega` for hand-rolled arithmetic proofs, `Vector α n` for hand-rolled sized lists, `Std.HashMap` for association lists on hot paths, `Std.Async` for hand-managed task lists, checked indexing (`for h : i in [:xs.size]`) for `!`-accessors, `deriving` for hand-written instances, deprecation warnings in the build log for renamed library declarations. Cite the API and file/line.
- **Version policy** — `lean-toolchain` names an exact release (not `stable`), CI installs the same one, and every dependency `rev` is the tag made for it ([Project Facts](toolchain.md#project-facts)). A toolchain far behind the current release is a finding (deprecations pile up into one expensive bump); in Mathlib mode the Mathlib tag must match the toolchain.

## 1. Type Safety

- **Proof holes** — `sorry`, `admit`, `axiom`, `decreasing_by sorry`, and `native_decide` outside an allowed list; the axiom check above makes them visible through every theorem that depends on them. Each one in a delivered declaration is P1; one in a theorem that states a requirement is P0 territory for the project's guarantees.
- **Implicit binders** — `set_option autoImplicit true` (file-level or `in`), or a lakefile without `autoImplicit = false` and `relaxedAutoImplicit = false`: a typo in a signature silently becomes a universally quantified variable ([Lakefile Baseline](init.md#lakefile-baseline)).
- **Primitive-typed domains** — `String` and `Nat` ids and amounts, `abbrev UserId := String` (it unfolds and mixes with any `String`). A one-field structure makes the elaborator reject a mix-up; when the value has an invariant, a private constructor or a proof field makes it the only way in:

```lean
/-- A user id of the form `usr_` followed by twelve characters. -/
structure UserId where
  private mk ::
  /-- The raw id. -/
  raw : String
  deriving DecidableEq, Hashable, Repr

/-- Parses `raw`; the only way to obtain a `UserId`. -/
def UserId.parse (raw : String) : Option UserId :=
  if raw.startsWith "usr_" && raw.length == 16 then some ⟨raw⟩ else none
```

- **Panicking accessors** — `xs[i]!`, `get!`, `head!`, `toNat!`, `panic!` in domain code: compiled code continues with `default` after printing, so a bad index becomes a wrong value. Replace with a bound proof, `?`-accessors, or pattern matching.
- **Wildcard arms and open inductives** — `| _ =>` arms that absorb constructors added later; catch-all constructors (`other : String → T`) that let unknown data through every match.
- **Optional-field bags instead of inductives** — a structure with `loading : Bool`, `data : Option α`, `err : Option String` allows states that cannot exist; an `inductive` with one constructor per state encodes only the valid ones.
- **Post-construction validation** — `isValid` functions on built values, re-checks of bounds a `Fin` or proof field already guarantees; parse at the boundary into a type that is valid by construction.
- **Typestate** — repeated runtime state checks (`if !conn.isOpen then throw ...`) → index the type by its state so the invalid call does not elaborate.
- **`partial`, `unsafe`, `implemented_by`, `@[extern]`** — in domain code at all; elsewhere each carries the invariant comment ([Markers](toolchain.md#markers-and-comment-syntax)) and a test against the reference definition. Absence is P1. A `partial def` that theorems are supposed to be about is P1: nothing about it can be proved.
- **Lawless instances** — hand-written `BEq`/`Hashable` used as map keys without `LawfulBEq`/`LawfulHashable`; `deriving DecidableEq, BEq, Hashable` (loses `LawfulBEq`); several global instances of one class for one type.

## 2. Modularity

- **Encapsulation** — invariant-bearing structures with public constructors; helper definitions that should be `private`; on a module-system package, `@[expose]` on bodies no importer needs to unfold, or `public` on everything.
- **Dependency direction** — domain modules importing `IO` edges, FFI bindings, or `Lean` (the compiler API) without needing them; theorems mixed into executable modules. Read the import graph.
- **Module granularity** — files far over the project's limit (Mathlib's `linter.style.longFile` default is 1500 lines), a `Basic.lean` that everything imports and that holds unrelated definitions, namespaces that do not match module paths so readers cannot find a declaration from its name.
- **Heavy imports** — `import Mathlib` (or another whole-library import) in a library module: every importer pays for the full library on every build. Import the modules that define what is used.
- **Library root hygiene** — a root module that defines things instead of only importing its submodules; modules not reachable from the root, which `lake build` of the library never checks.
- **Package layout** — several Lake packages with diverging toolchain pins or dependency tags; path dependencies on directories outside the repository; an executable that holds domain logic instead of wiring.

## 3. Testability

- **No test driver** — `lake check-test` fails: behaviour is checked only by hand. `#guard_msgs`/`#guard` checks in a test library make expectations part of the build.
- **`#eval` instead of checks** — `#eval` lines in library files print values nobody compares; move them into `#guard_msgs` tests or `example`s with `decide`/`rfl`.
- **Effects in pure code** — `IO` threaded through functions that only compute, `initialize` refs used as configuration, `IO.monoMsNow` or `IO.rand` inside domain logic: pass the time, randomness, or settings as arguments.
- **Opaque definitions** — `partial def`, `opaque`, or `implemented_by` on functions the tests and theorems need to reason about; unexposed bodies on a module-system package where tests must compute by `decide`.
- **Exit paths** — `IO.Process.exit` below `main` skips the caller's cleanup and cannot be tested.

## 4. Readability

- **Naming** — off-convention names ([API Naming](architect.md#api-naming)): `snake_case` definitions, `lowerCamelCase` theorems, theorem names that do not describe the statement (`lemma1`, `helper_thm`), primed names (`foo'`) in public API, declarations outside the namespace of the type they act on (no dot notation).
- **Names that lie** — `get` that does `IO`, a `?`-suffixed function that panics, a `!`-suffixed one that returns `Option`, a theorem whose name claims more than its statement.
- **Proof readability** — long `simp` chains without `simp only` lists, deeply nested `cases` without `with` labels, unstructured proofs without `·` focus dots, `show` and `change` used to guess goals; Mathlib mode reports many of them (`linter.style.*`, `linter.flexible`).
- **Long parameter lists** — more than three or four explicit arguments, or several of the same type → a structure argument; explicit arguments that could be implicit because a later argument's type determines them.
- **Complexity evidence** — declaration length, proofs that need a `maxHeartbeats` raise, `#count_heartbeats` (Mathlib mode).
- **Comment quality** — doc comments that restate the name, commented-out proofs, `TODO` without an issue reference, `-- sorry for now` notes.

## 5. DRY

- **Duplicated lemmas** — local lemmas that restate a core, Batteries, or Mathlib lemma under another name; `exact?` finds the library version.
- **Repeated proof steps** — the same tactic sequence in many proofs → a lemma (often `@[simp]`), or a stable documented macro.
- **Parallel types** — a wire structure, a domain structure, and a model with the same shape, mapped field by field in several places → one checked constructor at the boundary.
- **Copy-pasted definitions over types** — the same function for `Nat` and `Int`, or for `List` and `Array` → one definition over a typeclass, or a conversion at the boundary.
- **Repeated hypotheses** — the same hypotheses on many theorems → `variable` in a `section` (`linter.unusedSectionVars` keeps them honest).
- **Debt markers** — besides `TODO`/`FIXME`, clusters of `sorry`, `set_option ... in`, `@[nolint]`, and `!`-accessors in one module mark sustained neglect.

## 6. Async Concurrency

- **Tasks without an owner** — `IO.asTask` results nobody waits for: the task's `Except` error is lost; `Task.spawn` results never forced. A lost failure on a request or job path is P1.
- **Unbounded fan-out** — one task per input item; no limit on concurrent `IO.asTask`/`Async` work.
- **Cancellation** — `IO.cancel` only requests it: long loops in tasks that never poll `IO.checkCanceled`, `ContextAsync` contexts that are created but not checked.
- **Shared memory** — global `initialize` refs or `IO.Ref`s written from several tasks without `Std.Mutex`; check-then-act across two `modify` calls.
- **Blocking in async code** — blocking `IO` (`IO.sleep`, synchronous file or process I/O) inside `Std.Async` code paths that should use its timers and async I/O.
- **Shutdown** — servers (`Std.Http`, `Std.Async` TCP) without a stop path; `IO.Process.exit` called while tasks still hold resources.

## 7. Error-Handling Design

- **Stringly errors** — `Except String α` and `IO.userError` in domain code; callers cannot tell failures apart. An inductive error type per module boundary, translated at the boundary.
- **Panics as error handling** — `panic!` or `!`-accessors on input; `Option.get!` after a check the compiler cannot see (pass the proof instead).
- **Lost failures** — `try ... catch _ => pure ()` around effects whose failure matters; `Except` results discarded with `let _ := ...`; task errors never read.
- **Lost context** — errors rethrown without the operation that failed; `toString` of a nested error as the only information.
- **Exit codes** — `main : IO Unit` that prints an error and exits `0`; uncaught exceptions as the error path (`uncaught exception: ...`).
- **Leaked dependency errors** — a dependency's error type in a public signature pins its representation into the API; translate it at the boundary.

## 8. API Stability

- **Public surface** — every non-`private` declaration (on a module-system package: every `public` one), every exposed body, every global instance, and every `@[simp]` attribute is API; the API snapshot above lists it.
- **Inductives that will grow** — consumers that match exhaustively break on a new constructor; document which inductives are open, or add constructors only in a breaking release.
- **Theorem statements and names** — a restated or renamed public theorem breaks every proof that cites it; a changed `@[simp]` set changes downstream proofs silently.
- **Unfolding dependencies** — consumers that prove by `rfl` or `unfold` on bodies the library did not mean to expose; characterising lemmas missing, so the body cannot change.
- **Structures** — new fields without defaults break every `{ ... }` and `⟨...⟩` construction downstream; reordered fields break anonymous constructors.
- **Deprecation** — public names removed without a release that carried `@[deprecated newName (since := ...)]`.
- **Toolchain as API** — a `lean-toolchain` bump in a minor release forces every consumer onto the new Lean; it belongs in its own release with a tag per toolchain.
- **API report** — no snapshot diff in the release process means surface changes go unreviewed; run the API snapshot against the last tag during the audit and report the result.

## 9. Observability

- **Program output** — `IO.println` used for diagnostics mixed into a program's stdout; errors not on stderr (`IO.eprintln`); no verbosity flag, so debugging means editing code.
- **Debug leftovers** — `dbg_trace`, `dbgTrace`, `dbgTraceIfShared`, `#eval` and `#print` commands left in library files (they run on every build), `set_option trace.* true` committed.
- **Swallowed errors** — `catch _ => pure ()`, `getD` defaults that hide a failure, panics with messages nobody sees because the program continued.
- **Servers** — `Std.Http` or TCP servers without request logging or a health signal; secrets formatted into log lines through a derived `Repr`/`ToString` of a credential structure (write a redacting instance).

## 10. Lint and Manifest Hygiene

- **Lakefile options** — compare with the baseline ([init.md](init.md#lakefile-baseline)): `autoImplicit`/`relaxedAutoImplicit` not off, `linter.missingDocs` missing, no `testDriver`, no `lintDriver` and no `builtinLint`, Mathlib mode without `weak.linter.mathlibStandardSet`.
- **Gates outside CI** — no `--wfail` in the CI build (`build-args`), `lake test` or `lake lint` missing or `continue-on-error`, no axiom audit (`axiom-audit` or `lake-check` in lean-action), lean-action pinned to a tag instead of a commit SHA.
- **Blanket suppressions** — `set_option linter.all false`, file-level `set_option linter.<name> false`, linters disabled in `leanOptions`, `@[nolint]` without a reason, `maxHeartbeats 0`; sources edited by `lake lint --record-exceptions` (bursts of `set_option ... false in` without reasons). Count them per module.
- **Manifest hygiene** — `lake-manifest.json` missing or not committed; `inputRev` on a moving branch; dependency tags for another toolchain; `lakefile.lean` where the declarative `lakefile.toml` would do (configuration that runs code); `lean-toolchain` set to `stable` or `nightly`.
- **Imports** — unused imports (`lake shake` on a module-system package), whole-library imports in library modules.
- **Doc warnings** — public declarations without doc comments, files without a module doc (`/-! ... -/`), docs that name declarations that no longer exist; count them per module.

## Filing

- Before/After blocks use ` ```lean `.
- P1 patterns in this profile: `sorry`, `axiom`, or `native_decide` behind a theorem that states a requirement or a delivered definition; `autoImplicit` on for theorem statements; a `!`-accessor or `panic!` reachable from input in a program; a `partial def` that theorems are claimed to cover; `implemented_by` or `@[extern]` without a test against the reference definition; lawless `BEq`/`Hashable` used as map keys; a lost task error on a request or job path; a wildcard arm over an inductive where a missed constructor corrupts data.
- False positives: `sorry` in a formal package's `Proofs/` at a tracked L1 target (the `lean-verify` gate allows it); `partial def main`-style outermost `IO` loops with their reason comment; `!`-accessors in tests, scripts, and `#eval` checks; `native_decide` on the allowed list a project documents; `@[extern]` in a module whose purpose is the binding; `Classical.choice` in the axioms of a classical development (it is one of the standard three); `set_option ... in` with a reason comment on one declaration.
