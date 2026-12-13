# Go — Developer Rules

## Code Quality Requirements

**Every exported identifier**: clear single responsibility, a doc comment that starts with its name ([Documentation Conventions](toolchain.md#documentation-conventions)), at least one test.

**Types first**:
- Model ids and unit-bearing values as defined types (`type OrderID string`, `type Cents int64`), never bare `string`/`int` and never an alias; convert from the raw value only at the boundary that reads it.
- Model domain values as structs with unexported fields and a validating constructor `NewX(...) (X, error)` (see `architect.md`); no exported fields on a type with an invariant.
- Model alternatives as a sealed interface (`//sumtype:decl`) or a typed constant set whose zero value is `Unknown`; switch over them exhaustively — every variant listed, `default` does not count. A type switch over a sealed interface ends with a `panic` naming the unhandled type only after every variant is listed.
- Generics over `any`: a function that works for several types takes a type parameter with the narrowest constraint; `[]any`, `map[string]any`, and `interface{}` never cross a function boundary in the domain.
- Type assertions only in the comma-ok form or a type switch; errors through `errors.As` / `errors.AsType` (Go 1.26+).
- External data (request bodies, files, env vars, queue messages, database rows) decodes into a tagged wire struct with unknown fields rejected, then goes through the domain constructor. Never `map[string]any` for JSON of known shape.
- Return copies or iterators (`slices.Clone`, `maps.Clone`, `slices.Values`) from accessors, never the backing slice or map of a field; copy slices and maps a constructor receives when the caller could still mutate them.
- A function that returns an interface returns a literal `nil` on the no-value path, never a typed `nil` pointer. Never `return nil, nil`: return a value or an error, or `(T, bool)` for an absent result.
- Initialize maps in constructors; a struct whose zero value would hold a `nil` map is not usable without its constructor and documents that.
- Pointer or value receivers: one kind per type (`recvcheck`); pointer receivers when a method mutates or the type holds a `sync.Mutex`.

**Error handling**:
- Handle or return every error; `_ = f()` needs a comment stating why the error cannot matter (`errcheck` with `check-blank`).
- Wrap with context at each layer: `fmt.Errorf("load order %s: %w", id, err)`. `%w` exposes the cause to `errors.Is`/`errors.As`; use `%v` only to hide it deliberately.
- Compare with `errors.Is` and `errors.As`; never `==` on a possibly wrapped error, never `err.Error()` string matching.
- Sentinel errors `var ErrX = errors.New("...")`, typed errors `type XError struct{...}` with a pointer-receiver `Error()`; error strings are lower-case without trailing punctuation.
- Several independent failures combine with `errors.Join`; a deferred `Close` error on a writable file joins into the named return error instead of being dropped.
- Release resources with `defer` right after acquisition succeeds (`defer resp.Body.Close()`, `defer rows.Close()`, then check `rows.Err()`); a `defer` inside a loop runs at function exit — move the loop body into a function.
- No `panic` for input or I/O failures; no `log.Fatal` or `os.Exit` outside `main`.

**Concurrency rules**:
- Every blocking or I/O function takes `ctx context.Context` as its first parameter and passes it on; never `context.Background()` or `context.TODO()` below `main` and tests.
- Every goroutine has an owner that waits for it (`errgroup`, `wg.Go` on Go 1.25+) and a stop path (`<-ctx.Done()`, a closed channel). No goroutine whose result nobody reads.
- Bound concurrency over collections: `errgroup.Group.SetLimit(n)` or a semaphore, never one goroutine per element of user-sized input.
- Every channel send and receive that can block sits in a `select` with `<-ctx.Done()`; the sender closes the channel, never the receiver.
- Shared state is guarded by a `sync.Mutex` declared next to the fields it protects, or owned by one goroutine; `atomic.Int64` and the other atomic types for single values. Never copy a struct holding a mutex (`go vet` `copylocks`).
- Every network call has a deadline: an `http.Client` with `Timeout` or a request context with a deadline, never `http.Get` or `http.DefaultClient`; requests built with `http.NewRequestWithContext` (`noctx`).
- Lazy initialization goes through `sync.OnceValue` / `sync.OnceValues`.

## DRY Extraction Targets

- Same logic in 2+ places → shared function in the package that owns the concept, not a `util` package
- Same function body for several types → one generic function with a constraint
- Same sentinel or error type in 2+ packages → the package that owns the failure, imported by the others
- Same test setup repeated → a helper with `t.Helper()` in a `_test.go` file, or a table-driven test
- Same validation/parsing pattern → one domain constructor

## Incremental Verification

gopls reports compiler and vet diagnostics after each edit ([toolchain.md](toolchain.md#language-server)): fix them before the next edit. After each function, type, or file run `go build ./...` and `go vet` on the package, and its tests with `go test -race -run '<TestName>' ./<pkg>/`. Run `golangci-lint run ./<pkg>/...` before handing off; the full check suite from [Commands](toolchain.md#commands) is the gate.

## Never Weaken Checks — Go Forms

- Do not `t.Skip`, delete, or loosen a failing test; do not add a build tag that keeps a test file out of the default run
- Do not add `//nolint` to silence a finding; the only accepted form is `//nolint:<linter> // <reason>` for a finding you have proven wrong ([Type Safety Policy](toolchain.md#type-safety-policy))
- Do not disable a linter, lower a setting, or add an `exclusions` rule in `.golangci.yml`
- Do not discard errors with `_ =`, an empty `if err != nil {}` branch, or a `recover()` that drops the panic
- Do not replace a type with `any`, add an unchecked type assertion, or reach for `reflect`/`unsafe` to get past a compiler error
- Do not remove `-race` from a test run, raise a timeout to hide a race or deadlock, or lower a coverage threshold
- Do not update golden files to make a failing test pass without confirming the new output is correct

## Dependencies Added

In the handoff list module path, version, whether it is a direct `require` or a `tool` directive, the packages you import from it, and reason. Add with `go get <module>@<version>`, then `go mod tidy`; the `go.mod` and `go.sum` change goes in the same commit. Prefer the standard library and `golang.org/x/...`; a module whose `go` directive is above the project's floor cannot be added without raising the floor — say so instead.

A module or standard-library API that provides cryptography (TLS, key exchange, signatures, encryption, tokens) is added or bumped only with the checks in [toolchain.md](toolchain.md#post-quantum-cryptography) passing. A gap you cannot close goes into the handoff as a `PQC gap` with a `security` Follow-up.

## Anti-patterns

- `any`, `map[string]any`, or `interface{}` in a domain signature; `v.(T)` without the comma-ok form
- An ignored error; `err != nil` checked and then the wrong variable returned (`nilerr`)
- `return nil, nil`; a typed `nil` pointer returned as an interface
- Exported fields on a type with an invariant; `iota` enums whose zero value is a valid member
- `switch` over an enum or sealed interface with a `default` in place of the missing cases
- A goroutine with no owner or stop path; `time.Sleep` for synchronization; an unbuffered channel send nobody receives
- `http.Get`, `http.DefaultClient`, or an `http.Client` without `Timeout`; a response body not closed
- `context.Context` in a struct field; `context.Background()` inside a request path
- `defer` inside a loop; `rows.Err()` not checked after iteration
- Returning a field's slice or map directly; `append` to a slice the caller still holds
- `time.Time` compared with `==`; `time.Now()` called inside domain logic instead of an injected clock
- `fmt.Print*` or `log.Print*` left in library code instead of the project's logger (`slog`)
- New code on `math/rand` for secrets, a classical-only token library, or a `tls.Config` whose `CurvePreferences` drops `tls.X25519MLKEM768`
