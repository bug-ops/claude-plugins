# Lean — Performance Rules

Lean has two performance problems that share nothing but the toolchain: **elaboration performance** — how long `lake build` takes to elaborate definitions and check proofs (slow `simp`, typeclass search, `decide`, heartbeat timeouts) — and **runtime performance** of the compiled executables. Identify which one the task is about before measuring. Measure with the pinned toolchain (`lean-toolchain`), the lakefile's `buildType` (default `release`: `-O3 -DNDEBUG` for the generated C), and, in Mathlib mode, a build whose dependencies came from `lake exe cache get`. Measure before changing anything.

## Profiling Tools

**Elaboration** (per declaration, while building):

```lean
set_option profiler true in                 -- per-phase times for this declaration
set_option profiler.threshold 10 in         -- report steps above 10 ms (default 100)
theorem slow_one : ... := by ...

set_option trace.profiler true in           -- a tree of timed elaboration steps (threshold: trace.profiler.threshold, default 10 ms)
theorem slow_two : ... := by ...
```

- `profiler` prints the slow steps (`tactic execution of Lean.Parser.Tactic.decide took 1.1ms`) and a "cumulative profiling times" table (elaboration, tactic execution, type checking, typeclass inference, …) — the row that dominates names the problem.
- `trace.profiler` shows where inside the declaration the time goes, down to `Meta.whnf` and `Meta.synthInstance` steps.
- `lake build` prints each module's build time (`Built Foo.Parse (182ms)`); sort the slowest modules first.
- Heartbeats are the deterministic measure (elaboration work, independent of the machine): Mathlib's `#count_heartbeats in` before a declaration prints `Used N heartbeats, which is less than the current maximum of 200000.` (units of 1000, like `maxHeartbeats`). In core mode compare `set_option maxHeartbeats <n> in` budgets: the smallest that passes is the cost.
- `set_option diagnostics true in` lists the declarations unfolded most often by `whnf`, `isDefEq`, and the kernel; a counter in the thousands is the loop to break.

**Runtime** (the compiled executable):

```bash
lake build <exe>                                                    # release build, as shipped
lake samply <exe> --no-serve -o .local/profile.json.gz -- -- <args> # CPU profile with demangled Lean names (needs samply)
hyperfine --warmup 3 '.lake/build/bin/<exe> <args>'                 # end-to-end wall time, start-up included
/usr/bin/time -l .lake/build/bin/<exe> <args>                       # peak memory (macOS; -v on Linux)
```

- `lake samply` builds the executable, records with samply, demangles Lean names, and writes a Firefox Profiler file; open it at `profiler.firefox.com/from-file/`. Arguments: `--` then samply's flags, an inner `--` then the program's arguments. Without `samply` on `PATH`, report the profile as unavailable; never install tools.
- Profile with production-sized input, on the target platform; a debug build (`buildType = "debug"`: `-O0 -g`) is for the debugger, not for numbers.

## Measuring in Code

```lean
let t0 ← IO.monoNanosNow
let r ← work input
let t1 ← IO.monoNanosNow
IO.eprintln s!"work: {(t1 - t0) / 1000000} ms"
```

`IO.monoNanosNow` and `IO.monoMsNow` are monotonic; print timings to stderr so they do not mix with the program's output, and remove them before handing off.

## Benchmarking

Core Lean has no benchmark harness. A benchmark is an executable of its own (`[[lean_exe]] name = "bench"`), never part of `lake test`:

- Use realistic inputs read from a file or generated with a fixed seed; consume the result (print a checksum) so the work cannot be dropped as dead code.
- Repeat and compare with `hyperfine --warmup 3 --runs 20 '.lake/build/bin/bench <args>'` on the base commit and on the change; never compare two single runs.
- Elaboration benchmarks: compare heartbeats (deterministic) rather than seconds.

## Lean Execution Model

- **Reference counting, not tracing GC**: objects are freed when their count drops to zero. An object whose count is 1 is updated **in place** by `Array.set!`, `Array.push`, `Array.modify`, `String.push`, and the `HashMap` operations; a shared one is copied first. Keep a hot array linear — no second reference held across the update (`let old := xs` before `xs.push x` forces a copy). `dbgTraceIfShared "msg" xs` prints `shared RC msg` at run time when `xs` is shared at that point.
- **Borrowed vs owned parameters**: the compiler infers borrowing (`@&` in the IR); a function that stores or returns its argument takes ownership, which can force a copy at the caller.
- **`Nat` and `Int`**: small values are unboxed scalars, large ones are GMP big integers; arithmetic still checks for overflow on every operation. For machine-word work use `UInt64`, `UInt32`, `USize` (array indices) — a counting loop on `UInt64` ran about 3.5 times faster than the same loop on `Nat` in a measurement on Lean 4.37. Do not change a type the proofs reason about without moving the proofs too ([Anti-patterns](developer.md#anti-patterns)).
- **`List` vs `Array`**: `List` is a linked list (a pointer chase and an allocation per element); `Array` is contiguous with in-place updates. Use `Array` for data built and read in hot code; `List` where proofs need induction.
- **Recursion**: tail calls compile to loops; non-tail recursion uses the C stack and fails on deep input with `Stack overflow detected. Aborting.` Rewrite hot recursive functions with an accumulator, or as `for`/`while` in `Id.run do`.
- **Closures and typeclass dictionaries**: a higher-order function or an instance argument costs an indirect call unless it is specialized. `@[specialize]` on a function taking a function or instance argument generates a copy per call site argument; `@[inline]` inlines small wrappers; `@[noinline]` keeps a cold path out of the hot one.
- **`partial` and `implemented_by`**: a `partial def` compiles like any function; `implemented_by` swaps in a faster implementation for compiled code only, and the proofs keep talking about the reference definition — it needs a test that compares both ([Type Safety Policy](toolchain.md#type-safety-policy)).
- **Thunks and tasks**: `Thunk` delays and caches a value; `Task.spawn` and `IO.asTask` run work on the thread pool. A task per element of user-sized input costs more than it saves.

## Machine-Code Analysis

Lean compiles to C, then `clang` (bundled with the toolchain) compiles the C:

```lean
set_option trace.compiler.ir.result true in   -- the IR of this definition: boxing, inc/dec, borrowed (@&) parameters
def sumArr (xs : Array Nat) : Nat := xs.foldl (· + ·) 0
```

```bash
lake build Foo.Parse:c                               # writes .lake/build/ir/Foo/Parse.c
rg -n 'lean_inc|lean_dec|lean_box|lean_alloc' .lake/build/ir/Foo/Parse.c   # refcount and allocation traffic in the hot function
lake build -v <exe> 2>&1 | rg 'bin/clang'            # the exact C compiler flags (-O3 -DNDEBUG by default)
objdump -d --no-show-raw-insn .lake/build/bin/<exe> | less        # or: otool -tV (macOS)
```

- The IR shows what the hot loop does per iteration: `inc`/`dec` (reference count traffic), `box`/`unbox` (scalars wrapped in objects), allocations, and calls that were not specialized. Fewer of each is the goal; confirm with a profile, not by reading alone.
- Generated C names carry the package prefix and the Lean name (`lp_<pkg>_parsePort`); the samply profile shows demangled names.
- Vectorization depends on clang seeing a simple loop over unboxed data (`ByteArray`, `FloatArray`; an `Array UInt64` stores each element as a boxed object); a hot numeric kernel that needs SIMD goes into C through `@[extern]` with a Lean reference implementation and a test comparing both.

## Memory Optimization

- Preallocate: `Array.mkEmpty n` (capacity) or `Array.replicate n default` when the size is known.
- Build strings with `String.push`/`String.append` on a uniquely referenced string, or collect parts and `String.intercalate` once; never `s := s ++ part` while another reference to `s` lives.
- `ByteArray` and `FloatArray` store unboxed data; an `Array UInt8` boxes nothing small but still holds an object pointer per element.
- Keep large structures linear in loops: pass them through and return them (`StateM`, `for … do` with `let mut`) instead of keeping a copy for later.
- Bound every cache (`Std.HashMap` keyed by a structure with lawful `BEq`/`Hashable`) by size.
- Peak memory of a run: `/usr/bin/time -l` (macOS) or `-v` (Linux).

## Elaboration Performance

- **`simp`**: an unfiltered `simp` searches the whole simp set; `simp only [...]` (from `simp?`) is faster and stable. A looping or expensive `@[simp]` lemma slows every `simp` in every importer — check `set_option trace.Meta.Tactic.simp.rewrite true in` for lemmas that fire far more than expected.
- **Typeclass synthesis**: `set_option trace.Meta.synthInstance true in` shows the search; a deep or repeated search means a missing direct instance, an instance diamond, or a too-general instance. `maxSynthPendingDepth` (default 1, Mathlib sets 3) bounds nested pending problems; raising it hides the problem.
- **`decide` and kernel reduction**: `decide` on a large proposition hits `maximum recursion depth has been reached` or a heartbeat timeout; prove with `simp`, `omega`, or `bv_decide` instead, never by raising `maxRecDepth` (default 512) or `maxHeartbeats` (default 200000) without a recorded reason ([Markers](toolchain.md#markers-and-comment-syntax)).
- **Definitional unfolding**: `rfl` or `exact` proofs that force the kernel to unfold large definitions are slow; state and use equation lemmas (`f.eq_def`) or make the definition `@[irreducible]` where callers should not unfold it.
- **Imports**: every imported module is loaded into every importer's environment; `import Mathlib` in a library makes every file that imports it slow to start. Import the narrowest modules; on a module-system package `lake shake` (after a full `lake build`) reports unused imports.
- **`precompileModules = true`** compiles each module to a shared library that importers load, which speeds up metaprograms and `#eval` in importers (and lets the interpreter run `@[extern]` functions); it does not change the speed of the executables and costs build time.

## Build Speed and Binary Size

```bash
lake build 2>&1 | rg 'Built .*\([0-9.]+s\)'          # modules that took seconds (Lake prints ms below 1 s)
lake exe cache get                                   # Mathlib mode: never rebuild Mathlib locally
du -sh .lake/build .lake/packages                    # build output and dependency size
ls -la .lake/build/bin/<exe>                         # executable size
```

- Builds are incremental per module; `lake build --rehash` re-hashes inputs when traces are suspect, `lake clean` is the last resort (and in Mathlib mode re-fetch the cache afterwards).
- A deep import chain serializes the build: split a large module that everything imports, and keep heavy proofs out of modules that executables import.
- CI caches `.lake` (`leanprover/lean-action` does by default) and uses the Mathlib cache.
- Release flags come from `buildType` (`release`, `minSizeRel`, `relWithDebInfo`, `debug`); add C compiler flags with `moreLeancArgs` (part of the trace, triggers a rebuild) or `weakLeancArgs` (not part of it). Keep an unstripped build when the project debugs crashes.

## Concurrency Tuning

| Primitive | Use case | Order preserved |
|-----------|----------|-----------------|
| `Task.spawn` / `IO.asTask` per chunk, then `IO.wait` on each | Bounded fan-out over chunks of the input | Yes (wait in order) |
| `IO.waitAny` | First result wins | N/A |
| `Std.Async` (`Std.Internal.UV` underneath) | I/O-bound servers and clients on the event loop | N/A |
| `Std.Mutex` around shared state | Several tasks updating one structure | N/A |

- Split CPU-bound work into as many chunks as cores, not one task per element.
- `Task.Priority.dedicated` for long-running tasks that would otherwise block the shared pool.
- Mutex contention: shorten the critical section or give each task its own accumulator and merge at the end.

## Anti-Patterns

- Optimizing without a profile or a heartbeat count; comparing single runs
- Timing a `buildType = "debug"` build, or a Mathlib-mode build that compiled Mathlib from source
- Raising `maxHeartbeats`, `maxRecDepth`, or `maxSynthPendingDepth` to make a slow proof pass instead of fixing it
- An unfiltered non-terminal `simp`; a `@[simp]` lemma that loops or fires everywhere
- `import Mathlib` in a library module
- Holding a second reference to an array or string across an update in a hot loop (every update copies)
- `List` in hot code; `Nat` arithmetic for machine words where no proof needs `Nat`
- Non-tail recursion over user-sized input
- `precompileModules` turned on to speed up an executable
- `implemented_by` or `@[extern]` added for speed without a test that compares it with the reference definition

## Tools Quick Reference

```bash
set_option profiler true / trace.profiler true   # Elaboration time per declaration
#count_heartbeats in                             # Heartbeats of a declaration (Mathlib)
set_option diagnostics true                      # Unfolding counters
lake build                                       # Per-module build times
lake samply <exe>                                # Runtime CPU profile (samply)
hyperfine                                        # End-to-end timing
set_option trace.compiler.ir.result true         # IR: refcounts, boxing, borrowing
lake build <Mod>:c                               # Generated C in .lake/build/ir/
dbgTraceIfShared                                 # Detect a copy caused by sharing
/usr/bin/time -l | -v                            # Peak memory
```
