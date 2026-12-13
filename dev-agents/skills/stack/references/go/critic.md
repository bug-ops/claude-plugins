# Go — Critic Targets

The compiler checks types but not the escape hatches: every claim of the form "the type guarantees X" must survive the zero value, `nil`, an unchecked type assertion, an ignored error, and a second goroutine. Check that the lint configuration that would close each hatch ([Lint Baseline](init.md#lint-baseline)) actually runs on the code in question, and read the `go` directive before judging a language-version claim.

## Counterexample Targets

- **Zero values and constructors** — a struct with an invariant and exported fields, or a type whose zero value is reachable (`var x T`, a struct literal from another field, a JSON decode): which invariant does `T{}` break? An `iota` enum whose zero is a valid member turns every unset field into that member.
- **Typed `nil` in an interface** — a function that returns `*MyError(nil)` as `error`, or a `nil` pointer stored in an interface: `err != nil` is true and the caller treats success as failure, or calls a method on a `nil` receiver.
- **Nil maps, pointers, and channels** — a write to a `nil` map panics; a field map the constructor does not initialize; a `nil` pointer from a `(T, bool)`-less lookup; a send or receive on a `nil` channel blocks forever.
- **Unchecked type assertions and `any`** — `v.(T)` without comma-ok panics; `map[string]any` from JSON holds `float64` for every number; an `any` parameter accepts types the code never handles.
- **Slice aliasing** — `append` onto a slice with spare capacity writes into the caller's backing array; a sub-slice keeps a large array alive; an accessor returns a field's slice or map and the caller mutates it; a slice stored from a caller's argument changes under the owner.
- **Map iteration order** — output, hashing, or tests that depend on `range` over a map are randomized per run.
- **Goroutine leaks** — a goroutine blocked on a send nobody receives (early return of the reader, a timeout in the caller), a ticker never stopped, a worker with no `ctx.Done()` case: what input leaves it running forever?
- **Channel misuse** — an unbuffered send with the receiver gone deadlocks; a send on a closed channel panics; closing a channel twice panics; a receiver that closes a channel the sender still writes to.
- **Data races** — a map, slice, or struct written by two goroutines without a lock (concurrent map writes crash the process); a captured variable shared by goroutines; a struct holding a mutex copied by value. Does a `-race` run cover the path?
- **Loop variables** — only when the `go` directive is below 1.22: a closure or goroutine in a loop captures one shared variable; from 1.22 each iteration has its own.
- **`defer` in loops** — resources deferred inside a loop stay open until the function returns: what count of iterations exhausts file descriptors or connections?
- **Integer conversions** — `int32(x)`, `uint(x)` on negative values, and `int(len)` across sizes truncate or wrap silently (gosec G115); signed overflow wraps without a panic; integer division by zero panics.
- **Time** — `t1 == t2` compares location and monotonic reading, use `Equal`; a `time.Time` serialized and parsed back loses its monotonic reading; `time.Since` across a sleep or VM pause; `time.Now()` inside domain logic makes the behaviour untestable; durations from untyped integers (`time.Sleep(5)` is 5 ns).
- **JSON** — absent field vs zero value vs `null` are indistinguishable without a pointer or `omitzero`; unknown fields accepted silently without `DisallowUnknownFields`; `omitempty` does nothing for struct values. Go 1.27 implements `encoding/json` on top of `encoding/json/v2` with v1 semantics preserved, but error texts may differ — code matching error strings breaks. Code that moves to `encoding/json/v2` or its options gets other defaults: case-sensitive field matching, `nil` slices and maps as `[]` and `{}`, a different `omitempty`, errors for invalid UTF-8, duplicate names, and `time.Duration`.
- **HTTP** — `http.Get`, `http.DefaultClient`, or a `Client` without `Timeout` waits forever on a stalled peer; a response body not read to EOF and closed leaks the connection; a server without `ReadHeaderTimeout` is open to slowloris.
- **Context** — a blocking call without a context, `context.Background()` inside a request path, a context stored in a struct, a cancel function never called (`go vet` `lostcancel`): what keeps running after the client disconnects?
- **Lost errors** — `_ =`, `err` shadowed in an inner scope, the wrong `err` returned, `%v` where `%w` was meant (`errors.Is` stops matching), a deferred `Close` error on a written file dropped.
- **Panics across goroutines** — a panic in any goroutine kills the whole process; `recover` in the parent does not catch it. Which library callback or handler goroutine can panic on input?
- **Exhaustiveness** — a `switch` on an enum or a type switch on a sealed interface with `default`: what happens when a new member arrives? Is the interface actually sealed (unexported marker method), or can another package add a variant?

## Scalability Red Flags

- One goroutine per element of user-sized input; unbounded `errgroup` without `SetLimit`
- Package-level caches and maps in long-lived servers without eviction or size bounds; `sync.Map` used as an unbounded cache
- Hidden O(n²): `slices.Contains` inside a loop, `append` to the front, string `+=` in a loop instead of `strings.Builder`
- Whole bodies, files, or query results loaded at once (`io.ReadAll` on a request body without `http.MaxBytesReader`, all rows into a slice)
- A single `sync.Mutex` around a hot shared map; lock held across I/O
- Unbuffered or tiny channels between stages that serialize a pipeline; huge buffers that hide backpressure
- Allocation per request on hot paths (`fmt.Sprintf`, `reflect`-based encoding, interface boxing); GC pressure without `GOMEMLIMIT` in a container
- Database connection pool defaults (`SetMaxOpenConns` unset) multiplied by replicas against the database's connection limit

## Completeness

- Errors are wrapped with context and the documented ones are matchable (`errors.Is`/`errors.As`); the error contract of each exported function is in its doc comment.
- Every blocking call takes a context and every network call has a deadline; batch work has an overall deadline.
- Resource cleanup: `defer Close` for bodies, rows, files, and listeners; `rows.Err()` checked; tickers stopped.
- Graceful shutdown: `signal.NotifyContext`, `http.Server.Shutdown` with a deadline, workers drained, pools closed.
- Serialization: struct tags on every encoded field (`musttag`), the wire format of `time.Time`, `time.Duration`, enums, and `[]byte` defined, unknown fields policy decided.
- Consumers: every `GOOS`/`GOARCH` and tag combination claimed is built in CI; cgo and `CGO_ENABLED=0` builds both tested when both are supported; the `go` directive matches the oldest toolchain consumers use.

## Dependency Risk

- Which modules have reachable vulnerabilities (`govulncheck`, [Commands](toolchain.md#commands)), are deprecated or retracted, archived, or have a single inactive maintainer?
- Does an upgrade raise the `go` directive above the project's floor (minimal version selection takes the highest requirement in the graph, and the `go` line follows)?
- Does the module pull cgo, a large transitive graph, or `init()` side effects into every binary that imports it?
- Is the module path the intended one (typosquats, a path suggested from memory that nobody verified on pkg.go.dev, a fork with a `replace`)? A `v0` or pre-`/v2` module promises no compatibility.
- Which modules and standard-library APIs provide cryptography, and does the toolchain that builds the binary give them post-quantum support ([toolchain.md](toolchain.md#post-quantum-cryptography))?

Investigation commands (read-only):

```bash
go mod why -m <module>                       # which package needs it
go mod graph | grep ' <module>@'             # who requires it, at which version
go list -m -u -retracted -json <module>      # version, update, Deprecated and Retracted fields
go list -m -versions <module>                # published versions
go list -deps -f '{{if not .Standard}}{{.ImportPath}}{{end}}' ./... | sort -u   # every non-standard package linked in
govulncheck ./...                            # reachable vulnerabilities
```

## Second-Order Effects

- API evolution: adding a method to an exported interface breaks every implementor; a new variant of a sealed interface breaks every exhaustive switch; a field that makes a struct non-comparable breaks `==` and map keys; a changed wrapped error breaks callers' `errors.Is`.
- Floor: raising the `go` directive, directly or through a dependency, drops consumers on older toolchains and changes language semantics (loop variables at 1.22).
- Binary size and start-up: a heavy dependency or `init()` work slows every CLI run and every container start.
- Generics: deep constraint chains slow compilation and gopls, and type inference failures push callers into explicit type arguments.
- Concurrency: a new goroutine per request or a new lock on a shared path changes latency under load, not in unit tests.
- Stored data: renamed JSON tags, reordered `iota` constants persisted as integers, or a changed `gob` type break stored records and queued messages.

## Scope and Bloat Signals

- New exported identifiers, packages outside `internal/`, `cmd/` binaries, or build tags the plan does not name — exported surface is a compatibility commitment
- New modules in `go.mod`, `tool` directives, or config files the plan does not call for; a dependency for what the standard library ships at the project's floor (`slices`, `maps`, `cmp`, `log/slog`, `errors.Join`, `iter`, `os.Root`, `net/http` routing patterns)
- An interface with one implementation and no test double need, a generic type parameter with one instantiation, a factory that only calls the constructor, functional options for one optional field
- Parameters every caller passes the same value, options nobody sets, a config struct field nothing reads
- Runtime validation of values a constructor or defined type already constrains, inside the trust boundary
- Compatibility code for Go versions below the `go` directive (`//go:build !go1.N` files, hand-rolled `min`, `slices` helpers)

## Reproducers

A throwaway `zz_scratch_test.go` in a new file in the package under test (never an edit of an existing file), run with `go test -race -count=1 -run '^TestScratch' ./<pkg>/`; delete it afterwards. For input-space claims, a `FuzzScratch(f *testing.F)` target run with `go test -run '^$' -fuzz '^FuzzScratch$' -fuzztime 30s ./<pkg>/` finds a minimal counterexample and writes it under `testdata/fuzz/` (delete that too). For timing and goroutine-leak claims, `testing/synctest` (Go 1.25+ floor) makes them deterministic; a race needs `-race` and enough iterations (`-count=100`). For a claim about types, gopls hover or a scratch assignment that fails to compile shows what the compiler infers. Never commit the reproducer.
