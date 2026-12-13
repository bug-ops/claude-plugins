# Go — Testing Rules

Test code is Go code: it builds with the same `go` directive, passes `go vet`, and runs under the [Lint Baseline](init.md#lint-baseline), which relaxes only `forcetypeassert`, `gosec`, and `noctx` in `_test.go` files. A test that needs a newer language feature or API than the floor raises the floor or waits.

## Tools

Use what the repo configures; for new setups the standard library is enough.

- Runner: `go test` (the tests command in `toolchain.md`: `-race -shuffle=on`); `gotestsum` only as a formatter over `go test -json` where the repo uses it. Never introduce a second runner.
- Assertions: follow the project. The standard library (`if got != want { t.Errorf(...) }`) with `github.com/google/go-cmp/cmp` for diffs of structs, slices, and maps (`cmp.Diff(want, got)`; `protocmp.Transform()` for protobuf messages); `testify` (`require` for preconditions that stop the test, `assert` for independent checks) only where the module already depends on it. One style per package.
- Parametric tests: table-driven tests with `t.Run` subtests.
- Time and concurrency: `testing/synctest` (Go 1.25+): `synctest.Test`, `synctest.Wait`, `synctest.Sleep` (Go 1.27+); never real sleeps.
- HTTP: `net/http/httptest` — `httptest.NewRecorder` for a handler, `httptest.NewServer` for a client, `httptest.NewTestServer(t, handler)` (Go 1.27+) for an in-memory server that works inside a `synctest` bubble.
- Property tests: native fuzzing (`testing.F`, `go test -fuzz`).
- Coverage: `go test -coverprofile=cover.out -coverpkg=./... ./...`, read with `go tool cover -func=cover.out` or `-html=cover.out -o .local/cover.html`; integration binaries with `go build -cover` and `GOCOVERDIR` (see Coverage).
- Containers: `testcontainers-go` or a compose file the test job starts, behind a build tag.
- Mocks: hand-written fakes behind small interfaces. `gomock` (`go.uber.org/mock`) or `mockery` only where the repo already generates mocks with them.
- Goroutine leaks: `go.uber.org/goleak` (`goleak.VerifyTestMain(m)`) where the repo uses it.
- Benchmarks: `testing.B` with `b.Loop` (Go 1.24+), compared with `benchstat` ([performance.md](performance.md)).

Flags that matter (`go help testflag`):

| Flag | Use |
|------|-----|
| `-race` | Data race detector; always on in CI and before a handoff |
| `-shuffle=on` | Random order of tests and benchmarks; the seed is printed (`-test.shuffle <seed>`); rerun with `-shuffle=<seed>` |
| `-count=1` | Bypass the test result cache; `-count=N` repeats a flaky test N times |
| `-run`, `-skip` | Regexps over test names, `/` separates subtest levels: `-run '^TestParse$/^missing_at$'` |
| `-short` | Tests call `testing.Short()` and skip slow work |
| `-timeout` | Per-binary deadline (default 10m); on expiry the binary panics and prints every goroutine |
| `-failfast` | Stop after the first failure |
| `-parallel N` | Cap on `t.Parallel` tests running at once (default `GOMAXPROCS`) |
| `-tags` | Build tags, for tagged integration tests |
| `-json` | Machine-readable events (Go 1.27 adds an `OutputType` field to output lines) |

## Test Layout

- Tests sit next to the code: `orders.go` → `orders_test.go`, in the same directory.
- White-box tests use `package orders`; black-box tests use `package orders_test` and see only the exported API. Prefer `orders_test` for tests of the public contract; an `export_test.go` in `package orders` may expose an internal for those tests and is compiled only under `go test`.
- Fixtures go to `testdata/` (the build ignores it); golden files to `testdata/<test>.golden`.
- Shared helpers in a `_test.go` file of the package, or in an `internal/testutil` package when several packages need them; helpers take `t testing.TB` and call `t.Helper()` first.
- Integration and end-to-end tests are guarded by a build tag (`//go:build integration` on the first line), so `go test ./...` stays hermetic and fast.

**Acceptance tests** (dedicated test files the developer never edits): `<feature>_acceptance_test.go` in `package <pkg>_test`. Acceptance tests against a new function need signature stubs first: the function with its full signature, its doc comment, and the body `panic("TODO(#<issue>): not implemented")`, so `go build`, `go vet`, and the lint pass and the test fails at the stub.

**Naming**: `Test<Function>` or `Test<Type>_<Method>`; the scenario is the subtest name (`TestDivide/by_zero`). Examples are `Example<Function>`, fuzz targets `Fuzz<Function>`, benchmarks `Benchmark<Function>`.

```go
// calc/calc.go
package calc

import "errors"

// ErrDivisionByZero is returned by Divide when the divisor is zero.
var ErrDivisionByZero = errors.New("division by zero")

// Add returns the sum of a and b.
func Add(a, b int) int { return a + b }

// Divide returns a divided by b, or ErrDivisionByZero.
func Divide(a, b float64) (float64, error) {
	if b == 0 {
		return 0, ErrDivisionByZero
	}
	return a / b, nil
}
```

```go
// calc/calc_test.go
package calc_test

import (
	"errors"
	"testing"

	"example.com/shop/calc"
)

func TestAdd(t *testing.T) {
	t.Parallel()
	if got := calc.Add(2, 3); got != 5 {
		t.Errorf("Add(2, 3) = %d, want 5", got)
	}
}

func TestDivide_ByZero(t *testing.T) {
	t.Parallel()
	if _, err := calc.Divide(10, 0); !errors.Is(err, calc.ErrDivisionByZero) {
		t.Fatalf("Divide(10, 0) error = %v, want %v", err, calc.ErrDivisionByZero)
	}
}
```

Table-driven tests name every case, run it as a subtest, and say what was called, what came back, and what was wanted:

```go
func TestParseEmail(t *testing.T) {
	t.Parallel()
	tests := []struct {
		name    string
		raw     string
		wantErr error
	}{
		{name: "plain", raw: "a@example.com"},
		{name: "missing at", raw: "no-at-sign", wantErr: orders.ErrInvalidEmail},
		{name: "too long", raw: "a@" + strings.Repeat("x", 254), wantErr: orders.ErrInvalidEmail},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			t.Parallel()
			got, err := orders.ParseEmail(tt.raw)
			if !errors.Is(err, tt.wantErr) {
				t.Fatalf("ParseEmail(%q) error = %v, want %v", tt.raw, err, tt.wantErr)
			}
			if err == nil && got.String() != tt.raw {
				t.Errorf("ParseEmail(%q) = %q, want %q", tt.raw, got, tt.raw)
			}
		})
	}
}
```

- From Go 1.22 each iteration has its own `tt`; the `tt := tt` copy is obsolete (`go fix` removes it).
- `t.Fatal`/`t.Fatalf` stop the current (sub)test; `t.Error`/`t.Errorf` record and continue. Use `Fatal` when later checks would be meaningless.
- `got` before `want` in messages, `want` first in `cmp.Diff(want, got)` with the message `mismatch (-want +got)`.

### Test Lifecycle Helpers

| Helper | Use |
|--------|-----|
| `t.Parallel()` | Run alongside other parallel tests; call it first in the test and in each subtest |
| `t.Cleanup(f)` | Teardown that runs after the test and its subtests, in reverse order; prefer it to `defer` in helpers |
| `t.Context()` (Go 1.24+) | A context canceled just before cleanups run; pass it to the code under test instead of `context.Background()` |
| `t.TempDir()` | A directory removed after the test; never a fixed path under `/tmp` |
| `t.Setenv(k, v)` | Set an env var for the test and restore it; panics in a parallel test |
| `t.Chdir(dir)` (Go 1.24+) | Change the working directory and restore it; panics in a parallel test |
| `t.ArtifactDir()` (Go 1.26+) | A directory for output files kept with `go test -artifacts` |
| `t.Output()`, `t.Attr(k, v)` (Go 1.25+) | A writer into the test log; a key-value attribute in the `-json` stream |
| `TestMain(m *testing.M)` | Package-wide setup only (a container for the package, `goleak`); it may simply return after `m.Run()`, the binary then exits with its result |

Golden files: compare against `testdata/<name>.golden` and rewrite it under a flag the package defines:

```go
var update = flag.Bool("update", false, "rewrite golden files")

func TestRender(t *testing.T) {
	got := render(loadFixture(t, "order.json"))
	golden := filepath.Join("testdata", t.Name()+".golden")
	if *update {
		if err := os.WriteFile(golden, got, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	want, err := os.ReadFile(golden)
	if err != nil {
		t.Fatal(err)
	}
	if diff := cmp.Diff(string(want), string(got)); diff != "" {
		t.Errorf("render mismatch (-want +got):\n%s", diff)
	}
}
```

Run `go test ./<pkg> -update` on that package only (packages without the flag reject it) and read the diff of the golden file before committing it.

## Type-Guaranteed Inputs

The compiler proves these, so they get no runtime test: an argument of the wrong type, a missing argument or return value, a plain `string` where a defined type is required (from a typed variable; an untyped constant still converts implicitly), a method missing from an interface implementation, an unexported field set from another package. With the [Lint Baseline](init.md#lint-baseline), a missing case in a `switch` over an enum or a sealed interface is a gate failure too (`exhaustive`, `gochecksumtype`).

- Test a defined type's validation once, at its constructor (`NewEmail`, `ParseOrderID`); functions taking the result do not re-test invalid values.
- Variants handled by one `case` share a test; give a variant its own test only when its branch differs.
- No tests for struct field assignment, getters that return a field, or `String()` methods generated by `stringer`.
- Go proves less than Rust: every type has a zero value any package can create (`orders.Email{}`), pointers, maps, slices, interfaces, and channels can be `nil`, and an `int` can be negative. When a type documents that its zero value fails safe, test the zero value once. A function that accepts a pointer or an interface the caller may pass as `nil` tests that path or documents that it panics.
- Trust boundaries keep their runtime tests: JSON and protobuf decoding, request bodies, `flag` and env parsing, files, database rows, and the public API of a published library. Test the decoder and constructor there with every invalid class (unknown field, wrong type, missing field, duplicate name, invalid UTF-8).
- A value built through `reflect`, `unsafe`, or a `//nolint:forcetypeassert` assertion to reach an "impossible" branch tests the escape hatch, not the code.

## Integration Tests

```go
//go:build integration

package orders_test

func TestOrderLifecycle(t *testing.T) {
	ctx := t.Context()
	db := testdb.Start(t) // starts a container, registers t.Cleanup to stop it
	svc := orders.NewService(orders.NewPostgresStore(db))

	id, err := svc.Create(ctx, orders.NewOrderInput{Email: "test@example.com"})
	if err != nil {
		t.Fatalf("Create: %v", err)
	}
	got, err := svc.Get(ctx, id)
	if err != nil {
		t.Fatalf("Get(%s): %v", id, err)
	}
	if got.Email().String() != "test@example.com" {
		t.Errorf("Get(%s).Email() = %q, want %q", id, got.Email(), "test@example.com")
	}
}
```

Run with `go test -race -tags integration ./...`; CI has a job for it, otherwise the tag hides the tests forever. Real databases and brokers come from `testcontainers-go` or a compose file the job starts, never from a developer's machine state. Each test creates its own schema, database, or key prefix so parallel tests do not share rows.

## Concurrency and Time Tests

`testing/synctest` (Go 1.25+) runs a function in a bubble with a fake clock: time advances only when every goroutine in the bubble is durably blocked, so a 30-minute timeout takes no wall time and the outcome does not depend on scheduling.

```go
func TestSession_ExpiresAfter30Minutes(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s := auth.NewSession(time.Now())
		time.Sleep(29 * time.Minute)
		if s.Expired(time.Now()) {
			t.Fatal("session expired after 29m, want valid")
		}
		time.Sleep(time.Minute)
		if !s.Expired(time.Now()) {
			t.Fatal("session valid after 30m, want expired")
		}
	})
}

func TestWorker_StopsOnCancel(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ctx, cancel := context.WithCancel(t.Context())
		done := make(chan struct{})
		go func() { worker.Run(ctx); close(done) }()
		cancel()
		synctest.Wait() // every goroutine in the bubble is blocked or finished
		select {
		case <-done:
		default:
			t.Fatal("worker still running after cancel")
		}
	})
}
```

- Blocking on channels created in the bubble, `time.Sleep`, `sync.Cond.Wait`, and `sync.WaitGroup.Wait` (when `Add` or `Go` ran in the bubble; not on a `var wg sync.WaitGroup` package variable) is durable; a `sync.Mutex`, real network I/O, and system calls are not. Use `net.Pipe` or `httptest.NewTestServer(t, handler)` (Go 1.27+, in-memory, closed at cleanup; never call `Start` on it) for network code inside a bubble.
- `synctest.Sleep(d)` (Go 1.27+) is `time.Sleep(d)` followed by `synctest.Wait()`.
- `synctest.Test` waits for every goroutine in the bubble to exit; when they are all blocked for good, the test fails as a deadlock, which makes it a leak check too.
- Below Go 1.25, inject a clock interface (`Now() time.Time`, `After(d) <-chan time.Time`) and drive a fake; never real sleeps.
- Every wait outside a bubble has a deadline (`t.Context()` plus `context.WithTimeout`, a `select` with `time.After`), so a hang fails instead of stalling CI until `-timeout`.
- `t.Fatal`, `t.FailNow`, and `t.SkipNow` only from the test goroutine (`go vet` `testinggoroutine`); other goroutines report with `t.Error` or send the error back on a channel.

## Test Doubles — Fakes over Mocks

Define a small interface where it is consumed and pass an in-memory fake. Never swap a package-level variable or function to reach a branch.

```go
// orders/service.go
type UserStore interface {
	FindUser(ctx context.Context, id UserID) (User, error)
}

// orders/fake_test.go
type memUserStore struct {
	users map[orders.UserID]orders.User
}

var _ orders.UserStore = (*memUserStore)(nil)

func (s *memUserStore) FindUser(_ context.Context, id orders.UserID) (orders.User, error) {
	u, ok := s.users[id]
	if !ok {
		return orders.User{}, orders.ErrUserNotFound
	}
	return u, nil
}

func newTestUser(t testing.TB, id, email string) orders.User {
	t.Helper()
	u, err := orders.NewUser(orders.UserID(id), email)
	if err != nil {
		t.Fatalf("NewUser(%q, %q): %v", id, email, err)
	}
	return u
}

func TestService_Email(t *testing.T) {
	t.Parallel()
	u := newTestUser(t, "u-1", "test@example.com")
	svc := orders.NewService(&memUserStore{users: map[orders.UserID]orders.User{u.ID(): u}})
	got, err := svc.Email(t.Context(), u.ID())
	if err != nil {
		t.Fatal(err)
	}
	if got != u.Email() {
		t.Errorf("Email(%s) = %q, want %q", u.ID(), got, u.Email())
	}
}
```

- `var _ Interface = (*fake)(nil)` makes the compiler verify that the fake still satisfies the interface.
- Build test data through the domain constructors in a `t.Helper()` factory; never a struct literal that skips the constructor's invariant.
- Where the repo generates mocks (`gomock`, `mockery`), regenerate them with the repo's `go generate` step after an interface change and assert outcomes, not only call expectations.

HTTP at the transport boundary: point the client under test at an `httptest.Server` whose handler fails the test on an unexpected request.

```go
func TestClient_FetchUser(t *testing.T) {
	t.Parallel()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/users/1" {
			t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"id":"1","email":"test@example.com"}`) // test server; write error surfaces in the client
	}))
	t.Cleanup(srv.Close)

	c := api.NewClient(srv.URL, srv.Client())
	u, err := c.FetchUser(t.Context(), "1")
	if err != nil {
		t.Fatal(err)
	}
	if u.Email != "test@example.com" {
		t.Errorf("FetchUser(1).Email = %q, want %q", u.Email, "test@example.com")
	}
}
```

Handlers are tested with `httptest.NewRequestWithContext` (Go 1.23+) and `httptest.NewRecorder`, without a listener.

## Fuzzing

```go
func FuzzParseEmail(f *testing.F) {
	f.Add("a@example.com")
	f.Add("")
	f.Add("a@@b")
	f.Fuzz(func(t *testing.T, raw string) {
		e, err := orders.ParseEmail(raw)
		if err != nil {
			if !errors.Is(err, orders.ErrInvalidEmail) {
				t.Fatalf("ParseEmail(%q) error = %v, want ErrInvalidEmail", raw, err)
			}
			return
		}
		if e.String() != raw {
			t.Errorf("ParseEmail(%q).String() = %q, want round trip", raw, e)
		}
	})
}
```

- `go test` runs the seed corpus (`f.Add` values and files in `testdata/fuzz/Fuzz<Name>/`) as ordinary tests. `go test -run '^$' -fuzz '^FuzzParseEmail$' -fuzztime 60s ./orders` fuzzes; `-fuzz` must match exactly one target in one package.
- A failing input is written to `testdata/fuzz/FuzzParseEmail/<hash>`: commit it, it is the regression test. The generated corpus lives in `$(go env GOCACHE)/fuzz` and stays out of the repo.
- Properties worth fuzzing: never panics, round trips (`Parse(Format(x)) == x`), only the documented error, agreement with a simple reference implementation.
- Fuzz arguments are limited to `string`, `[]byte`, numeric types, `bool`, and `rune`; build structured input from them inside the target.
- Fuzzing is a long-running local or nightly job, not part of every `go test` run.

## Compile-Time Checks

For interfaces, generic constraints, and sealed types of a library, assertions the compiler evaluates live in a `_test.go` file:

```go
var (
	_ orders.Store       = (*orders.PostgresStore)(nil) // implements the interface
	_ fmt.Stringer       = orders.StatusPaid            // a value type, not only its pointer
	_ orders.Event       = orders.Paid{}                // member of the sealed interface
	_ = orders.Sum[orders.Cents]                        // instantiates under the constraint
)
```

- A guarantee that rests on code not compiling (a sealed interface rejecting an outside type, a constraint rejecting a type) has no harness in the standard toolchain. When it is part of a published API, keep a fixture package under `testdata/compilefail/<case>/` (ignored by `./...`) and a test that runs `go build ./testdata/compilefail/<case>` and asserts the build fails with the expected message; otherwise the review checks it.
- Exhaustiveness is the linter's job (`exhaustive`, `gochecksumtype`), not a test's.

## Examples

`Example` functions in `example_test.go` (`package <pkg>_test`) are documentation and tests: `go test` runs every example with an `// Output:` (or `// Unordered output:`) comment and compares stdout. An example without one compiles but does not run. Names bind to the documented symbol: `ExampleParseEmail`, `ExampleOrder_Total`, `ExampleParseEmail_invalid` (lower-case suffix). `go vet` `tests` reports a name that matches nothing.

## End-to-End Tests

- CLI: build the binary once in `TestMain` (`go build -o` into an `os.MkdirTemp` directory, `-cover` for coverage), run it with `exec.CommandContext(t.Context(), bin, args...)`, and assert on exit code, stdout, and stderr. A `run(ctx, args, stdin, stdout, stderr) error` function behind `main` makes most of it an in-process test.
- HTTP service: build the server from the same constructor `main` uses and serve it through `httptest.NewServer` (or `NewTestServer`), then drive it with the real client; the deployment shape gets the built binary on a test port.
- Browser flows: Playwright from the repo's frontend toolchain, or `chromedp` where the repo uses it; never fixed sleeps.
- Each test sets up its own state; no ordering between tests (`-shuffle=on` proves it).

## Coverage

```bash
go test -race -coverprofile=.local/cover.out -coverpkg=./... ./...   # whole-module coverage, tests in any package count
go tool cover -func=.local/cover.out | tail -1                       # total
go tool cover -html=.local/cover.out -o .local/cover.html            # per-line view

go build -cover -o .local/testing/bin/app ./cmd/app                  # integration binary with coverage counters
GOCOVERDIR=.local/covdata .local/testing/bin/app <args>              # each run writes counter files (the directory must exist)
go tool covdata percent -i=.local/covdata                            # per-package percentages
go tool covdata textfmt -i=.local/covdata -o .local/integration.out  # same format as -coverprofile
```

Without `-coverpkg`, a package's coverage counts only its own tests. A coverage threshold, when the project keeps one, is enforced in CI and never lowered to pass.

## Benchmarks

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

`b.Loop` (Go 1.24+) excludes the setup above it and keeps the loop body from being optimized away; below 1.24 use `for range b.N` after `b.ResetTimer()`. Run with `go test -run '^$' -bench . -count 10` and compare with `benchstat` ([performance.md](performance.md)).

## DRY in Tests

- Repeated cases → one table; repeated setup → a `t.Helper()` function that registers its own `t.Cleanup`
- One fake per interface, one factory per domain type, in the package's `_test.go` files or `internal/testutil`
- One container per package (`TestMain`) when tests can isolate by schema or key prefix

## Redundancy Audit Commands

| Step | Command |
|------|---------|
| Enumerate the suite | `go test -list '.*' ./...` (top-level tests, benchmarks, fuzz targets, examples; subtests are not listed) |
| Unit-test sweep scope | the touched package's `_test.go` files plus test files that import it (`rg -l '"<module>/<path>"' --glob '*_test.go'`) |
| Coverage diff | `go test -coverprofile=all.out -coverpkg=./... ./<pkg>` twice, the second time with `-skip '^<SuspectedTest>$'`; compare `go tool cover -func` totals and the lines of the touched file |
| Per-test timing | `go test -json ./... \| jq -r 'select(.Action=="pass" and .Test) \| "\(.Elapsed) \(.Package) \(.Test)"' \| sort -rn \| head -20` |
| Slow-test quarantine | `if testing.Short() { t.Skip("slow: <reason>") }` with `-short` in the default run and a nightly job without it, or a build tag with its own CI job; never a bare `t.Skip` |

Go forms of the redundancy types: type-guaranteed tests re-check a defined type's invalid values in its consumers or test that a struct literal holds its fields; placeholders are `func TestSmoke(t *testing.T) {}`, a test with no failure path, a `t.Log` with no check; stdlib tests assert `append`, `strings`, or `encoding/json` behaviour; mock self-tests assert only that a `gomock` expectation was met; parametric duplicates collapse into one table; a unit case already inside a fuzz target's seed corpus with the same assertion is overlap. Oversized golden files (a whole response where two fields matter) count as oversized fixtures.

Report example:

```
orders/parse_test.go
  L88 — `TestParse_EmptyInput` [exact duplicate]
    Duplicate of the "blank" case of `TestParse` (L74), same input "" and same assertion.
    Recommendation: drop; keep the table case.

  L120..L170 — `TestParseInt1` … `TestParseIntMax` [parametric duplicate]
    Six tests differing only in input values.
    Recommendation: collapse into one table-driven test with named cases.

orders/service_integration_test.go
  L40 — `TestCreateThenGet` [subset duplicate]
    Subset of `TestOrderLifecycle` (L95), which asserts create→get→update→delete.
    Recommendation: drop.
```

## Mutation Testing

Run on the changed code only; a mutation score shows whether the tests detect faults, which coverage does not. Needs Gremlins (`github.com/go-gremlins/gremlins`): run it only when the `gremlins` binary is on `PATH` or a `tool` dependency of the module (`go tool gremlins`); otherwise report mutation testing as unavailable and never install tools or edit `go.mod`.

```bash
gremlins unleash --diff origin/main -o .local/gremlins.json     # mutants in code changed since the base branch
gremlins unleash --diff origin/main --tags integration          # when the covering tests are tagged
```

- Statuses: `KILLED` (caught), `LIVED` (surviving mutant), `NOT COVERED` (no test reaches the line), `TIMED OUT`, `NOT VIABLE` (does not compile; ignored).
- Exit code 0 does not mean every mutant was killed unless `--threshold-efficacy` is set; read the statuses.
- Report each `LIVED` and `NOT COVERED` mutant in changed code as a finding (file, line, the mutation, the assertion that is missing). Delete the JSON report after the run.

## Anti-patterns

- `time.Sleep` to wait for a goroutine or a timer instead of `synctest`, a channel, or a deadline-bound wait
- `t.Fatal`/`t.FailNow` from a goroutine the test started
- `t.Skip` without a linked issue or a `testing.Short()` reason
- A test without a failure path, or one that only logs
- Shared package-level state between tests (globals, `init`-time fixtures, a swapped `http.DefaultClient`), or tests that pass only in file order
- `t.Parallel()` together with `t.Setenv`, `t.Chdir`, or a mutated global
- Real network calls in unit tests; a fixed port instead of `httptest` or `:0`
- `reflect.DeepEqual` on values with unexported fields, times, or protobuf messages instead of `cmp.Diff` with the right options; `==` on `time.Time` instead of `Equal`
- `strings.Contains(err.Error(), ...)` instead of `errors.Is`/`errors.As`
- A mocking framework introduced where a ten-line fake does the job; call-count assertions as the only check when an outcome can be checked
- Struct literals that bypass a constructor to build test data
- One test per enum value when the values share a branch
- Golden files regenerated with `-update` without reading the diff
- Running the suite without `-race` before a handoff, or caching a flaky pass instead of `-count=N` to reproduce it
