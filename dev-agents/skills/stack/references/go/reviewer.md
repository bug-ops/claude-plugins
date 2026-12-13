# Go — Code Review Rules

## Checklist Additions

### Error Handling
- [ ] Every returned error handled or returned; no `_ =` without a comment stating why it cannot matter?
- [ ] Errors wrapped with context and `%w`; compared with `errors.Is`/`errors.As`/`errors.AsType`, never `==` on a wrapped error or `err.Error()` matching?
- [ ] No `return nil, nil`; no typed `nil` pointer returned as an interface?
- [ ] Resources released with `defer` right after acquisition (bodies, rows with `rows.Err()`, files, tickers); no `defer` inside a loop?
- [ ] No `panic` for input or I/O failures; no `log.Fatal`/`os.Exit` outside `main`?

### Type Safety
- [ ] Ids and unit-bearing values are defined types; types with an invariant have unexported fields and a validating constructor?
- [ ] No `any`, `interface{}`, or `map[string]any` in a domain signature, field, or map value; generics with the narrowest constraint instead?
- [ ] Type assertions in comma-ok form or a type switch only?
- [ ] Enums have an invalid zero value; switches over enums and sealed interfaces list every member without relying on `default`?
- [ ] External data decoded into tagged wire structs with unknown fields rejected, then passed through the domain constructor?
- [ ] No `reflect` or `unsafe` in domain code; `unsafe` carries its invariant comment ([Markers](toolchain.md#markers-and-comment-syntax))?
- [ ] No new `//nolint` without a linter name and reason; no loosened `.golangci.yml` (disabled linters, lowered settings, new `exclusions`)?

### Concurrency
- [ ] Every goroutine has an owner that waits for it and a stop path; concurrency over collections is bounded?
- [ ] Blocking calls take `ctx` as the first parameter and pass it on; no context in a struct field?
- [ ] Shared state guarded by a mutex or owned by one goroutine; no struct with a mutex copied by value; tests run with `-race`?
- [ ] Channel sends and receives that can block are in a `select` with `<-ctx.Done()`; only the sender closes?

### Safety & Security
- [ ] SQL built with placeholders, never `fmt.Sprintf`; `exec.Command` with an argument list, never `sh -c` with input?
- [ ] Paths from input opened through `os.Root` or checked against a base directory; archives extracted with that check?
- [ ] `html/template` for HTML, never `text/template`; no `template.HTML` on untrusted text?
- [ ] `http.Client` with `Timeout`; `http.Server` with `ReadHeaderTimeout`; request bodies limited with `http.MaxBytesReader`?
- [ ] `crypto/rand` for secrets, never `math/rand` or `math/rand/v2`; no `InsecureSkipVerify: true`; no secret in source, logs, or error messages?
- [ ] Change touches TLS, key exchange, signatures, encryption, tokens, or a module that provides them: no `CurvePreferences` that drops `tls.X25519MLKEM768`, no `tlsmlkem=0`, no classical-only token library added, every remaining `PQC gap` reported ([toolchain.md](toolchain.md#post-quantum-cryptography))?

### Testing
- [ ] No `t.Skip` without a linked issue, no build tag that hides a test from the default run?
- [ ] Table-driven tests call `t.Parallel()` only when they share no state; golden-file changes reviewed line by line?

### Formatting
- 🔵 NITPICK formatting findings are fixed by running the project's formatter (`golangci-lint fmt`, or `gofmt -w .`).

## Modern Language Review

Run `go fix -diff ./...` (Go 1.26+) on the touched packages: its modernizers list rewrites the `go` directive allows, and the `modernize` linter reports the same. Flag 🟢 SUGGESTION where a feature allowed by the floor replaces a workaround ([Language Features by Version](toolchain.md#language-features-by-version)): `any` instead of `interface{}`, `min`/`max`/`clear`, `slices` and `maps` functions instead of hand-written loops, `for i := range n`, `strings.Cut`, `errors.Join`, `cmp.Or`, `sync.OnceValue`, `atomic.Int64` instead of `atomic.AddInt64` on a bare field, iterators (`iter.Seq`, `slices.Collect`, `maps.Keys`), `http.ServeMux` method patterns, `os.Root`, `t.Context`, `b.Loop`, `omitzero`, `wg.Go`, `errors.AsType`, `new(expr)`, generic methods. Respect the version policy — never suggest a feature or API the declared floor does not support.

## Go-Specific Review Points

### Unchecked Type Assertion

```go
// 🔴 CRITICAL: panics on any other dynamic type, and the compiler cannot see it
// ❌ BAD
user := v.(User)

// ✅ GOOD
user, ok := v.(User)
if !ok {
	return fmt.Errorf("decode user: unexpected type %T", v)
}
```

### Ignored Error

```go
// 🔴 CRITICAL: a failed write is reported as success
// ❌ BAD
f, _ := os.Create(path)
f.Write(data)
f.Close()

// ✅ GOOD
f, err := os.Create(path)
if err != nil {
	return fmt.Errorf("create %s: %w", path, err)
}
if _, err := f.Write(data); err != nil {
	return errors.Join(fmt.Errorf("write %s: %w", path, err), f.Close())
}
return f.Close()
```

### Typed Nil Interface

```go
// 🔴 CRITICAL: the returned error is never nil, so every call looks like a failure
// ❌ BAD
func validate(o Order) error {
	var verr *ValidationError
	if o.Total() < 0 {
		verr = &ValidationError{Field: "total"}
	}
	return verr
}

// ✅ GOOD
func validate(o Order) error {
	if o.Total() < 0 {
		return &ValidationError{Field: "total"}
	}
	return nil
}
```

### Non-Exhaustive Switch

```go
// 🟡 IMPORTANT: a new state silently takes the default branch
// ❌ BAD
switch s := state.(type) {
case Paid:
	return "Paid (" + s.Receipt + ")"
default:
	return "Awaiting payment"
}

// ✅ GOOD
switch s := state.(type) {
case Paid:
	return "Paid (" + s.Receipt + ")"
case Pending:
	return "Awaiting payment"
}
panic(fmt.Sprintf("billing: unhandled PaymentState %T", state))
```

### Goroutine Leak and Unbounded Goroutines

```go
// 🔴 CRITICAL: one goroutine per item, errors lost, and a slow item blocks forever after the caller returns
// ❌ BAD
results := make(chan Result)
for _, item := range items {
	go func() { results <- process(item) }()
}
return <-results, nil

// ✅ GOOD
g, ctx := errgroup.WithContext(ctx)
g.SetLimit(maxWorkers)
results := make([]Result, len(items))
for i, item := range items {
	g.Go(func() error {
		r, err := process(ctx, item)
		if err != nil {
			return fmt.Errorf("process item %d: %w", i, err)
		}
		results[i] = r
		return nil
	})
}
if err := g.Wait(); err != nil {
	return nil, err
}
return results, nil
```

The per-iteration loop variables in the GOOD form need a `go` directive of 1.22 or later.

### Comment Hygiene

```go
// 🟢 SUGGESTION: Redundant comment and a doc comment that repeats the name
// ❌ BAD
// Increment the retry counter by one.
retries++

// Add adds a and b.
func Add(a, b Cents) Cents {
	return a + b
}

// ✅ GOOD
retries++

// Add returns the sum of two amounts, capped at MaxAmount.
func Add(a, b Cents) Cents {
	return min(a+b, MaxAmount)
}
```

## Tools

```bash
go vet ./...                       # Compiler-adjacent analyzers
golangci-lint run                  # Lint baseline (init.md#lint-baseline)
golangci-lint fmt --diff           # Formatting (or: test -z "$(gofmt -l .)")
go fix -diff ./...                 # Modernizations the go directive allows (Go 1.26+)
go mod tidy -diff                  # Module hygiene
govulncheck ./...                  # Reachable vulnerabilities
gorelease -base=<last-release-version> # Public API breakage (published modules)
```

The language server answers review questions without a run: hover for an inferred type or a method set, find references for the callers of a changed signature, and go to implementation for every implementor of a changed interface ([toolchain.md](toolchain.md#language-server)).
