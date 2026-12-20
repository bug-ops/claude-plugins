# Lean — Debugging Rules

Applies to Lake packages built with the pinned toolchain. Reproduce with the toolchain of `lean-toolchain`, the lakefile's `leanOptions` (use `lake lean <file>` or `lake build`, never `lake env lean`, which drops them), and, in Mathlib mode, the dependency versions in `lake-manifest.json`. Most failures fall into two worlds: **elaboration** (the file does not build: types, instances, tactics, termination, timeouts) and **runtime** (the executable misbehaves: panics that continue with a default value, stack overflow, uncaught exceptions). In a `lean-verify` formal package, a failing gate is read from `check-gate.sh` output, never reinterpreted.

## Prevention Techniques — Lean Forms

- **Invariants in types**: a structure with a proof field or a subtype (`{n : Nat // 0 < n}`), `Fin n` indices, `Vector α n`; an invalid value cannot be constructed, so no code path has to handle one ([Type Safety Policy](toolchain.md#type-safety-policy)).
- **Typestate**: one type per state, or an inductive family indexed by the state (`Conn : State → Type`); `send` exists only for `Conn .open`, and the elaborator rejects the call on the wrong state.
- **Distinct ids**: single-field structures (`structure UserId where val : String`), so two ids cannot be swapped; an `abbrev` protects nothing.
- **Exhaustive inductives**: replace `Bool` flags and `String` modes with an inductive; a missing match arm is an elaboration error, as long as no wildcard arm swallows new constructors.
- **Totality**: total functions with `termination_by`; `partial def` only for the outermost `IO` loop.
- **Checked access**: `xs[i]` with a bound proof, `xs[i]?`, `getD`; no `!`-accessors in domain code — they hide out-of-range bugs behind a default value.
- **Typed errors**: `Except ε α` with an inductive `ε`; a caller cannot ignore a failure without matching it.
- **Checks as prevention**: `autoImplicit = false`, `linter.missingDocs`, `lake build --wfail`, the axiom audit, and a theorem for each property the code must keep ([Lakefile Baseline](init.md#lakefile-baseline)).

## Elaboration Errors

Fix the first error in a file first; later ones are often cascades (an unknown identifier makes every use of it fail). Reproduce with `lake lean <file>` or `lake build`, not only the editor: the language server may show a file against stale imports ([toolchain.md](toolchain.md#language-server)).

| Message | Cause | Fix direction |
|---------|-------|---------------|
| `Unknown identifier 'x'` / `Unknown constant 'Foo.bar'` | Typo, missing `import` or `open`, a name renamed in the pinned release, a `private` declaration from another module, a module-system declaration that is not `public` | `#check` the name; search with `exact?` or the language server's workspace symbols; never re-enable `autoImplicit` |
| `Unknown identifier 'α'` on a type variable in a signature | A type variable used without a binder (`autoImplicit` is off) | Add `{α : Type u}` (or `variable {α : Type u}`) |
| `Type mismatch` … `has type A but is expected to have type B` | Wrong argument, a missing coercion, or `Nat` vs `Int`/`UInt64` | Fix the producer's type; an explicit conversion (`n.toUInt64`, `(n : Int)`) only at the boundary |
| `… of sort 'Type 2' but is expected to have type Type of sort 'Type 1'` | Universe mismatch | Generalize with universe variables (`universe u`, `Type u`), or lower the structure's fields |
| `failed to synthesize instance of type class ToString Foo` | Missing instance, or an instance that needs another one that is missing | `deriving` it, write it, or import the module that has it; `set_option trace.Meta.synthInstance true in` shows the search |
| `fail to show termination for f` … `⊢ n + 1 < n` | Structural recursion not found and the decreasing goal is false or unproved | Fix the recursion; or `termination_by <measure>` and `decreasing_by` with a real proof — never `partial` or `decreasing_by sorry` to get past it |
| `Tactic 'rewrite' failed: motive is not type correct` | `rw` would rewrite a term other terms depend on (`v : Fin n` while rewriting `n`) | `subst`, `simp only [h]`, `cases h`, or rewrite earlier, before the dependent value exists |
| `Tactic 'decide' failed to reduce … to 'true' or 'false'` | A definition that does not reduce in the kernel (well-founded recursion, `String` functions, opaque or `partial` code) | `simp [f]`, `unfold f`, `f.eq_def`; for a test, `#guard` — never `native_decide` |
| `maximum recursion depth has been reached` | `decide` or `whnf` on a large term | A proof by `simp`, `omega`, or induction; not a higher `maxRecDepth` |
| `(deterministic) timeout at 'isDefEq', maximum number of heartbeats (200000) has been reached` | A tactic or unifier doing too much work: unfiltered `simp`, a looping simp lemma, deep typeclass search, unfolding a large definition | Find the slow step ([performance.md](performance.md)); `simp only`, an explicit instance or term; raise `maxHeartbeats` only with a reason comment on that declaration |
| `unsolved goals` | The tactic block ends with goals left | Read the goal state in the message; continue the proof — never `sorry` |
| ``cannot import non-`module` Foo from `module` `` | A `module` file importing a file without the `module` header | Convert the imported file to the module system, or import from a non-module file |
| `Aborting evaluation since the expression depends on the 'sorry' axiom` | `#eval` of code that uses `sorry` somewhere | Find the `sorry` (`#print axioms`); `#eval!` only to explore, never in a test |
| `❌️ Docstring on '#guard_msgs' does not match generated message` | The output changed | Read `-` (expected) and `+` (actual); fix the code, or the expectation only when the new output is correct |

Diagnostics: `set_option pp.all true in` (every implicit argument, universe, and instance — two "equal-looking" terms that differ show it), `pp.explicit` (implicit arguments only), `pp.proofs true` (proof terms instead of `⋯`), `set_option trace.Meta.synthInstance true in` (instance search), `set_option trace.Meta.Tactic.simp.rewrite true in` (each simp rewrite and the lemma used), `set_option trace.Elab.step true in` (elaboration steps), `set_option diagnostics true in` (unfolding counters). `#check`, `#print` (a definition and its attributes), `#print axioms`, and `#reduce` in a scratch file under `.local/`, run with `lake lean`.

## Runtime Debugging

Compiled Lean does not stop on a panic: it prints the message and a backtrace to stderr and **continues with the type's `default` value**, exit code unchanged. A wrong result after a `PANIC` line is the panic's consequence, not a second bug.

| Output | Cause | Fix direction |
|--------|-------|---------------|
| `PANIC at f Foo.Bar:12:39: <message>` + `backtrace:` | `panic!`, `unreachable!`, or a failed `assert!` in `f` at that position | The panic names the declaration and source position; fix the caller's precondition, or replace the partial operation with a checked one |
| `Error: index out of bounds` + `backtrace:` | `xs[i]!` with `i ≥ xs.size` | `xs[i]?` or a bound proof; check the length at the boundary |
| `uncaught exception: <message>` (exit 1) | An `IO` error nobody caught reached `main` | Catch at the edge, print a user-facing message, return a non-zero code |
| `Stack overflow detected. Aborting.` (exit 134) | Deep non-tail recursion on large input | Accumulator or loop; bound recursion depth on untrusted input |
| Silent wrong value, no message | `get!`/`head!`/`getD` defaults, `Nat` subtraction truncating at 0, `n / 0 = 0`, `UInt` wrap-around | Typed results; a theorem for the arithmetic invariant |

- `LEAN_ABORT_ON_PANIC=1` makes the first panic abort the process (exit 134): use it in every reproduction, so the run stops at the cause instead of continuing on a default value.
- `dbg_trace s!"x = {x}"; body` (term), `dbgTraceVal v`, and `IO.eprintln` print while the program runs; `dbgTraceIfShared` reports a copy forced by sharing. Remove them before handing off.
- Errors carry the story: a typed error inductive names the failing case; a `String` error does not — convert it when you meet it.

## Interactive Debugging

**Proof goals**: read the goal from the error message of the failing tactic, or, when the toolchain bundles `lean-beam`, query it at any position ([toolchain.md](toolchain.md#language-server)):

```bash
lake env lean-beam --root . serve &                                # once per session, in the background
lake env lean-beam --root . goals before Foo/Proofs.lean 41 4      # 0-based line and column: hypotheses and target as JSON
lake env lean-beam --root . sync Foo/Proofs.lean --diagnostics all # all diagnostics of the file
```

`trace_state` inside a tactic block prints the goals at that point into the messages of `lake lean`.

**Executables**: lldb (macOS) or gdb (Linux) on a debug build.

```bash
# lakefile.toml, for the session only: buildType = "debug"   (-O0 -g for the generated C)
lake build <exe>
lldb -- .lake/build/bin/<exe> <args>
(lldb) breakpoint set -n lean_panic_fn_borrowed   # stop where a panic is raised
(lldb) run
(lldb) bt
```

- Frames are C functions generated from Lean (`lp_<pkg>_<name>`); `.lake/build/ir/<Module>.c` is the source the debugger steps through, not the `.lean` file.
- A `buildType = "debug"` lakefile change is local to the session; revert it before handing off.
- A debugger changes timing; confirm concurrency findings with logs.

## Concurrency Debugging

- A task whose result nobody waits for loses its exception silently: wait for every task (`IO.wait`) and inspect `Except` results of `IO.asTask`.
- A program that hangs: sample it (`sample <pid>` on macOS, `gdb -p <pid> -batch -ex 'thread apply all bt'` on Linux) and look for threads blocked in a mutex or in `IO.wait`.
- Shared state behind `Std.Mutex`: a lock taken twice on one path deadlocks; keep critical sections small and never call back into user code while holding one.
- Lean's pure code is free of data races; races come from `IO.Ref`, `ST.Ref`, and FFI state touched by several tasks.

## Structured Logging

Use the project's logging setup; core Lean has none beyond `IO.println`/`IO.eprintln`. Log to stderr, keep stdout for the program's output, and switch verbosity with a flag or environment variable read once in `main`. Never leave `dbg_trace` or `dbgTraceVal` in delivered code.

## Memory Debugging

- Peak memory: `/usr/bin/time -l` (macOS) or `-v` (Linux) on the release build.
- Growth: reference counting frees objects as soon as they are unreachable, so growth means something still holds them — a global `IO.Ref` cache, a list accumulated in a loop, a `Thunk` that captured a large value.
- Unexpected copies (memory and time): `dbgTraceIfShared` at the update site; `set_option trace.compiler.ir.result true in` shows `inc`/`dec` around it ([performance.md](performance.md)).
- FFI memory (`@[extern]` C code) is outside Lean's reference counting: check it with the platform's sanitizers on the C side.

## Build and Dependency Resolution

| Error | Cause | Fix direction |
|-------|-------|---------------|
| `failed to read file '.lake/…/Foo.olean', incompatible header` | Oleans built by another Lean release (toolchain changed, or a `.lake` copied from elsewhere) | `lake build` with the pinned toolchain rebuilds them; `lake clean` if traces are inconsistent (Mathlib mode: `lake exe cache get` again) |
| `unknown module prefix 'Foo'` … `No directory 'Foo' or file 'Foo.olean' in the search path` | The module is not built, the import is misspelled, or the package that provides it is not required | `lake build` first; check the `import` and the `[[require]]`; never `lake env lean` to check a file |
| `missing manifest; use 'lake update' to generate one` | `lake-manifest.json` not committed or deleted | Restore it from git; run `lake update` only as a deliberate dependency change |
| `<pkg>: package directory not found` / dependency checkout missing | `.lake/packages` incomplete | `lake build` re-fetches from the manifest; do not hand-edit `.lake/packages` |
| `there are out of date oleans; run 'lake build' or fetch them from a cache first` | Mathlib cache step skipped or stale | `lake exe cache get`, then `lake build` |
| Mathlib builds from source for hours | Cache not fetched, or the toolchain differs from Mathlib's | `lake exe cache get`; `lean-toolchain` must equal Mathlib's at the pinned `rev` |
| A dependency fails to build after `lake update` | Its toolchain differs from the root's (all packages build with the root's `lean-toolchain`) | Pin the dependency's `rev` to the tag matching the project's toolchain; never change the toolchain inside a feature task |
| `could not acquire an exclusive configuration lock` | Another Lake process (the language server, a second build) holds the lock | Wait for it to finish; do not delete the lock while it runs |
| Works in the editor, fails in `lake build` (or the reverse) | The server elaborated against stale imports, or the editor used other options | Trust `lake build`; reopen the file or restart the server |

Diagnosis: `elan show` (active toolchain), `cat lean-toolchain lake-manifest.json`, `lake build -v` (every command Lake runs), `lake build --rehash` (recompute traces), `lake clean` (last resort).

## CI-Only Failures

Usual environment differences: a different toolchain (the CI action reads `lean-toolchain`; a stale local `.lake` built with another one passes locally), a Mathlib cache that CI fetched but you did not (or the reverse), `--wfail` or `lake lint` in CI but not locally, CI-only `axiom-audit`, `lake-check`, or `leanchecker` steps finding `sorryAx` or a non-standard axiom, `lake test` run in CI against an executable that is not built first, Linux vs macOS differences in `@[extern]` C code and `extern_lib` builds, case-sensitive file systems (module names must match file names exactly), `LEAN_NUM_THREADS` and memory limits on CI runners making heavy proofs time out, and a `.lake` cache restored from another commit hiding a rebuild error (`lake build --rehash`).

## Anti-patterns

- `sorry`, `admit`, `native_decide`, or `decreasing_by sorry` added "to debug later"
- Raising `maxHeartbeats` or `maxRecDepth` instead of finding the slow step
- Judging a file with `lake env lean` (drops the lakefile options) or with the editor alone
- Reading a wrong result as the bug when a `PANIC` line came before it; reproducing without `LEAN_ABORT_ON_PANIC=1`
- `partial def` or a `!`-accessor introduced as the "fix" for a termination or bounds error
- `dbg_trace` left in delivered code
- Deleting `lake-manifest.json` or `.lake/packages` to make a dependency problem go away; changing `lean-toolchain` to match a dependency
- Debugging a release build in lldb, or timing a debug build
