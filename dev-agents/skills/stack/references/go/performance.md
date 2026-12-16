# Go — Performance Rules

Applies to services, CLIs, libraries, and batch jobs built with the gc toolchain. Profile the binary as production builds it: the same toolchain (`go version -m <binary>`), `GOOS`/`GOARCH`, build tags, `GOEXPERIMENT`, PGO profile, and runtime settings (`GOGC`, `GOMEMLIMIT`, `GOMAXPROCS`, `GODEBUG`); no `-race`, no `-cover`, no `-gcflags=all=-N -l`, no debugger attached. Measure before changing anything.

## Profiling Tools

```bash
go test -run '^$' -bench '^BenchmarkParse$' -cpuprofile .local/cpu.out -memprofile .local/mem.out ./orders   # one package per run
go tool pprof -http=localhost:8080 .local/cpu.out              # flame graph (default view since Go 1.26), graph, source
go tool pprof -top -cum .local/cpu.out                         # text: cumulative time per function
go tool pprof -list 'orders\.Parse' .local/cpu.out             # time per source line of matching functions
go tool pprof -sample_index=alloc_space -top .local/mem.out    # bytes allocated; inuse_space for live heap
go tool pprof -diff_base .local/before.out .local/after.out    # what a change moved

curl -so .local/cpu.out 'http://localhost:6060/debug/pprof/profile?seconds=30'   # running service, CPU
go tool pprof http://localhost:6060/debug/pprof/heap                              # live heap
curl -so .local/allocs.out 'http://localhost:6060/debug/pprof/allocs?seconds=30'  # allocations during a window (delta)
```

| Profile | Shows | Switched on by |
|---------|-------|----------------|
| CPU (`profile`) | Where CPU time goes, sampled at 100 Hz | `-cpuprofile`, `pprof.StartCPUProfile`, the endpoint |
| `heap` | Live objects at the last GC (`inuse_*`) and all allocations (`alloc_*`) | Always on (`runtime.MemProfileRate`) |
| `allocs` | Same data, `alloc_space` as the default index | Always on |
| `block` | Time goroutines wait on channels, `select`, `sync.Cond`, mutexes | `-blockprofile`, `runtime.SetBlockProfileRate` (off by default) |
| `mutex` | Time contended mutexes are held by the holder | `-mutexprofile`, `runtime.SetMutexProfileFraction` (off by default) |
| `goroutine` | Stacks of all goroutines (`?debug=2` for the full dump) | Always on |
| `goroutineleak` (Go 1.27+) | Goroutines blocked on a primitive that nothing can unblock | Always available; Go 1.26 needs `GOEXPERIMENT=goroutineleakprofile` |
| `threadcreate` | Stacks that created OS threads | Always on |

- `go test -cpuprofile` and friends accept one package per run and leave `<pkg>.test` next to the profile; keep both under `.local/`.
- Drive servers with a load generator while profiling (`oha -z 30s -c 50 http://localhost:8080/path`, `vegeta`), with production-sized data.
- Goroutine labels (`pprof.Do(ctx, pprof.Labels("route", r.Pattern), ...)`) split a profile by request kind; `-tagfocus` filters on them. From Go 1.27 (`go` directive 1.27+) tracebacks print the labels too: never put secrets in them.

**`net/http/pprof` exposure**: importing it registers `/debug/pprof/` on `http.DefaultServeMux`. Never serve `DefaultServeMux` on a public listener. Mount the handlers on a separate mux bound to localhost or an authenticated admin port:

```go
mux := http.NewServeMux()
mux.HandleFunc("GET /debug/pprof/", pprof.Index) // named profiles: heap, allocs, goroutine, goroutineleak, ...
mux.HandleFunc("GET /debug/pprof/cmdline", pprof.Cmdline)
mux.HandleFunc("GET /debug/pprof/profile", pprof.Profile)
mux.HandleFunc("GET /debug/pprof/symbol", pprof.Symbol)
mux.HandleFunc("GET /debug/pprof/trace", pprof.Trace)
admin := &http.Server{Addr: "127.0.0.1:6060", Handler: mux, ReadHeaderTimeout: 5 * time.Second}
```

Profiles expose command lines, memory contents in symbols, and goroutine labels; a CPU profile or trace request also costs CPU. `go tool pprof -http=:8080` and `go tool trace -http=:6060` (Go 1.27+) listen on localhost only when given a bare port.

## Execution Traces

A trace records every scheduling, GC, syscall, and blocking event: use it when the CPU profile is flat but latency is bad (goroutines waiting, GC pauses, too few runnable goroutines).

```bash
go test -run '^TestCheckout$' -trace .local/trace.out ./orders
curl -so .local/trace.out 'http://localhost:6060/debug/pprof/trace?seconds=5'
go tool trace .local/trace.out      # goroutine analysis, scheduler latency, GC, user regions
```

Mark work with `trace.WithRegion(ctx, "decode", fn)` and `trace.NewTask` so the viewer groups it. For a rare slow request, keep a flight recorder (Go 1.25+) running and write the last seconds when the event happens:

```go
fr := trace.NewFlightRecorder(trace.FlightRecorderConfig{MinAge: 10 * time.Second, MaxBytes: 16 << 20})
if err := fr.Start(); err != nil {
	return fmt.Errorf("start flight recorder: %w", err)
}
defer fr.Stop()
// on the first slow request, into a file under the service's diagnostics directory:
if _, err := fr.WriteTo(f); err != nil {
	slog.ErrorContext(ctx, "write flight recording", "err", err)
}
```

Only one flight recorder may be active per process.

## Measuring in Code

```go
start := time.Now()
handleBatch(ctx, items)
elapsed := time.Since(start) // monotonic clock; immune to wall-clock jumps
```

Use `time.Since`, never subtracted `Unix()` values. Runtime health comes from `runtime/metrics` (GC CPU fraction, heap goal, `/sched/latencies:seconds` for scheduling delay, `/sync/mutex/wait/total:seconds`); export them through the project's metrics library rather than polling `runtime.ReadMemStats`, which stops the world.

## Benchmarking

```go
func BenchmarkParse(b *testing.B) {
	doc := loadFixture(b, "large.json")
	b.ReportAllocs()
	for b.Loop() {
		if _, err := Parse(doc); err != nil {
			b.Fatal(err)
		}
	}
}
```

```bash
go test -run '^$' -bench '^BenchmarkParse$' -count 10 ./orders > .local/old.txt    # on the base commit
go test -run '^$' -bench '^BenchmarkParse$' -count 10 ./orders > .local/new.txt    # on the change
benchstat .local/old.txt .local/new.txt                                            # golang.org/x/perf/cmd/benchstat
hyperfine --warmup 3 '.local/testing/bin/app <args>'                                # CLI end-to-end, start-up included
```

- `b.Loop` (Go 1.24+) keeps arguments and results of calls in the loop alive, so the compiler cannot delete the work; since Go 1.26 it no longer blocks inlining either. Below 1.24: `for range b.N` after `b.ResetTimer()`, and assign results to a package-level sink.
- `-count 10` or more, then `benchstat`: it reports the median, the confidence interval, and whether the difference is significant (`~` means it is not). Never compare two single runs.
- `-benchmem` (or `b.ReportAllocs()`) reports `B/op` and `allocs/op`; allocations per operation are often the metric that matters.
- `-cpu 1,4,8` runs the benchmark at several `GOMAXPROCS` values for code meant to scale.
- Benchmark on a quiet machine, on the production `GOARCH`; laptops throttle. Assert on the result so the work is real, and keep inputs realistic in size and shape.

## Go Execution Model

- **Escape analysis** decides stack or heap. `go build -gcflags='-m' ./orders` prints `moved to heap: x`, `... escapes to heap`; `-m=2` adds the reason. Usual causes: returning a pointer to a local, storing it in an interface (`any`, `error`, `fmt` arguments), capturing it in a closure that outlives the call, a slice whose size the compiler cannot see (Go 1.26 stack-allocates slice backing stores in more cases).
- **Inlining**: small leaf functions inline; `-gcflags='-m'` prints `can inline f` and `inlining call to f`. Calls through an interface or a function value do not inline unless devirtualized (PGO helps). Split a large function's cold path into its own function so the hot path stays inlinable.
- **Bounds checks**: `-gcflags='-d=ssa/check_bce/debug=1'` lists the remaining checks; one explicit `_ = s[n-1]` before a loop can remove the ones inside it. Only where a profile points at the loop.
- **Interfaces and generics**: a call through an interface is an indirect call and usually makes its arguments escape; generic code is compiled per GC shape (all pointer types share one), so a type parameter does not guarantee devirtualized calls. On a hot path, a concrete type beats both.
- **Allocation cost**: Go 1.27 specializes small (<80 byte) allocations by size; the Green Tea GC (default since Go 1.26) lowers GC cost for heaps of many small objects. Neither removes the need to cut allocations on a hot path; measure on the toolchain you ship.
- **cgo calls** cost far more than a Go call (Go 1.26 cut the baseline by about 30%); batch work across the boundary instead of calling C per element.

## Machine-Code Analysis

```bash
go tool pprof -disasm 'orders\.Parse' orders.test .local/cpu.out      # samples per instruction of matching functions
go tool objdump -S -s 'orders\.Parse' .local/testing/bin/app         # machine code with source, from the linked binary
```

- The gc compiler does not vectorize loops: scalar arithmetic over a large slice stays scalar. Use a standard-library or vetted assembly routine (`bytes`, `slices`, `crypto/*`), then hand-written assembly per `GOARCH` with a pure Go fallback and a test that compares both. The `simd` packages are experimental (`GOEXPERIMENT=simd`): not for shipped code.
- Feature detection: `golang.org/x/sys/cpu` (`cpu.X86.HasAVX2`). `GOAMD64=v3` only for a fixed fleet.
- Bounds checks and inlining: the commands under Go Execution Model. Zero allocations: assert `testing.AllocsPerRun`.
- False sharing: `cpu.CacheLinePad` between fields written by different goroutines.

## Memory Optimization

- Preallocate when the size is known: `make([]T, 0, n)`, `make(map[K]V, n)`, `strings.Builder.Grow(n)`, `bytes.Buffer.Grow(n)`.
- Build strings with `strings.Builder` (or `fmt.Appendf`/`strconv.Append*` into a reused `[]byte`), never `s += part` in a loop.
- Avoid `[]byte`↔`string` round trips on hot paths; `strconv` instead of `fmt.Sprintf` for single numbers.
- Stream instead of buffering: `json.NewDecoder(r)` / `io.Copy` over `io.ReadAll` for large bodies, with a size cap (`http.MaxBytesReader`, `io.LimitReader`).
- A small slice or substring of a large buffer keeps the whole buffer alive: copy it (`strings.Clone`, `bytes.Clone`, `slices.Clone`) before storing it.
- Maps do not shrink after `delete`; rebuild a map that grew large and emptied, or bound it.
- Bound every cache (size and TTL); key it by a defined type, not `any`.
- **`sync.Pool`** only for objects whose allocation shows in a profile and whose lifetime is one request: store pointers (`*bytes.Buffer`, `*[]byte`), reset before `Put`, do not `Put` objects that grew far beyond the usual size (they pin memory), and never rely on an object surviving a GC. A pool of tiny objects costs more than it saves.
- **Struct field order** is an explicit decision, not a lint gate (`fieldalignment` stays off in the [Lint Baseline](init.md#lint-baseline)): reorder fields largest-alignment first only for types allocated in large numbers, confirm with `unsafe.Sizeof` in a test, and keep readable grouping everywhere else. The `fieldalignment` analyzer (`golang.org/x/tools/go/analysis/passes/fieldalignment`) lists candidates as advice. Separate fields written by different goroutines onto different cache lines only when a profile shows false sharing.

## Runtime Settings

- **`GOGC`** (default 100) trades memory for GC CPU: higher means fewer collections and a larger heap. **`GOMEMLIMIT`** (soft limit, e.g. `GOMEMLIMIT=900MiB` in a 1 GiB container) makes the GC work harder near the limit; set it below the container limit, leaving room for non-heap memory. `GOGC=off` with only a `GOMEMLIMIT` thrashes when live data approaches the limit; use it only with a measured headroom. The same knobs exist in code (`debug.SetGCPercent`, `debug.SetMemoryLimit`).
- `GODEBUG=gctrace=1` prints one line per GC (heap before/after/goal, CPU time, `P` count); use it to confirm a GC change, not as a production setting.
- **GC implementation**: the Green Tea GC is the default from Go 1.26; Go 1.26 builds could opt out with `GOEXPERIMENT=nogreenteagc`, an opt-out announced for removal in Go 1.27. Report a regression it causes rather than pinning an old toolchain.
- **`GOMAXPROCS`**: from Go 1.25 (with a `go` directive of 1.25 or later in the main module) the default respects the cgroup CPU limit on Linux and updates when it changes; `go.uber.org/automaxprocs` is then redundant. Setting `GOMAXPROCS` explicitly disables the automatic updates; `GODEBUG=containermaxprocs=0` / `updatemaxprocs=0` restore the old behaviour. On a lower `go` directive the default is still the host CPU count, which over-schedules a CPU-limited container.

## Profile-Guided Optimization

- Collect a CPU profile from production (or a representative load test) and commit it as `default.pgo` in the main package directory (`cmd/<name>/default.pgo`); `go build` uses it automatically (`-pgo=auto`). Merge several profiles with `go tool pprof -proto a.pprof b.pprof > default.pgo`.
- PGO inlines and devirtualizes hot calls; it raises build time. Refresh the profile when the hot path changes; a stale profile is harmless but stops helping.
- Benchmark with and without (`-pgo=off`) to confirm the gain; `go version -m <binary>` shows the `-pgo` setting used.

## Build Speed and Binary Size

```bash
go build -x ./cmd/app 2>&1 | tail     # what the go command runs
go list -deps ./cmd/app | wc -l       # size of the dependency graph
go env GOCACHE GOMODCACHE             # build and module caches; CI caches both
go version -m .local/testing/bin/app  # build settings baked into a binary
go tool nm -size -sort size .local/testing/bin/app | head -30   # largest symbols
```

- The build cache makes rebuilds incremental; CI restores `GOCACHE` and `GOMODCACHE` (`actions/setup-go` caches both by default). `go clean -cache` only to rule out a corrupt cache.
- cgo slows builds and breaks cross-compilation; `CGO_ENABLED=0` where no package needs it.
- Heavy dependencies (cloud SDKs, Kubernetes clients) dominate build time and size: import the narrowest subpackage; `go mod why -m` explains each one.
- Release flags: `-trimpath` (no local paths; reproducible) and `-ldflags='-s -w'` (drops the symbol table and DWARF). Stack traces and pprof symbolization keep working; Delve and `go tool nm` do not. Keep an unstripped build of each release for debugging core dumps.
- Version stamping with `-ldflags='-X main.version=...'` or `debug.ReadBuildInfo()` (which already holds VCS revision and module versions).

## Concurrency Tuning

| Primitive | Use case | Order preserved |
|-----------|----------|-----------------|
| `errgroup.Group` with `SetLimit(n)`, each result written to its index of a preallocated slice | Bounded fan-out; the first error cancels the rest (`errgroup.WithContext`) | Yes |
| `sync.WaitGroup.Go` (Go 1.25+) with results by index | Independent tasks that cannot fail | Yes |
| Fixed worker pool reading a bounded channel | Streaming pipelines with backpressure | No |
| `golang.org/x/sync/semaphore.Weighted` | Work of unequal cost against one budget (memory, connections) | N/A |
| `singleflight.Group` | Collapse concurrent identical requests (cache fill) | N/A |

- Size worker pools from `runtime.GOMAXPROCS(0)` for CPU-bound work and from the downstream limit for I/O-bound work; more goroutines than either adds scheduling and memory cost.
- Mutex contention (the `mutex` profile): shorten critical sections, shard by key, or use the atomic types for single values; `sync.RWMutex` helps only when reads dominate and hold the lock for a while.
- Channels cost more than a mutex for shared state; use them to transfer ownership, not to guard a counter.
- Per-operation deadline: `context.WithTimeout`; HTTP clients set `Timeout` and a tuned `Transport` (`MaxIdleConnsPerHost` defaults to 2 — raise it for heavy traffic to one host). Database pools (`SetMaxOpenConns`, `SetMaxIdleConns`, `SetConnMaxLifetime`) match the concurrency limit.

## Anti-Patterns

- Profiling or benchmarking with `-race`, `-cover`, `-N -l`, a debugger, or a different toolchain or `GOARCH` than production
- Optimizing without a profile; comparing single benchmark runs without `benchstat`
- Benchmarks whose result is discarded (`for i := 0; i < b.N; i++ { f() }` with an inlinable `f`) on a floor below Go 1.24
- Exposing `net/http/pprof` on a public listener through `DefaultServeMux`
- One goroutine per element of user-sized input; unbounded channels emulated with goroutines
- `fmt.Sprintf`, `+=` string building, and `[]byte`/`string` conversions in hot loops
- `sync.Pool` without a profile showing the allocation, pooling values instead of pointers, or returning oversized buffers
- Retaining a small sub-slice of a large buffer; maps used as unbounded caches
- `GOGC=off` without `GOMEMLIMIT` headroom, or `GOMEMLIMIT` at the container limit
- Hard-coded `GOMAXPROCS` in a container on Go 1.25+, or `automaxprocs` alongside the built-in behaviour
- Reordering struct fields for alignment on types that are not allocated in bulk
- `runtime.GC()` or `debug.FreeOSMemory()` on a timer to hide a leak
- Missing timeouts on network calls; `http.DefaultClient` in production paths

## Tools Quick Reference

```bash
go test -bench / -benchmem / -count     # Benchmarks
benchstat old.txt new.txt               # Benchmark comparison
go tool pprof -http=localhost:8080      # CPU, heap, allocs, block, mutex, goroutine, goroutineleak
go tool trace                           # Execution traces, flight-recorder snapshots
go build -gcflags='-m'                  # Escape analysis and inlining
GODEBUG=gctrace=1                       # GC behaviour
default.pgo                             # Profile-guided optimization
go tool nm -size -sort size             # Binary size by symbol
hyperfine                               # CLI end-to-end timing
oha / vegeta                            # HTTP load
```
