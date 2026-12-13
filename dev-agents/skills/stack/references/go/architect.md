# Go — Architect Rules

Go's type system is small, and its escape hatches (`any`, the zero value, `nil`, unchecked type assertions, ignored errors) let an invalid state through by default. Every invariant needs a type-level encoding the compiler checks, a single construction point in the package that owns the type, and the [Lint Baseline](init.md#lint-baseline) closing the hatches the compiler leaves open (`exhaustive`, `gochecksumtype`, `forcetypeassert`, `errcheck`, `nilnil`). A design is complete only when it builds, passes `go vet`, and passes that lint configuration. Design against the `go` directive: no feature above the floor ([Language Features by Version](toolchain.md#language-features-by-version)).

## Type-Level Toolkit

| Invariant | Go construct |
|-----------|--------------|
| Distinct ids with no invariant of their own (`UserID` vs `OrderID`) | Defined type: `type UserID string`; never an alias (`= string`). Converted from the raw value only where the id enters the system |
| Domain value with an invariant (email, amount, non-empty name) | Struct with unexported fields and a constructor `NewEmail(raw string) (Email, error)`; other packages cannot build an invalid one. Document whether the zero value is valid; when it is not, methods fail safe on it |
| Closed set of alternatives | Sealed interface: an unexported marker method, a `//sumtype:decl` comment, one struct per variant; type switches are checked by `gochecksumtype` |
| Closed set of plain values | Typed constants: `type Status uint8` with `StatusUnknown Status = iota` (or values starting at `iota + 1`) so the zero value is not a valid state; `switch` checked by `exhaustive`; a `String()` method (`stringer`) |
| State-machine correctness | Typestate: one type per state; a transition is a method on the source state that returns the next state (`func (d Draft) Send(ctx context.Context) (Sent, error)`) |
| Compile-time marker, zero cost | Phantom type parameter: `type ID[E any] struct{ raw string }`; `ID[User]` and `ID[Order]` do not mix |
| Capability that any type may provide | Small interface defined by the consumer (`io.Reader` shape); satisfied structurally, no declaration on the implementor |
| Type chosen by the caller | Type parameter with the narrowest constraint: `func Index[S ~[]E, E comparable](s S, v E) int`; `cmp.Ordered`, a method-set constraint, or a union of `~T` terms |
| Operation in a type's namespace that needs its own type parameter | Generic method (Go 1.27+ floor): `func (c *Cache) Load[T any](key Key) (T, bool)`; not allowed in interfaces, and a generic method never implements an interface method |
| Read-only view of data | Return an iterator (`iter.Seq[T]`, `iter.Seq2[K, V]`, Go 1.23+) or a copy (`slices.Clone`, `maps.Clone`); never the backing slice or map of a field |
| Optional value | Pointer (`*T`) only when absence is a domain state, or a `(T, bool)` return; never a sentinel value of `T` (`-1`, `""`) |
| Request-scoped deadline, cancellation, values | `context.Context` as the first parameter of every blocking or I/O call; never stored in a struct (`containedctx`) |
| Wire data of known shape | Struct with explicit `json` tags (`musttag`), decoded with unknown fields rejected, then passed to the domain constructor ([Type Safety Policy](toolchain.md#type-safety-policy)) |

```go
// Package billing owns payment states and the email addresses they notify.
package billing

import (
	"errors"
	"fmt"
	"net/mail"
)

// UserID identifies a user; it is converted from text only where ids are read.
type UserID string

// ErrInvalidEmail reports text that is not an address this system accepts.
var ErrInvalidEmail = errors.New("invalid email")

const maxEmailLen = 254

// Email is an address that passed validation; the zero Email is never valid.
type Email struct{ addr string }

// NewEmail parses raw and returns ErrInvalidEmail when it is not an address.
func NewEmail(raw string) (Email, error) {
	if len(raw) > maxEmailLen {
		return Email{}, fmt.Errorf("%w: longer than %d bytes", ErrInvalidEmail, maxEmailLen)
	}
	parsed, err := mail.ParseAddress(raw)
	if err != nil {
		return Email{}, fmt.Errorf("%w: %w", ErrInvalidEmail, err)
	}
	return Email{addr: parsed.Address}, nil
}

// String returns the normalized address.
func (e Email) String() string { return e.addr }

// PaymentState is the closed set of payment states.
//
//sumtype:decl
type PaymentState interface{ paymentState() }

// Pending is a payment that has not been confirmed.
type Pending struct{}

// Paid is a confirmed payment with its receipt.
type Paid struct{ Receipt string }

func (Pending) paymentState() {}
func (Paid) paymentState()    {}

// Label returns the text shown for state.
func Label(state PaymentState) string {
	switch s := state.(type) {
	case Pending:
		return "Awaiting payment"
	case Paid:
		return "Paid (" + s.Receipt + ")"
	}
	panic(fmt.Sprintf("billing: unhandled PaymentState %T", state))
}
```

A new variant of `PaymentState` fails `gochecksumtype` at every type switch until it is handled; the trailing `panic` is unreachable for the variants the package declares and catches a `nil` interface. The unexported marker method means no other package can add a variant. `UserID(raw)` conversions live only in the boundary code that reads ids. External data (request bodies, `os.Getenv`, files, queue messages, `database/sql` rows) is decoded into a wire struct and handed to the domain constructor; the domain never sees the wire struct. No `Valid()` method on a constructed value.

Typestate:

```go
// Draft is a message that has not been sent.
type Draft struct {
	to   Email
	body string
}

// Sent is a message the transport accepted.
type Sent struct {
	to        Email
	messageID string
}

// Send delivers d and returns the sent message; a Draft cannot be sent twice by type.
func (d Draft) Send(ctx context.Context, t Transport) (Sent, error) { ... }
```

Failure model: errors are values in the last return position. Pick per package:

- **Sentinel errors** (`var ErrNotFound = errors.New("not found")`) for conditions callers branch on without extra data; callers test with `errors.Is`.
- **Typed errors** (`type ValidationError struct{ Field string }` with an `Error()` method, named `...Error` per `errname`) when callers need data; callers use `errors.As` or `errors.AsType[*ValidationError](err)` (Go 1.26+).
- A wrapped error is part of the API once it is documented: `%w` exposes the wrapped error to `errors.Is`; `%v` hides it deliberately.
- An expected domain outcome that is not a failure is a return value (`(User, bool)`, a sealed result interface), not an error.
- `panic` only for programmer errors that cannot happen in a correct program (an impossible switch branch, a violated internal invariant), never for input; a panic never crosses a package's API.

## API Naming

- `MixedCaps` / `mixedCaps`, never underscores; initialisms keep one case (`UserID`, `HTTPClient`, `parseURL`).
- Package names are short, lower-case, one word, and not repeated in the identifiers they export: `orders.New`, `orders.Store`, not `orders.NewOrdersStore`. No `util`, `common`, `helpers`, `types`, or `models` packages.
- Getters carry no `Get` prefix (`u.Name()`); setters are `SetName`. A name that does I/O or heavy work is a verb (`Load`, `Fetch`).
- Single-method interfaces are named for the method plus `-er` (`Reader`, `Notifier`); no `I` prefix and no `Interface` suffix.
- Constructors: `New` when the package exports one main type (`ring.New`), `NewX` otherwise; `MustX` only for package-level initialization from constants, never for input.
- Configuration: a config struct (`NewServer(cfg Config)`) when most callers set several fields and the zero value of each field is a usable default; functional options (`NewClient(addr string, opts ...Option)`) when most callers set none and options must stay extensible. One style per package; option types are typed (`type Option func(*options)`), never `...any`.
- Errors: sentinel values `ErrX`, types `XError` (`errname`); error strings are lower-case without trailing punctuation (`revive` `error-strings`).
- Predicates read as questions (`IsActive`, `HasAccess`); booleans are not positional mode switches — use a typed constant.

## Scale-Appropriate Layout

| Scale | Module strategy | Type complexity |
|-------|-----------------|-----------------|
| MVP/Prototype | Single module, `main` package plus a few packages | Defined-type ids, validating constructors, typed enums |
| Small | Single module, `cmd/<name>/`, `internal/` for everything not public | + Decoding into wire structs at every boundary, consumer-defined interfaces |
| Medium | Single module with `internal/` per bounded context, or 2–4 modules in a `go.work` | + Sealed interfaces, typestate for critical paths, `depguard` layer rules |
| Large | Multi-module repository, library-first, `gorelease`/`apidiff` in CI for published modules | Full type-driven design |

**MVP / Small** (single module):
```
my-project/
├── go.mod
├── go.sum
├── cmd/my-project/main.go      # wiring only: flags, config, dependencies, signal handling
├── internal/{orders, billing, platform/postgres}/
└── testdata/
```

**Medium / Large** (workspace):
```
my-project/
├── go.work                     # use ./core ./server ./cli (commit policy: toolchain.md)
├── core/{go.mod, ...}          # domain; imports nothing internal
├── server/{go.mod, cmd/, internal/}
├── cli/{go.mod, cmd/, internal/}
├── .local/handoff/
└── docs/
```

Split into several modules only when the parts version or release independently; a module boundary costs a `go.mod`, tagging, and cross-module change coordination. Packages inside one module are the default unit of structure.

## Workspace and Module Conventions

Defaults — follow the project's existing convention when one exists:

1. **One floor**: every module in a workspace has the same `go` directive unless one is a published library with a lower floor on purpose.
2. **Internal dependencies** between workspace modules are `require`d at a real version and resolved by `go.work` during development; a `replace` to a relative path is never committed in a published module.
3. **Dependency direction**: the domain package imports no adapter (database, HTTP, queue); adapters import the domain; `cmd/` wires them. The compiler forbids import cycles between packages; the direction is a `depguard` rule with a `files` scope.
4. **`internal/` by default**: a package becomes importable by other modules only by decision.
5. **Build tags are additive**: a tag adds an implementation (`//go:build linux`), never removes API from one configuration.
6. **One lint configuration** at the module or workspace root ([Lint Baseline](init.md#lint-baseline)): design against it, not against a looser setting.

## Public API Surface

- The public API is every exported identifier in a package outside `internal/`, including exported struct fields and methods; an exported field is a promise of its type and of the absence of an invariant. Keep fields unexported when the type has one.
- Accept interfaces, return concrete types: a function takes the smallest interface it uses and returns a struct pointer or value, so callers keep the full method set and the package can add methods. An interface is returned only when the implementation is deliberately hidden (`error`, a sealed interface).
- Interfaces belong to the consumer: define the one- or two-method interface next to the code that calls it, not next to the implementation. A producer-side interface with one implementation is a design smell (`iface`, the optional `ireturn`).
- Breaking changes (find them with `gorelease` / `apidiff`, [Commands](toolchain.md#commands)): removing or renaming an exported identifier, changing a signature, adding a method to an exported interface, adding a field that makes an exported struct non-comparable, changing a documented wrapped error. A major version is a new module path (`/v2`).
- Public signatures never expose a dependency's types unless that dependency is a deliberate part of the API.
- Deprecate with a `Deprecated:` paragraph ([Documentation Conventions](toolchain.md#documentation-conventions)); `//go:fix inline` on a deprecated function (Go 1.26+) lets `go fix` rewrite callers.
- A library ships no `init()` with side effects, no global logger configuration, no flag parsing, and no package-level client; it reads no environment variables.

## Runtime Targets

- The `go` directive is the floor; raising it is a breaking change for a published module.
- Decide the `GOOS`/`GOARCH` matrix the project builds and tests; each target is a `go build` in CI, and files behind `//go:build` constraints are type-checked only by those builds.
- Decide cgo: `CGO_ENABLED=0` gives a static binary with the pure-Go DNS resolver and user lookup, cross-compiles without a C toolchain, and runs on `scratch` or distroless images; cgo is needed for SQLite drivers that wrap C, some system libraries, and `-race` on most platforms. A cgo dependency makes cross-compilation and static linking a build-system problem.
- Reproducible binaries: `-trimpath`, version info from `debug.ReadBuildInfo` (`go version -m <binary>`), no build-time timestamps.
- Containers: Go 1.25+ sets `GOMAXPROCS` from the cgroup CPU limit; set `GOMEMLIMIT` from the memory limit.
- Paths go through `path/filepath` (OS paths) or `path` (slash paths, URLs); file access under a directory from input goes through `os.Root` (Go 1.24+).

## Concurrency Patterns

| Pattern | Use Case | Primitive |
|---------|----------|-----------|
| All succeed or the rest are cancelled | Fan-out with a shared fate | `errgroup.WithContext` (`golang.org/x/sync/errgroup`): first error cancels the context, `Wait` returns it |
| Independent goroutines, wait for all | Fire-and-join with no error | `sync.WaitGroup` with `wg.Go(func() { ... })` (Go 1.25+; `Add`/`Done` below) |
| Bounded concurrency over a collection | Rate-limited processing | `errgroup.Group.SetLimit(n)`, or `semaphore.Weighted` (`golang.org/x/sync/semaphore`) for weighted work |
| Long-lived bounded worker pool | Queue consumers | N goroutines ranging over a channel; the producer closes it; `errgroup` owns the workers |
| Stream with backpressure | Pipelines | Buffered channel of fixed size between stages; every send and receive in a `select` with `<-ctx.Done()` |
| Timeout + operation | Network call | `context.WithTimeout` passed down; the callee honors `ctx.Done()` |
| First result wins | Fastest replica | Buffered result channel of size N, then cancel the context for the rest |
| One-time lazy initialization | Shared client, parsed config | `sync.OnceValue` / `sync.OnceValues` (Go 1.21+), not a hand-rolled flag and mutex |
| Shared mutable state | Counters, caches | One owner goroutine fed by a channel, or a `sync.Mutex` next to the fields it guards; `atomic.Int64` and friends for single words |

Every goroutine has an owner that waits for it and a way to stop (`ctx.Done()`, a closed channel); a goroutine without both is a leak. The goroutine that sends on a channel closes it; receivers never close. A panic in a goroutine kills the process: recover, if at all, at the top of the goroutine that panicked, convert it to an error, and report it to the owner. Graceful shutdown: `signal.NotifyContext` for `SIGINT`/`SIGTERM` in `main`, `http.Server.Shutdown` with a deadline, drain workers, close pools.

## Checklist Additions

- [ ] `go` directive floor and the `GOOS`/`GOARCH` and cgo matrix decided
- [ ] Lint baseline adopted; no package or path excluded from it
- [ ] Trust boundaries identified, each decoding into a wire struct and a domain constructor
- [ ] Failure model (sentinel or typed errors, which wrapped errors are API) chosen per package
- [ ] Every enum has an invalid zero value; every closed set is a sealed interface with `//sumtype:decl`
- [ ] Exported surface minimal: `internal/` by default, interfaces defined by consumers
- [ ] Package dependency direction decided and encoded as `depguard` rules
- [ ] Each goroutine-starting component has an owner, a stop path, and a bound
- [ ] Toolchain and libraries give post-quantum key establishment and signatures where the design uses them ([toolchain.md](toolchain.md#post-quantum-cryptography))

## Tools

Beyond `toolchain.md` (build, vet, lint, API breakage):

```bash
go list -f '{{.ImportPath}}: {{join .Imports " "}}' ./...   # package import graph
go list -deps -test -f '{{if not .Standard}}{{.ImportPath}}{{end}}' ./... | sort -u   # non-standard packages the module pulls in
go mod graph | grep '^<module> '                              # direct requirements of a module
go doc -all <pkg>                                             # the exported surface a consumer sees
go build -gcflags=-m ./<pkg> 2>&1 | grep escapes              # heap escapes of a design that claims zero allocation
```

## Anti-Patterns

- Bare `string`/`int` for ids and unit-bearing values instead of a defined type; a type alias where a defined type was meant
- Exported struct fields on a type with an invariant; a `Validate()` method callers must remember to call
- `iota` enums whose zero value is a valid member; `default:` branches standing in for exhaustive handling
- `any`, `interface{}`, `map[string]any`, or `[]any` in a domain signature, field, or map value
- Optional-field bags (`Status string; Err *string; Data *T`) where a sealed interface encodes the valid combinations
- Producer-side interfaces with one implementation; interfaces with ten methods; returning an interface to hide a struct for no reason
- `context.Context` stored in a struct, or missing from a blocking call
- Package-level mutable state, `init()` with side effects, clients created at import
- `util`/`common`/`models` packages that every package imports
- Goroutines started without an owner, a stop path, or a bound
- `panic` for input errors; `log.Fatal` outside `main`
- Booleans and strings as mode parameters where a typed constant documents intent
