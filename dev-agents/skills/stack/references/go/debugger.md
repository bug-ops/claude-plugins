# Go — Debugging Rules

Applies to modules built with the gc toolchain. Reproduce with the toolchain, build tags, `GOOS`/`GOARCH`, `CGO_ENABLED`, and `GOFLAGS` of the failing environment (`go version -m <binary>` shows what a binary was built with); many "impossible" bugs are a nil interface holding a typed nil, an ignored error, or a data race that `-race` finds in seconds.

## Prevention Techniques — Go Forms

- **Typestate**: one type per state (`type OpenConn struct{...}`, `type ClosedConn struct{...}`); `Send` exists only on `OpenConn`, and `Close() (ClosedConn, error)` returns the next state. A phantom type parameter (`type Conn[S state] struct{...}`) works when the states share fields; the compiler rejects `Send` on the wrong state.
- **Defined types**: `type AccountID string`, `type Cents int64` — two arguments of different defined types cannot be swapped; an alias (`= string`) protects nothing.
- **Marker parameters**: `type ID[T any] struct{ raw uint64 }` → `ID[User]` vs `ID[Order]`; an unused type parameter is legal and keeps the ids apart.
- **Sealed interfaces**: replace `bool` flags and raw string modes with a sealed interface (`//sumtype:decl`) or a typed constant set whose zero value is `Unknown`; the `exhaustive` and `gochecksumtype` gates fail when a new variant is not handled ([toolchain.md](toolchain.md#type-safety-policy)).
- **Smart constructors**: `ParseEmail(raw string) (Email, error)` with an unexported field; external data decodes into a wire struct with unknown fields rejected, then goes through the constructor.
- **Required construction**: a constructor or a typed builder instead of a struct literal assembled field by field; with `exhaustruct_v5` on configuration structs a missing field is a lint failure, not a zero value at runtime.
- **Ownership redesign**: replace shared mutable state with one goroutine that owns it and receives messages, or a mutex declared next to the fields it guards; every goroutine has an owner that waits for it (`errgroup`, `WaitGroup.Go`).
- **Checks as prevention**: `go vet` (`copylocks`, `lostcancel`, `printf`, `waitgroup`, `testinggoroutine`), `errcheck` with `check-blank`, `nilnil`, `nilerr`, `forcetypeassert`, `bodyclose`, `contextcheck`, the race detector in every test run, and a `forbidigo`/`depguard` entry per recurring bug class turn whole classes into gate failures ([init.md](init.md#lint-baseline)).

## Compiler and Vet Errors

Fix the first error in a package first; later ones are often cascades. Reproduce with `go build ./...` and `go vet ./...`, not only the editor: gopls checks one build configuration (host `GOOS`/`GOARCH`, no extra tags) and may use another toolchain ([toolchain.md](toolchain.md#language-server)).

| Message | Cause | Fix direction |
|---------|-------|---------------|
| `declared and not used: x` / `"os" imported and not used` | Leftover variable or import | Use it or delete it; never `_ = x` to silence it |
| `undefined: X` | Typo, unexported name, a file excluded by build constraints, or an API newer than the dependency version in `go.mod` | `go doc <pkg>.X` at the required version; check the file's `//go:build` line |
| `cannot use x (variable of type A) as B value in argument to f` | Wrong type, or a raw value where a defined type is required | Fix the producer's type; convert only at the boundary, never with an assertion |
| `T does not implement I (method M has pointer receiver)` | Method set of the value type lacks M | Pass `&T{}`, or change the receiver consistently (`recvcheck`) |
| `T does not implement I (missing method M)` / `(wrong type for method M)` | Interface changed or signature drifted | Go to implementation in gopls; update every implementor |
| `assignment mismatch: 1 variable but f returns 2 values` | An error result ignored by mistake | Receive and handle the error |
| `missing return` | A path without `return` | Return on every path; `panic` only for a documented impossible state |
| `invalid operation: a == b (mismatched types uint and int)` | Mixed integer types | Convert at one place with a range check; never cast blindly |
| `import cycle not allowed` | Two packages import each other | Move the shared type down, or define a small interface on the consumer side |
| `cannot infer T` / `T does not satisfy C` | Generic call without enough information, or a constraint mismatch | Instantiate explicitly (`f[int](...)`), or widen the constraint deliberately |
| vet `copylocks`: `... passes lock by value` | A struct with a `sync.Mutex` copied | Pointer receivers and pointers; never copy after first use |
| vet `lostcancel`: `the cancel function ... should be called` | `context.WithTimeout`/`WithCancel` result dropped on some path | `defer cancel()` right after the call |
| vet `printf`: `format %d has arg x of wrong type` | Format verb mismatch, or `%w` with a non-error | Fix the verb; `%w` only for errors |
| vet `waitgroup` (Go 1.25+): `WaitGroup.Add called from inside new goroutine` | `Add` races with `Wait` | `wg.Add(1)` before `go`, or `wg.Go(f)` |
| vet `stdversion`: `X requires go1.N or later` | API newer than the `go` directive | Use an older API, or raise the floor as a deliberate change |

Diagnostics: `go build -gcflags=-e ./...` prints every error instead of stopping after ten; `go vet -json ./...` for machine-readable findings; `go list -f '{{.GoFiles}} {{.IgnoredGoFiles}}' ./<pkg>` shows which files the current build configuration compiles; `golangci-lint run --verbose` prints the config file and linters actually used.

## Runtime Debugging

Read a panic from the top: the message, then `goroutine N [running]:` with the stack of the goroutine that panicked, innermost frame first (`file.go:42 +0x1c`). `[recovered]` and `panic: ... [recovered]` lines mean a deferred `recover` re-panicked.

| Message | Usual cause | Fix direction |
|---------|-------------|---------------|
| `panic: runtime error: invalid memory address or nil pointer dereference` | A nil pointer, map value, or interface method on a nil receiver; often a result used after an ignored error | Handle the error first; return `(T, error)` or `(T, bool)` instead of a nil pointer |
| `panic: runtime error: index out of range [5] with length 3` | Unchecked index or slice bound from input | Check the length at the boundary; `slices.Index`, comma-ok lookups |
| `panic: assignment to entry in nil map` | Map field never initialized | Initialize in the constructor |
| `panic: interface conversion: interface {} is string, not int` | Unchecked type assertion | Comma-ok form or a type switch (`forcetypeassert`) |
| `panic: send on closed channel` / `close of closed channel` | Several closers, or a receiver closing | Only the single sender closes; `sync.Once` around a shared close |
| `panic: sync: negative WaitGroup counter` | `Done` called more often than `Add` | `wg.Go(f)` (Go 1.25+) |
| `fatal error: concurrent map writes` / `concurrent map read and map write` | Unsynchronized map shared by goroutines | Mutex next to the map, or one owning goroutine; run `-race` |
| `fatal error: all goroutines are asleep - deadlock!` | Every goroutine blocked: an unbuffered send nobody receives, a `WaitGroup` never done, a lock taken twice | Read the dump below it; each goroutine's state names what it waits on |
| `runtime: goroutine stack exceeds 1000000000-byte limit` / `fatal error: stack overflow` | Unbounded recursion, often a `String()` or `MarshalJSON` method calling itself through `fmt` | Convert to the underlying type inside the method; bound recursion |

- `fatal error:` cannot be recovered; `panic:` can, but recover only at a goroutine boundary that must survive (an HTTP handler's middleware), log the stack with `debug.Stack()`, and return an error.
- `GOTRACEBACK` controls the dump: `single` (default), `all` (every user goroutine), `system` (runtime frames too), `crash` (like `system`, then a core dump via `SIGABRT` on Unix). `debug.SetTraceback` can raise but not lower it at run time.
- A panic in a goroutine kills the whole process; its stack names the goroutine and, under `GOTRACEBACK=all`, the `created by` frame that started it.
- Typed nil: `var p *MyErr; return p` returned as `error` is a non-nil interface; `err != nil` is true and the caller's handling misfires. Return a literal `nil`.
- Errors carry the story: print them with `%v` at the top and follow the wrapping chain; `errors.Is`/`errors.As` (`errors.AsType` on Go 1.26+) at the decision point. A lost cause usually means `%v` where `%w` was needed or an error rebuilt from `err.Error()`.

## Interactive Debugging

Delve (`dlv`) is the debugger; its version must support the toolchain (it refuses otherwise, `--check-go-version`). A session without a terminal drives it through an init file of terminal commands plus `--allow-non-terminal-interactive`; the output is the evidence.

```bash
go build -gcflags='all=-N -l' -o .local/testing/bin/app ./cmd/app   # no optimization, no inlining
cat > .local/dlv-init.txt <<'EOF'
break internal/orders/refund.go:42
condition 1 order.Total < 0
continue
print order
locals
stack
goroutines
exit
EOF
dlv exec .local/testing/bin/app --init .local/dlv-init.txt --allow-non-terminal-interactive -- sync --dry-run
dlv test ./internal/orders --init .local/dlv-init.txt --allow-non-terminal-interactive -- -test.run '^TestRefund$'
dlv core .local/testing/bin/app core.1234 --init .local/dlv-init.txt --allow-non-terminal-interactive
```

- `dlv test` and `dlv debug` build without optimizations themselves; `dlv exec` needs the `-gcflags='all=-N -l'` build above, or variables show as optimized away. A binary built with `-ldflags='-s -w'` has no DWARF and cannot be debugged.
- Locations: `file.go:line`, `pkg.Func`, `pkg.(*Type).Method`. Commands: `break`, `condition <id> <expr>`, `continue`, `next`, `step`, `stepout`, `print`, `locals`, `args`, `stack`, `frame <n>`, `goroutines`, `goroutine <id> stack`, `exit`.
- Test arguments go after `--` with the `-test.` prefix (`-test.run`, `-test.v`).
- Post-mortem: `GOTRACEBACK=crash` plus core dumps enabled (`ulimit -c unlimited` on Linux) writes a core on a fatal error; `dlv core` opens it with the matching unstripped binary.
- IDE or remote attach: `dlv exec --headless --listen=127.0.0.1:2345 --api-version=2 --accept-multiclient <binary>` and connect the client; never listen on a public address. `dlv attach <pid>` needs ptrace permission and stops the process.
- A debugger changes timing and hides races; confirm with logs and `-race`.

## Concurrency Debugging

- **Data races**: `go test -race` and `go build -race` print `WARNING: DATA RACE` with the conflicting access (`Write at ... by goroutine 7:`), the earlier one (`Previous read at ... by goroutine 6:`), and where each goroutine was created; a test with a race fails (`race detected during execution of test`). The race detector finds only races that execute: drive the concurrent path in a test. `GORACE=halt_on_error=1` stops at the first report. Fix the ownership, never add a `time.Sleep`.
- **Goroutine dumps**: `kill -QUIT <pid>` (or Ctrl+\) prints every goroutine and exits with status 2; `curl 'localhost:6060/debug/pprof/goroutine?debug=2'` prints the same without stopping, `?debug=1` groups identical stacks with counts — thousands of goroutines on one stack is the leak. The state in brackets says what each waits on: `[chan send]`, `[chan receive]`, `[select]`, `[sync.Mutex.Lock]`, `[semacquire]`, `[IO wait]`, with the minutes blocked once over a minute. A test that hangs until `-timeout` prints the same dump.
- **Goroutine leaks**: the `goroutineleak` profile (Go 1.27+; Go 1.26 with `GOEXPERIMENT=goroutineleakprofile`) reports goroutines blocked on a primitive nothing can unblock — `/debug/pprof/goroutineleak` or `pprof.Lookup("goroutineleak")`. It can miss leaks on primitives reachable from globals or from running goroutines. In tests: `synctest.Test` fails when bubble goroutines never exit; `goleak.VerifyNone(t)` where the repo uses it.
- **Usual leak and hang shapes**: a send on an unbuffered channel whose receiver returned early (buffer it by 1 or `select` on `ctx.Done()`); a `for range ch` over a channel nobody closes; a `WaitGroup` whose `Done` is skipped on an error path; a mutex locked twice on one path (Go mutexes are not reentrant); a `resp.Body` never closed; a ticker never stopped.
- **Context**: `context deadline exceeded` vs `context canceled` names the trigger; `context.Cause(ctx)` returns the cause set by `WithCancelCause`, `WithTimeoutCause`, or `signal.NotifyContext` (Go 1.26+). Work that ignores `ctx.Done()` keeps running after cancellation; find it with the goroutine dump.
- **`errgroup` surprises**: `Wait` returns the first error only, and the derived context is canceled when any task fails — siblings see `context canceled`, not the root cause.

## Structured Logging

Use the project's logger; for new code `log/slog`: one `*slog.Logger` passed in (or `slog.Default()` set once in `main`), a `slog.LevelVar` behind a flag or env var to raise the level without a restart, typed attributes (`slog.String`, `slog.Int`, `slog.Duration`), request-scoped fields with `logger.With("request_id", id)`, and the `...Context` methods so a handler can add trace ids. Secrets implement `slog.LogValuer` to redact themselves. `go vet` `slog` checks key-value pairs. Turn on a dependency's own diagnostics for a session (`GODEBUG=http2debug=1`, a client's debug option); never leave `fmt.Println`, `log.Printf`, or a lowered level behind.

## Memory Debugging

- Heap growth: take two heap profiles under load (`curl -so .local/heap1.out localhost:6060/debug/pprof/heap`, again later) and diff them: `go tool pprof -base .local/heap1.out .local/heap2.out`, `-sample_index=inuse_space`, `top`, `list <func>`. Growth that never drops after GC is the leak; allocation churn without growth is a performance problem ([performance.md](performance.md)).
- `GODEBUG=gctrace=1` prints one line per GC with heap sizes before, after, and the goal; a rising "after" figure under steady load means live memory grows.
- RSS higher than the heap: goroutine stacks (count them), cgo allocations the Go profile cannot see, memory returned to the OS lazily; compare with the `runtime/metrics` `/memory/classes/...` values before blaming Go code.
- Usual leaks: goroutines blocked forever (each pins its stack and everything it references), caches and maps that only grow (maps never shrink after `delete`), small sub-slices or substrings of large buffers, unclosed response bodies and rows, timers and tickers never stopped, per-request loggers or handlers appended to a global list.
- Finalizers: `runtime.SetFinalizer` and `runtime.AddCleanup` (Go 1.24+) run at an unspecified time or never; never use them to release a resource — close it explicitly. A cleanup whose function or argument references the object never runs.
- cgo and `unsafe` memory bugs: `go build -asan` / `-msan` (Linux with a supported C compiler) instrument the C side; the Go heap is safe unless `unsafe` broke an invariant.
- Calling `runtime.GC()` or `debug.FreeOSMemory()` confirms a pattern; it is never the fix.

## Module and Build Resolution

| Error | Cause | Fix direction |
|-------|-------|---------------|
| `missing go.sum entry for module providing package X` | `go.mod` changed without `go.sum`, or `-mod=readonly` in CI | `go mod tidy`; commit both files |
| `no required module provides package X; to add it: go get X` | Dependency not required, a typo, or the package moved | `go get X@<version>` then `go mod tidy` |
| `go: go.mod requires go >= 1.27 (running go 1.25.5; GOTOOLCHAIN=local)` | Toolchain older than the floor and automatic toolchain download disabled | Install the toolchain CI uses (or allow `GOTOOLCHAIN=auto`); never lower the `go` directive to pass |
| `ambiguous import: found package X in multiple modules` | A package exists in two required modules (a module split or merged) | Upgrade the older module past the split, or drop it; `go mod why -m` |
| `module declares its path as: A but was required as: B` | Fork or renamed module, missing `/vN` suffix | Require the declared path; a `replace` only locally, never in a published library |
| `build constraints exclude all Go files in DIR` | `GOOS`/`GOARCH`, build tags, file-name suffixes (`_linux.go`), or `CGO_ENABLED=0` exclude every file | `go list -f '{{.IgnoredGoFiles}}' ./<pkg>`; set the tags and env of the target |
| `use of internal package X not allowed` | Import across an `internal/` boundary | Move the API to a public package or restructure; never copy the package |
| `go: updates to go.mod needed` | `go.mod` out of date with the imports | `go mod tidy`; check `go mod tidy -diff` in CI |
| `verifying M@v: checksum mismatch` (`SECURITY ERROR`) | The module content differs from `go.sum` or the checksum database: a re-tagged version or a tampered source | Stop; never delete the `go.sum` line to pass. Investigate, then pin a known-good version |
| `410 Gone` / `terminal prompts disabled` / `unknown revision` for a private module | The public proxy and checksum DB cannot see it, or git has no credentials | `GOPRIVATE=<host>/<org>/*` and git credentials; never `GOINSECURE`, `GONOSUMDB`, or `GOSUMDB=off` for public modules |
| Works locally, fails in CI (or the reverse) with a sibling module | A local `go.work` or a `replace ../x` not seen by CI | `go env GOWORK`; run with `GOWORK=off` like CI; remove local-path replaces before commit |
| `cgo: C compiler "gcc" not found`, `C source files not allowed when not using cgo`, `-race` refused without cgo | No C toolchain, or `CGO_ENABLED=0` with C files or `-race` on a platform that needs cgo | Install the C toolchain or set `CGO_ENABLED=1` for that build; keep cgo out of packages that do not need it |

Diagnosis: `go env` (`GOFLAGS`, `GOTOOLCHAIN`, `GOWORK`, `GOPROXY`, `GOPRIVATE`, `CGO_ENABLED`); `go list -m all` for the selected versions; `go mod why -m <module>` and `go mod graph | grep '<module>@'` for who requires it; `go list -m -json <module>` for its directory and replacement; `go build -x` for every command run; `go clean -modcache` only after a checksum problem is understood.

## CI-Only Failures

Usual environment differences: toolchain version (`setup-go` version vs the `go`/`toolchain` directives and `GOTOOLCHAIN`), `-race` and `-shuffle=on` exposing races and order dependence (rerun with the printed `-shuffle=<seed>` and `-count=20`), build tags and `GOOS`/`GOARCH` matrix entries that gopls never checked locally, `CGO_ENABLED` and the C toolchain, a local `go.work` or test cache hiding a failure (`GOWORK=off`, `-count=1`), private-module access (`GOPRIVATE`, credentials), generated code not regenerated (`go generate ./...` then `git diff --exit-code`), `GOMAXPROCS` and CPU count changing timing, `-timeout` (default 10m) on slower runners, timezone and locale (`TZ`), running as root in a container (permission tests pass), case-sensitive filesystems, Windows path separators and file locking (`t.TempDir` cleanup fails while a file is open), and env vars or `.env` files that exist only locally.

## Anti-patterns

- `_ = err`, an empty `if err != nil {}`, or `//nolint:errcheck` added "to debug later"
- `fmt.Println` and `log.Printf` left in code instead of the project's logger
- `recover()` that swallows a panic without logging the stack and returning an error
- `time.Sleep` added to make a race or a flaky test go away; retry loops in tests instead of finding the race
- Raising `-timeout`, `GOMEMLIMIT`, or a container limit instead of finding the hang or the leak
- Debugging an optimized or stripped binary, or a build with other tags than the failing one
- Deleting `go.sum` lines or switching off `GOSUMDB` to get past a checksum error
- A type assertion without comma-ok, or a nil check after the dereference, added as the "fix"
