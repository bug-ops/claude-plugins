# Go — Architecture Inspection Rules

Language checklist for the `arch-inspect` protocol. Section numbers match the protocol's focus areas. Go's escape hatches — `any`, unchecked type assertions, ignored errors, `nil`, invalid zero values, `reflect`, `unsafe`, `//nolint` — are where the compiler stops protecting the domain; audit them first ([Type Safety Policy](toolchain.md#type-safety-policy)).

## Evidence Commands

Read-only still allows running the toolchain: the compiler, `go vet`, golangci-lint, and the analyzers below give evidence without touching tracked files. Prefer the project's task runner. Never write a configuration file into the repository to run an audit: `--enable-only` runs the listed linters on top of the project's own settings, or on defaults when there is none. For evidence runs, add `--issues-exit-code 0 --max-issues-per-linter 0 --max-same-issues 0 --uniq-by-line=false` (abbreviated `<all>` below): the defaults cap the output and keep one finding per line, so a second linter's finding on the same line disappears.

| Evidence | Command |
|----------|---------|
| Effective lint configuration | `golangci-lint config path`, `golangci-lint config verify`, `golangci-lint linters` (the enabled set under that configuration) |
| Compile errors and vet findings | toolchain.md **Compile check** and **Vet**, per build tag and target CI covers |
| Lint findings, and what the baseline would add | toolchain.md **Lint**; `golangci-lint run --enable-only forcetypeassert,exhaustive,gochecksumtype,nilnil,nilerr,errorlint,errcheck,musttag,containedctx,contextcheck,noctx,bodyclose,recvcheck <all> ./...` |
| Escape hatches and test code in binaries | the commands below the table |
| Globals and `init` | `golangci-lint run --enable-only gochecknoglobals,gochecknoinits <all> ./...` |
| Interface design | `golangci-lint run --enable-only iface,interfacebloat,ireturn,inamedparam <all> ./...` |
| Import graph and package size | `go list -f '{{.ImportPath}}: {{join .Imports " "}}' ./...`; `go list -f '{{.ImportPath}} {{len .GoFiles}}' ./... \| sort -k2 -n -r \| head` |
| Complexity | `golangci-lint run --enable-only gocognit,gocyclo,nestif,funlen,maintidx <all> ./...` |
| Duplication | `golangci-lint run --enable-only dupl,goconst <all> ./...` |
| Dead code | toolchain.md **Unreachable code** (`deadcode -test ./...`; it starts from `main` packages, so it says nothing about a library's exported API); `golangci-lint run --enable-only unused,unparam <all> ./...` |
| Modern APIs | toolchain.md **Modernize** (`go fix -diff ./...`); `golangci-lint run --enable-only modernize <all> ./...` |
| Module hygiene | toolchain.md **Module hygiene**, **Outdated dependencies**, **Why a dependency is present**; deprecated requirements: `go list -m -u -f '{{if .Deprecated}}{{.Path}}: {{.Deprecated}}{{end}}' all` |
| Reachable vulnerabilities | toolchain.md **Dependency audit** (`govulncheck ./...`); triage belongs to the security audit, a vulnerable requirement left in `go.mod` is hygiene |
| Public API diff against the last release | toolchain.md **Public API breakage** (`gorelease -base=<last version>`) |
| Doc coverage | `golangci-lint run --enable-only revive <all> ./...` with the baseline's `exported` rule; `go doc -all <pkg>` shows what a consumer reads |

```bash
# any, unchecked type assertions (type switches excluded), reflect, unsafe, linkname, suppressions — outside tests
rg -nP --type go -g '!*_test.go' '\bany\b|interface\{\}|\.\((?!type\))[\w.*\[\]]+\)|\breflect\.|\bunsafe\.|//go:linkname|//nolint'

# test packages linked into the binaries
go list -deps ./cmd/... | grep -E '^(testing|net/http/httptest)$'
```

## Every-Cycle Specifics

- **Modern APIs** — there is no knowledge skill; the source is [Language Features by Version](toolchain.md#language-features-by-version), plus what `go fix -diff` and the `modernize` linter propose at the project's floor: `slices`, `maps`, `min`/`max`, `range` over integers and functions, `strings.Cut` and `CutLast`, `errors.AsType`, `sync.WaitGroup.Go`, `testing/synctest`, `T.Context`, `B.Loop`, `os.Root`, `new(expr)`, generic methods. Cite the API and file/line.
- **Version policy** — the floor is the `go` directive; the CI matrix covers it and the latest release; golangci-lint reads it (`run.go` unset). A floor below the two supported releases is a finding; raising it in a published module is a breaking change.

## 1. Type Safety

- **`any` in the domain** — `any` or `interface{}` in a domain signature, field, channel, or map value; `[]any` where a type parameter fits; `map[string]any` or `map[string]interface{}` passed between layers; JSON of known shape decoded into `any`; `json.RawMessage` carried past the boundary. Each one moves a type check from the compiler to a runtime assertion. Evidence: the escape-hatch grep; `iface` and `ireturn`.
- **Unchecked assertions** — `v.(T)` without the comma-ok form panics on the first wrong value (`forcetypeassert`); assertions on `error` values instead of `errors.As`/`errors.AsType` miss wrapped errors (`errorlint`). Each remaining assertion carries a comment proving the dynamic type; absence is P1.
- **Primitive-typed domains** — bare `string` and `int64` ids, amounts, and units; `int` seconds instead of `time.Duration`. A defined type (`type OrderID string`) makes the compiler reject a mix-up; when the value has an invariant, a struct with an unexported field is the only form outside code cannot convert into:

```go
type UserID struct{ raw string }

var userIDPattern = regexp.MustCompile(`^usr_[a-z0-9]{12}$`)

func ParseUserID(raw string) (UserID, error) {
	if !userIDPattern.MatchString(raw) {
		return UserID{}, fmt.Errorf("parse user id %q: %w", raw, ErrInvalidID)
	}
	return UserID{raw: raw}, nil
}

func (id UserID) String() string { return id.raw }
```

- **Untyped enums** — string or int constants of the underlying type (`const StatusActive = "active"`), so any string is accepted; `iota` enums whose zero value is a valid member, so an unset field passes; `switch` statements over them that are not exhaustive or rely on `default` (`exhaustive`).
- **Boolean blindness** — `Render(doc, true, false)` → a typed option (`Render(doc, ModePreview, WrapNone)`) or an options struct. Lint evidence: `revive` `flag-parameter` when configured.
- **Optional-field bags instead of sum types** — a struct with `Loading bool`, `Data *T`, `Err error` allows states that cannot exist. Model the states as a sealed interface (an unexported marker method, a `//sumtype:decl` comment) and switch exhaustively over it (`gochecksumtype`).
- **Ambiguous absence** — `*T` fields where `nil` and the zero value mean different things (partial updates), `nil` vs empty slices that encode as `null` vs `[]`, `omitempty` dropping a meaningful zero (`omitzero` from Go 1.24 for struct and custom zero values), `nil, nil` returns (`nilnil`), a typed `nil` pointer returned as an interface.
- **Zero values that are invalid** — an exported struct whose zero value breaks its methods (a `nil` map written to, a `nil` dependency called) with no constructor, or with a constructor that outside code can bypass because the fields are exported. Either the zero value is usable and documented as such, or the type is built only through `NewX(...) (X, error)` and its methods fail safe on the zero value.
- **Post-construction validation** — `Validate()` or `IsValid()` on an already-built value → parse at the boundary into a type that is valid by construction; inside the boundary, values are not re-validated.
- **Exported mutable fields** — exported fields of an invariant-bearing type, exported slices and maps returned by reference (`func (o *Order) Items() []Item { return o.items }` lets callers mutate them; return `slices.Clone` or an `iter.Seq`), exported package-level variables (`gochecknoglobals`).
- **Typestate** — repeated `if !c.connected { return errNotConnected }` checks → one type per state (`Dialer` → `Conn` → `closed`), with transitions as methods that return the next state; the invalid call does not compile.
- **`reflect`, `unsafe`, and `//go:linkname`** — in domain code at all; elsewhere each `unsafe` use carries the invariant comment ([Markers](toolchain.md#markers-and-comment-syntax)) and a test. Absence is P1. Struct tags that `reflect`-based libraries read (`json`, `db`, `validate`) are typed only by convention: a missing or misspelled tag is a silent bug (`musttag`, `tagliatelle` when configured).

## 2. Modularity

- **Package boundaries** — implementation packages outside `internal/` that no other module should import; `internal/` exists to make that a compile error. A published module with every package public has no room to refactor.
- **Dependency direction** — domain packages importing `net/http`, `database/sql`, a driver, an SDK, or the transport layer. Read the import graph; enforce with `depguard` rules scoped by `files` (a `domain` rule that denies infrastructure imports).
- **Package granularity** — Go forbids import cycles between packages, so the symptoms are different: one large package everything lives in, a `models`, `types`, or `shared` package that exists only to break a cycle, and interfaces declared solely to reverse an import. Package by domain concept (`orders`, `billing`), not by layer (`controllers`, `services`, `repositories`).
- **Grab-bag packages** — `util`, `common`, `helpers`, `misc`, `base`: every package imports them and they mix unrelated code. Split by what the code is about, or move each helper next to its only caller.
- **Interface pollution** — interfaces declared next to their only implementation, "for mocking", or returned from constructors. Go interfaces belong to the consumer, are small, and are satisfied implicitly; return concrete types (`ireturn`), keep method sets small (`interfacebloat`), and drop identical or unused interfaces (`iface`).
- **Overly broad exports** — exported identifiers no other package uses (`gopls` find references, `deadcode` for binaries); exported functions returning unexported types (`revive` `unexported-return`); an exported embedded field that promotes a dependency's whole method set into the API.
- **Side-effect imports** — blank imports (`_ "net/http/pprof"`, a driver registration) in library packages: they register global state and endpoints in every binary that imports the library. They belong in `main`. Dot imports outside tests.
- **Workspace and module layout** — a published module with a `replace` directive (`gomoddirectives`), a committed `go.work` in a library repository, the same dependency at diverging versions across the modules of one repository, nested modules nobody tags, `cmd/` binaries that hold business logic instead of wiring.

## 3. Testability

- **Globals and `init()`** — package-level mutable variables, singletons, and registries; `init()` functions that read the environment, open connections, or register handlers (`gochecknoglobals`, `gochecknoinits`). Tests of one package share them, and `t.Parallel()` makes the interference visible only sometimes. Construct in `main` and pass down.
- **Ambient dependencies** — `time.Now()`, `time.Sleep`, `rand`, `uuid` generation, `os.Getenv`, `http.DefaultClient`, `slog.Default()` called inside domain logic → inject a clock (`func() time.Time` or a small interface), an id source, a settings struct, a client. `testing/synctest` (Go 1.25+) fakes time for concurrency tests; it is not a reason to keep `time.Now()` in the domain.
- **Concrete I/O in signatures** — `*sql.DB`, `*http.Client`, `*os.File`, or an SDK client as a parameter of business logic → accept the small interface the function needs (`io.Reader`, a one-method `Store`), declared on the consumer side.
- **Exits outside `main`** — `os.Exit`, `log.Fatal`, and `panic` for control flow in library packages cannot be tested and skip deferred cleanup (`revive` `deep-exit` when configured).
- **Test code in binaries** — non-test files that import `testing` or `httptest`, or test helpers in packages the binaries import, link test code into production (`go list -deps` evidence above). Shared helpers live in `internal/testutil` imported only from `_test.go` files.
- **Untestable concurrency** — goroutines started inside a constructor with no way to stop or wait for them; tests that `time.Sleep` until a goroutine finishes.

## 4. Readability

- **Naming** — MixedCaps, never underscores; initialisms keep their case (`userID`, `HTTPClient`, `parseURL`); getters without `Get` (`Owner()`, setter `SetOwner()`); no stutter with the package name (`orders.Order` is fine, `orders.OrderService` → `orders.Service`); one-method interfaces end in `-er`; sentinel errors `ErrX`, error types `XError` (`errname`). Short receiver names used consistently, value or pointer receivers not mixed (`recvcheck`).
- **Names that lie** — `GetX()` that performs I/O (`LoadX`, `FetchX`); `NewX` that starts goroutines or connects; `MustX` that does not panic, or a panicking function without `Must`; a method with a value receiver that "mutates" a copy.
- **Long parameter lists** — more than three or four parameters, or several of the same type → an options struct (`exhaustruct_v5` for config structs when the project wants it), or functional options for a public constructor that will grow. `context.Context` comes first (`revive` `context-as-argument`).
- **Named results and naked returns** in long functions (`nakedret`); deeply nested `if err != nil` ladders (`nestif`) instead of early returns.
- **Generics** — type parameters where one concrete type is used, constraint towers only the author reads; generic methods (Go 1.27+) where a function is clearer.
- **Complexity evidence** — `gocognit`, `gocyclo`, `funlen`, `nestif`, `maintidx`.
- **Comment quality** — doc comments that do not start with the identifier's name or restate the signature; commented-out code; `TODO` without an issue reference.

## 5. DRY

- **Parallel type definitions** — a database row struct, an API DTO, and a domain type for one shape, mapped by hand field by field → generate one side from the source of truth (`sqlc`, `oapi-codegen`, protobuf) and keep one hand-written mapping at the boundary.
- **Duplicated errors** — `ErrNotFound` declared in several packages, each compared separately → one errors package for the domain, wrapped with context at each boundary.
- **Repeated validation** — the same regex or range check in several handlers → one parsing constructor for the domain type.
- **Copy-pasted code that differs by type** — the same function for `[]Order` and `[]Invoice` → a generic function; the same handler skeleton repeated → a middleware or a typed adapter (`dupl`).
- **Re-implemented standard library** — hand-written `contains`, `keys`, `min`, `max`, `filter`, `chunk`, or retry helpers the project's floor already ships (`modernize`, `go fix -diff`).
- **Debt markers** — besides `TODO`/`FIXME`, clusters of `//nolint`, `any`, `_ =`, and type assertions in one package mark sustained neglect (`godox` when configured).

## 6. Async Concurrency

- **Goroutines without an owner** — `go f()` with no way to stop it (no `ctx`, no done channel) and nobody waiting for it; a goroutine blocked forever on a send nobody receives once the caller returned. Each is a leak; a leak per request is P1. Use `errgroup.Group` or `sync.WaitGroup.Go` (Go 1.25+) so the starter waits, and the `goroutineleak` profile (Go 1.27+) as evidence in a running service.
- **Lost failures** — errors and panics in background goroutines: a returned error nobody reads is lost; a panic in a goroutine that a handler started is not recovered by `net/http` and kills the process.
- **Unbounded fan-out** — one goroutine per input item → `errgroup.Group.SetLimit`, a semaphore, or a fixed worker pool. Unbounded buffered channels and slices used as queues are missing backpressure.
- **Missing context and timeouts** — `context.Background()` or `context.TODO()` on a request path (`contextcheck`); a `ctx` stored in a struct (`containedctx`); `http.Get`, `http.Client{}` without `Timeout`, and requests without a context (`noctx`); `net.Dial` and database calls without a deadline; `select` loops without a `ctx.Done()` case.
- **Shared memory** — maps and slices written from several goroutines without a lock (the race build fails; production crashes with `concurrent map writes`); a `sync.Mutex` copied by value (`go vet` `copylocks`); value receivers on types holding a mutex; check-then-act across a lock release; locks held across I/O.
- **Channel misuse** — a receiver closing a channel, double closes, sends after close, `select` with `default` in a busy loop, `time.Sleep` polling instead of a channel or `sync.Cond`.
- **`WaitGroup` misuse** — `Add` called inside the goroutine it counts (`go vet` `waitgroup`, Go 1.25+); `wg.Go` is the fix at a 1.25 floor.
- **Graceful shutdown** — no `signal.NotifyContext` in `main`, `http.Server.Shutdown` not called with a deadline, workers not drained, `os.Exit` or `log.Fatal` after goroutines started (deferred cleanup never runs).
- **Cancellation safety** — multi-step writes without a transaction when the context is cancelled mid-way; cleanup that uses the already-cancelled `ctx` (`context.WithoutCancel` for the cleanup).

## 7. Error-Handling Design

- **Ignored errors** — unchecked returns and `_ =` (`errcheck` with `check-blank`); `defer f.Close()` on a file that was written, where the close error is the write error; `nilerr` (returning `nil` while `err != nil`).
- **Lost cause** — `fmt.Errorf("...: %v", err)` or `errors.New(err.Error())` where callers need `errors.Is`/`errors.As` (`errorlint`); comparisons with `==` against a wrapped error; `strings.Contains(err.Error(), ...)`.
- **Lost operation context** — `return err` through several layers, so the log says `EOF` with no operation; wrap once per layer with what the layer was doing (`wrapcheck` when configured).
- **Library error model** — callers cannot tell the failures apart: export sentinel errors (`var ErrNotFound = errors.New(...)`) and error types with fields callers match through `errors.As`/`errors.AsType`; no stringly errors.
- **Leaked dependency errors** — `%w` on a driver's or SDK's error (`*pgconn.PgError`, `sql.ErrNoRows`) at a public boundary makes it part of the API. Translate to the package's own error there, or wrap it deliberately and document it.
- **Panics as error handling** — `panic` on bad input in library code, `log.Fatal` outside `main`, `Must` helpers called on runtime input.
- **Log and return** — the same error logged at every layer and then returned; log it once, where it is handled.
- **Error strings** — capitalized or ending in punctuation (`revive` `error-strings`); one generic error for every failure of a function.

## 8. API Stability

- **Semver of the public surface** — every exported identifier of a package outside `internal/` in a published module is API, struct fields, methods, and constants included. Breaking changes need a new major version, which is a new module path (`/v2`) ([release.md](release.md)).
- **Interfaces open to outside implementation** — adding a method to an exported interface breaks every implementation outside the module. Interfaces meant only for the module's own types get an unexported method (sealed); extension points are kept minimal and grow by new interfaces (`interface{ Store; Flusher }`), never new methods.
- **Closed enums and sealed interfaces that will grow** — consumers that `switch` exhaustively break on a new constant or variant. Document which ones are open (consumers keep a `default` branch) or add members only in majors.
- **Signatures that cannot grow** — exported functions with long positional parameter lists; every new parameter is a breaking change. An options struct or functional options grow compatibly.
- **Comparable structs** — adding a slice, map, or func field to an exported comparable struct breaks `==` and map keys in consumers.
- **Dependency types in public signatures** — returning `*pgx.Conn`, `*zap.Logger`, `*gin.Context`, or a generated protobuf type pins that dependency's major version to the module's own.
- **Deprecation** — exported names removed without a release that carried a `// Deprecated:` paragraph.
- **API report** — no `gorelease` (or `apidiff`) run in CI or the release process means surface changes go unreviewed; run it during the audit against the last tag and report the result.
- **Version policy** — a `go` directive raised in a minor release forces every consumer onto a newer toolchain. The `toolchain` directive is not part of the API: it applies only when the module is the main module.

## 9. Observability

- **Spans** — HTTP handlers, gRPC methods, outbound calls, and queries without OpenTelemetry spans (`otelhttp`, `otelgrpc`, driver instrumentation, manual spans for business operations); spans started without `End` or without recording errors (`spancheck`). Libraries depend only on the OpenTelemetry API (`go.opentelemetry.io/otel`), never the SDK.
- **Unstructured logging** — `fmt.Print*`, `log.Printf`, and `println` in service or library code (the baseline's `forbidigo` rule); `log/slog` with values formatted into the message instead of attributes; mixed key-value and `slog.Attr` styles (`sloglint`); odd key-value argument lists (`loggercheck`). Request context travels through `ctx` (`InfoContext`, `With`).
- **Library logging** — a library that calls `slog.SetDefault`, writes to stdout, or picks its own handler; it accepts a `*slog.Logger` (or uses the one in its options) and leaves configuration to `main`.
- **Secrets in logs** — config and credential types logged whole; implement `slog.LogValuer` (and `String`) on them to redact.
- **Swallowed errors** — empty `if err != nil {}` blocks, `_ =` on calls whose failure matters, recovered panics with no log line.
- **Metrics** — no gauges for `sql.DB.Stats()`, worker pools, queue depth, or goroutine count in services; Prometheus metric names checked by `promlinter` when the project uses Prometheus. `net/http/pprof` served on the public listener instead of a separate internal port is a finding for the security audit.

## 10. Lint and Manifest Hygiene

- **Lint configuration** — compare the effective configuration with the baseline ([init.md](init.md#lint-baseline)): no `.golangci.yml`, a v1 file without `version: "2"`, `default: none` with a short list, baseline linters missing, `govet` without `enable-all`, `exclusions.rules` with a `path` over source directories, presets enabled, `issues.new-from-rev` or `new-from-merge-base` hiding existing findings without a linked issue, `run.go` set below the `go` directive, several configuration files.
- **Lint outside the gate** — golangci-lint missing from CI, allowed to fail, or unpinned (`version: latest`, a global install), so results drift between machines; `go vet` and the format check absent.
- **Blanket suppressions** — a bare `//nolint`, `//nolint:all`, a file- or package-level `//nolint`, a suppression without a reason, and `nolintlint` missing or relaxed so stale ones stay. Count them per package.
- **Module hygiene** — `go mod tidy -diff` not clean; `go.sum` missing or out of date; `// indirect` requirements the code imports directly; `replace` directives in a published module; deprecated or retracted requirements still required; the same dependency at two major versions; tools pinned by `go install ...@latest` in scripts instead of a `tool` directive.
- **Version policy** — no CI job at the floor; a `go` directive below the supported releases; a `toolchain` directive older than the `go` line or far ahead of CI.
- **Test and build matrix** — `go test` without `-race` in CI; build tags or `GOOS`/`GOARCH` targets the project ships that CI never builds or vets; each module of a workspace not tested on its own.
- **Doc warnings** — exported identifiers without doc comments (`revive` `exported`), missing package comments, `Example` functions without `// Output:` (they compile but never run); count them per package.

## Filing

- Before/After blocks use ` ```go `.
- P1 patterns in this profile: an unchecked type assertion or `any` on external data, an ignored error on a write, commit, or close path, a goroutine leak or an unowned goroutine on a request or job path, shared maps or slices without synchronization, a `nil` map or invalid zero value reachable from exported API, an `unsafe` or `//go:linkname` use without its invariant comment, a sum type or enum without exhaustive handling where a missed case corrupts data, a panic reachable from input in a library or server.
- False positives: `any` in an encoding, formatting, or logging API that is dynamic by nature; a type assertion inside a type switch or on a value the same function just stored; a package-level `var` that is a sentinel error, a compiled `regexp`, or an immutable lookup table; `init()` that only registers in a framework that requires it (`database/sql` drivers in `main`, `expvar`); a boolean parameter that is the whole meaning of a setter (`SetEnabled(bool)`); an exported field in a plain data or configuration struct without invariants; `deadcode` findings in a library's exported API (it only follows `main`); `context.Background()` in `main`, tests, and the root of a background worker.
