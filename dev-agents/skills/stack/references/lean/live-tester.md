# Lean — Live Tester Rules

Live testing runs the built executable, the way users get it: the release build of `lake build <exe>`, run from `.lake/build/bin/<exe>`, with `LEAN_ABORT_ON_PANIC=1` so a panic stops the run instead of continuing with a default value. A package with no executable — a library or a proof development — has nothing to run: its live session is the build, the tests, and the axiom audit ([Proof Packages](#proof-packages)). In a `lean-verify` formal package the gate script decides proof status, and the differential harness ([../../../lean-verify/references/differential-testing.md](../../../lean-verify/references/differential-testing.md)) is how the Lean model meets the real system; run it as the project configures it and report what it prints.

## Off-Limits Files

Read-only for the whole session: `*.lean`, `lakefile.toml` / `lakefile.lean`, `lake-manifest.json`, `lean-toolchain`, C sources and build scripts of `extern_lib` targets, test fixtures, `formal/` (trace, approved statements, gate script), CI workflows. Never run a command that writes them: `lake update`, `lake shake --fix`, `lake new`/`lake init`, editing `.lake/packages/`. Never change `lean-toolchain` or the lakefile's `buildType` for a session; build a debug variant in a scratch copy if one is needed.

## Project Discovery

1. `lean-toolchain` (the toolchain to test with; `elan show` must agree) and the lakefile: `[[lean_exe]]` targets (name, `root`), `[[lean_lib]]` targets, `testDriver`, `lintDriver`, `[[require]]` (Mathlib mode when `mathlib` is required), `buildType`, `moreLeancArgs`, `extern_lib` targets.
2. Entry points — each `[[lean_exe]]`'s root module has `def main`, with one of the signatures `IO Unit`, `IO UInt32`, `List String → IO Unit`, `List String → IO UInt32` (`rg -n '^def main' --glob '*.lean'`). No executable: the package is a library or a proof development.
3. What the program is from its imports: `Std.Http` / `Std.Net` servers and clients, `Std.Async` event loops, `Lean.Json` (`Lean.Data.Json`) I/O, `IO.Process` wrappers, `Cli` (a common argument-parsing package) or hand-written argument matching, `@[extern]` bindings to C — decides the run commands and what to probe.
4. Env and test configs: `.env.example`, `.local/config/`, fixtures under `test/` or the path the test driver reads, environment variables read in `main` (`IO.getEnv`).
5. Mode: core, Mathlib (`lake exe cache get` before any build, never a from-source Mathlib build), or formal package (`formal/trace.yaml` exists).

## Running the Project

Test the executable users get: built by `lake build <exe>` with the lakefile's settings, run directly. `lake exe <exe> <args>` builds and runs in one step and passes the exit code through; use it for a quick check, the built path for timing and resource numbers.

```bash
lake exe cache get                                 # Mathlib mode only, before the first build
lake build <exe>                                   # release build (buildType default: -O3 -DNDEBUG)
LEAN_ABORT_ON_PANIC=1 .lake/build/bin/<exe> --help; echo "exit $?"
LEAN_ABORT_ON_PANIC=1 .lake/build/bin/<exe> <args> >.local/testing/debug/out.txt 2>.local/testing/debug/err.txt
```

- **Both panic modes**: run each flow once with `LEAN_ABORT_ON_PANIC=1` (exit 134 at the first panic) to find panics, and once without it, as users run the program, to see what the default value does to the output; a run that "works" only because a panic continued with `default` is a finding.
- **CLIs**: every subcommand's help, missing and invalid arguments, empty and malformed input files, piped input and output (`| head -1` must not crash), Unicode in arguments and file names, and the exit codes (`main : IO UInt32` returns its own; an uncaught exception exits 1 with `uncaught exception: <message>`).
- **Servers** (`Std.Http`, `Std.Net`): start in the background on a test port, capture stdout and stderr to `.local/testing/debug/`, exercise with `curl` (`-sS -o /dev/null -w '%{http_code} %{time_total}\n'`), then stop with `SIGTERM` and check it exits cleanly. Probe every route the program registers, malformed requests, and oversized bodies.
- **Libraries**: write a scratch consumer package under `.local/testing/consumer/` that requires the project by path (`[[require]] name = "<pkg>"`, `path = "../../.."`), calls the public API from a `main`, and builds with `lake build` there; in Mathlib mode copy the project's `lean-toolchain` into it and fetch the cache there.
- **Containers**: when the project ships an image, run it too — the Lean runtime is linked statically by default, but `extern_lib` dependencies, locale, and file permissions fail only there.

## Proof Packages

No executable means no run; the live session checks what users of the package rely on:

```bash
lake build --wfail                                   # everything elaborates, no warnings (no sorry)
lake test                                            # when a test driver exists
lake env leanchecker                                 # replays the environment through the kernel checker, when CI uses it
```

and the axiom audit of the public theorems: a scratch file under `.local/` that imports the package and runs `#print axioms` on each, built with `lake lean .local/<file>.lean` (never `lake env lean`). Findings: `sorryAx`, any axiom beyond `propext`, `Classical.choice`, `Quot.sound` (an axiom named `<decl>._native.native_decide.ax_…` means `native_decide`), a theorem whose statement differs from what its doc comment or the spec claims. In a `lean-verify` package run `formal/check-gate.sh` and report its verdict as printed.

## UI Flows

Only when the program serves a web UI over `Std.Http`; follow the Playwright procedure of the project, or a helper under `.local/testing/ui/` as the other profiles do. Lean projects rarely have one.

## Debug Output

```bash
LEAN_ABORT_ON_PANIC=1 .lake/build/bin/<exe> <args>       # stop at the first panic (exit 134) with its backtrace
LEAN_BACKTRACE=0 .lake/build/bin/<exe> <args>            # panic messages without the backtrace, for diffable logs
```

Program-level logging is project-specific — read how `main` sets verbosity (a flag, an environment variable) before guessing. `dbg_trace` output appears only in builds that contain it; never add it to the source in a live session.

## Crash and Warning Signatures

Grep stdout, stderr, and server logs for:

- `PANIC at <decl> <Module>:<line>:<col>: <message>` with a `backtrace:` — a `panic!`, `unreachable!`, failed `assert!`, or partial function; without `LEAN_ABORT_ON_PANIC` the program **continues** with `default`, so the output after it is suspect. Always a finding (P1 when user input triggers it)
- `Error: index out of bounds` with a backtrace — an `xs[i]!` read past the end; also continues with `default`
- `uncaught exception: <message>` (exit 1) — an `IO` error reached `main`; a raw exception text shown to a CLI user instead of a message is a finding
- `Stack overflow detected. Aborting.` (exit 134) — deep non-tail recursion; record the input size that triggers it
- `INTERNAL PANIC:` or a crash inside `lean_` runtime functions — a runtime or FFI bug; capture the full stderr and the input
- Exit 134 with no Lean message, or `Segmentation fault` (exit 139) — usually `@[extern]` C code or `unsafe` code
- Servers: 500 responses, error text or a backtrace in a response body, a server that stops answering while the process stays alive (a deadlock on `Std.Mutex` or a blocked `IO.wait`), `address already in use`, `connection refused`, `too many open files`
- CLIs: exit code 0 on failure, a non-zero exit with no message, output on the wrong stream, temporary files left behind

## Resource Usage

Peak memory and wall time: `/usr/bin/time -l <cmd>` (macOS) or `/usr/bin/time -v <cmd>` (Linux), on the release build. Long sessions: sample RSS (`ps -o rss= -p <pid>`) under a constant workload; steady growth is a leak finding — in Lean usually a global cache in an `IO.Ref` or an accumulating structure, since reference counting frees everything unreachable. Input-size scaling (output size and peak memory at growing inputs) follows [performance.md](performance.md). Build cost is part of resource usage for a proof package: per-module times from the `lake build` output, slowest first.

## Cross-Interface Pairs

- CLI vs server vs the Lean API (the scratch consumer) over the same core
- Compiled executable vs `#eval` of the same function in a scratch file under `.local/` (`lake lean`): the interpreter and the compiled code must agree; a difference points at `implemented_by`, `@[extern]`, or `unsafe` code
- The Lean model vs the real system, through the differential harness, in a `lean-verify` package
- With vs without `LEAN_ABORT_ON_PANIC=1`: a flow that differs panicked
- The container image vs the local executable
- Linux vs macOS when the project claims both (`extern_lib` builds, path handling)

## Dependency Moves (Unchanged HEAD)

`git log --since=<last-session-date> --oneline -- lake-manifest.json lean-toolchain` lists dependency and toolchain moves; `git diff <old>..HEAD -- lake-manifest.json` shows the changed `rev`s. Record `cat lean-toolchain` and each dependency's `rev` from the manifest in the session journal and diff them with the previous session's. A toolchain move rebuilds everything: re-run the full session, not only the changed flows.

## Benchmarks

Detect: a `[[lean_exe]]` named `bench` or similar, or a benchmark script in the repository. Lean has no benchmark harness; time the built benchmark executable:

```bash
lake build bench
hyperfine --warmup 3 --runs 20 --export-json .local/testing/bench/ci-NNN.json '.lake/build/bin/bench <args>'
```

Compare with the previous session's JSON from the same machine; count a change only when the difference is outside both runs' spread. For proof packages, compare total `lake build` time on a clean `.lake/build` (keep `.lake/packages` and the Mathlib cache).

## Environment Hygiene

Stale state gives false results: remove `.local/testing/consumer/.lake/` and stale outputs under `.local/testing/` before a comprehensive session; when traces look inconsistent, `lake build --rehash`, and `lake clean` only as the last resort (in Mathlib mode `lake exe cache get` again afterwards). Never edit `.lake/packages/`, never run `lake update` in the project, never build Mathlib from source. Stop every process the session started.
