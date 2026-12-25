# Go Toolchain Profile

Covers Go modules: applications, services, CLIs, and libraries, single modules and multi-module workspaces. Go is statically typed, but its escape hatches (`any`, unchecked type assertions, `reflect`, `unsafe`, zero values, ignored errors) switch the compiler's guarantees off one call at a time. The compiler and `go vet` are one gate; the golangci-lint configuration of the [Lint Baseline](init.md#lint-baseline) closes the escape hatches and is a gate of the same rank.

Projects that build Go with cgo or ship a Go module next to a `Cargo.toml`, `package.json`, or `pyproject.toml` are polyglot: the Go sources follow this profile, the others their own.

## Project Facts

- **Manifest**: `go.mod` (`module` path, `go` directive, `toolchain`, `require`, `replace`, `exclude`, `retract`, `tool`, `godebug`, `ignore`); `go.sum` holds the checksums. Both are committed; never edit `go.sum` by hand.
- **Workspaces**: `go.work` lists modules with `use` directives; commands run from the workspace root see every module. A library repository usually does not commit `go.work` (CI then tests each module on its own, `GOWORK=off`); follow the repository. A module directory nested in another module is a separate module with its own `go.mod`.
- **Layout**: `cmd/<name>/main.go` for each binary, `internal/` for packages no other module may import (enforced by the compiler), the module root or `pkg/` for the public API; tests sit next to the code as `*_test.go`, fixtures in `testdata/` (ignored by the build).
- **Version policy**: the `go` directive is the floor. Never use a language feature or a standard-library API newer than it ([Language Features by Version](#language-features-by-version)); the `stdversion` vet check reports such API use, and `go test` runs it from Go 1.27. The `toolchain` directive picks the toolchain for development only. Raising the `go` directive of a published module is a breaking change for its consumers. Go supports the two newest major releases (December 2026: 1.26 and 1.27); a floor below them builds, but its security fixes have stopped.
- **Dependencies**: `go get <module>@<version>`, then `go mod tidy`; the `go.mod` and `go.sum` change goes in the same commit. Major versions 2 and up carry `/vN` in the module path. Check the current version (context7, pkg.go.dev, or `go list -m -versions <module>`) before adding one; prefer the standard library and `golang.org/x/...`. A `replace` directive is local: consumers ignore it, so a published library never relies on one. Tools the build runs are pinned with the `tool` directive (`go get -tool <pkg>`, run with `go tool <name>`) or in a separate tools module (`go tool -modfile=tools/go.mod <name>`); never `go install ...@latest` in a script.
- **Dependency APIs**: never call one from memory. Check the version in `go.mod` (`go list -m <module>`), then verify the signature with `go doc <pkg>.<Symbol>` (it reads the version the module requires; `go doc <pkg>@<version>` from Go 1.27), with the language server (hover, go to definition), or in the source under `$(go env GOMODCACHE)`. When the compiler disagrees with your memory, the compiler is right.

## Commands

Prefer the project's task runner (`Makefile`, `justfile`, `Taskfile.yml`, `magefile.go`, scripts under `scripts/`); it encodes the CI setup. Defaults when none exists — in a workspace without a committed `go.work`, run them in each module directory:

| Purpose | Command |
|---------|---------|
| Compile check | `go build ./...` (add `GOOS`/`GOARCH` and `-tags` for each target and build tag CI covers) |
| Vet | `go vet ./...` |
| Format check / fix | `golangci-lint fmt --diff` / `golangci-lint fmt` when the configuration has a `formatters` section; otherwise `test -z "$(gofmt -l .)"` / `gofmt -w .` |
| Lint | `golangci-lint run` (the version CI pins; `go tool golangci-lint run` when it is a tool dependency) |
| Tests | `go test -race -shuffle=on ./...` (on Linux `-race` needs cgo and a C toolchain; macOS needs neither) |
| Examples | `Example*` functions with an `// Output:` comment run as tests under `go test` |
| Modernize | `go fix -diff ./...` (Go 1.26+): rewrites to newer APIs the `go` directive allows; apply with `go fix ./...` |
| Module hygiene | `go mod tidy -diff` (no output = tidy), `go mod verify` |
| Dependency audit | `govulncheck ./...` (reachable vulnerabilities from the Go vulnerability database); `osv-scanner scan source -r .` as a cross-check |
| Outdated dependencies | `go list -m -u all` (direct only: `go list -m -u -f '{{if and .Update (not .Indirect)}}{{.Path}} {{.Version}} -> {{.Update.Version}}{{end}}' all`) |
| Why a dependency is present | `go mod why -m <module>`; `go mod graph \| grep ' <module>@'` |
| Unreachable code | `go tool deadcode ./...` or `deadcode ./...` (`golang.org/x/tools/cmd/deadcode`, when available) |
| Public API breakage | `gorelease -base=<last-release-version>` (`golang.org/x/exp/cmd/gorelease`; the bare version such as `v1.4.0`, not a prefixed tag); `apidiff` on two export files for a single package |
| Binary contents | `go version -m <binary>` (module versions, build settings, `GODEBUG` defaults) |

**Quick check set** (while editing): `go vet ./<pkg>/...`, `golangci-lint run ./<pkg>/...`, and `go test ./<pkg>/...`, narrowed with `-run '<name>'` while one test is in focus. Leave `-race` to the full suite unless the change is concurrent.

**Full check suite** (once, on the final code before handoff; must match CI): format check, `go vet`, lint, tests with `-race`, `go mod tidy -diff`, the build for every target CI covers. When the CI workflow passes other tags, `GOFLAGS`, `GOEXPERIMENT`, or env vars, use those exactly.

## Documentation Conventions

- Every exported identifier gets a doc comment that starts with its name (`// ParseEmail returns ...`) and explains *what* and *why*; `revive`'s `exported` rule enforces it.
- Each package has one package comment (`// Package orders ...`), in `doc.go` when it is long.
- Doc links name symbols in brackets: `[Order]`, `[orders.Store]`, `[io.Reader]`; `go doc` and pkg.go.dev resolve them.
- Non-trivial public APIs have a runnable `Example` (`func ExampleParseEmail()` in `example_test.go` of the `_test` package) with an `// Output:` comment, so the example is a test.
- Interface docs state the contract: what implementations guarantee, which methods are safe for concurrent use, what callers may assume about `nil` and zero values.
- Deprecation: a paragraph that starts with `Deprecated:` (gopls and staticcheck report each use); never remove an exported name without one in a release first.
- Doc gate: `go vet` plus the lint baseline (`revive` `exported`, `godot` when configured); `go doc <pkg>` renders what a consumer sees.

## Markers and Comment Syntax

- Line comments: `// TODO(#123): ...`, `// TODO(review): ...`, `// ASSUMPTION: ...`.
- Directives have no space after `//`: `//go:build`, `//go:generate`, `//go:embed`, `//go:debug`, `//go:fix inline`, `//nolint:<linter>`. `//go:linkname` is forbidden in new code.
- An `unsafe` use and a deliberate panic carry a comment on the line above stating the invariant that makes it correct.
- Lint suppressions name the linter and the reason: `//nolint:gosec // G304: path is joined under the os.Root opened in main`. See [Type Safety Policy](#type-safety-policy).

## Type Safety Policy

The golangci-lint baseline lives in [init.md](init.md#lint-baseline). Coding rules that follow from it:

- **No `any` in the domain**: `any` (or `interface{}`) only where the API is dynamic by nature (encoding, formatting, a logger's attributes) and never in a domain signature, field, or map value. A container of several types is a generic type parameter (`func Map[T, U any](...)`), not `[]any`; a closed set of types is a sealed interface; JSON of known shape decodes into a struct, never `map[string]any`.
- **Defined types, not aliases**: an id or a unit-bearing value is a defined type (`type UserID string`, `type Cents int64`); an alias (`type UserID = string`) adds no type safety. Conversions from the underlying type (`UserID(raw)`) happen only where the value enters the system.
- **Construct, then trust**: a value with an invariant has unexported fields and a constructor `NewX(...) (X, error)`; code outside the package cannot build an invalid one. When the zero value is not a valid state, the type documents that and every method of it fails safe on it.
- **Enums are typed constants**: `type Status int` (or `string`) with `const` values of that type; with `iota`, zero is `StatusUnknown` (or starts at `iota + 1`) so an unset field is not a valid state. A `switch` on an enum is exhaustive (`exhaustive`); `default` does not count as handling.
- **Sealed interfaces for sum types**: an interface with an unexported marker method and a `//sumtype:decl` comment; a type switch over it is exhaustive (`gochecksumtype`), and `default` does not count.
- **Type assertions**: only the comma-ok form or a type switch (`forcetypeassert`); `errors.As` or `errors.AsType` (Go 1.26+) for errors, never an assertion on an `error` value.
- **Errors are values that are checked**: every returned error is handled or returned (`errcheck`, `_ =` included); wrapped with `fmt.Errorf("...: %w", err)`; compared with `errors.Is`/`errors.As`, never `==` against a wrapped error or `strings.Contains(err.Error(), ...)` (`errorlint`).
- **Nil**: a function returns either a value or an error, never `nil, nil` (`nilnil`); a typed `nil` pointer stored in an interface is not `nil`, so a function that returns an interface returns a literal `nil`. Writing to a `nil` map panics; constructors initialize maps.
- **Runtime boundary**: external data (request bodies, files, env vars, queue messages, database rows) is decoded into a typed struct and then validated by its constructor; unknown JSON fields are rejected (`Decoder.DisallowUnknownFields`, or `json.RejectUnknownMembers(true)` with `encoding/json/v2`). Inside the boundary, values are not re-validated.
- **`reflect` and `unsafe`**: not in domain code. `unsafe` only in a package whose purpose it is, with the invariant comment ([Markers](#markers-and-comment-syntax)) and a test; `reflect` behind a typed API.
- **Suppression**: only `//nolint:<linter> // <reason>` on the line or the declaration that triggers it. `nolintlint` enforces a named linter and an explanation and reports a directive that suppresses nothing; delete it then. Forbidden: a bare `//nolint`, `//nolint:all`, a `//nolint` on a package clause or file, an `exclusions` rule in the configuration that covers source paths, `issues.new-from-rev` or `new-from-patch` used to hide existing findings without a linked issue. A suppression you meet in code you change gets a linter name and a reason, never a copy.
- **Configuration only gets stricter**: never disable a linter, lower a setting, add an exclusion, or add a build tag that hides a file to make code pass.
- **API bans**: when a bug class is "called API X where Y was required" (`math/rand` for secrets, `http.Get` without a timeout, `time.Now` inside domain logic), the structural fix is a `forbidigo` pattern or a `depguard` rule with `msg`/`desc` = `"<why> (#issue); use <replacement>"`.

## Language Features by Version

Use a row only when the `go` directive is at or above it. Run `go fix -diff ./...` after raising the floor: its modernizers rewrite to the newer forms.

| Floor | Adds |
|-------|------|
| 1.21 | `min`, `max`, `clear` builtins; `slices`, `maps`, `cmp`, `log/slog`; the `go` directive is enforced as a minimum |
| 1.22 | A new loop variable per iteration; `range` over integers; `math/rand/v2`; method and wildcard patterns in `http.ServeMux`; `cmp.Or` |
| 1.23 | Range over functions (`iter.Seq`, `iter.Seq2`), `slices.Collect`, `maps.Keys` iterators, `unique`, timers collected when unreferenced |
| 1.24 | Generic type aliases; `os.Root`; `testing.B.Loop`, `T.Context`, `T.Chdir`; `tool` directive; `crypto/mlkem`, `crypto/sha3`, `crypto/hkdf`, `crypto/pbkdf2`; `weak`; JSON `omitzero`; `strings.Lines`, `SplitSeq`, `FieldsSeq` |
| 1.25 | `sync.WaitGroup.Go`; `testing/synctest`; `T.Output`, `T.Attr`; container-aware `GOMAXPROCS`; `go.mod` `ignore`; `reflect.TypeAssert` |
| 1.26 | `new(expr)`; self-referential generic constraints; `errors.AsType`; `crypto/hpke`; `slog.NewMultiHandler`; `T.ArtifactDir`; the Green Tea GC; `go fix` modernizers |
| 1.27 | Generic methods (not in interfaces); field selectors as struct literal keys; `encoding/json/v2` and `jsontext` (stricter defaults: invalid UTF-8 and duplicate names rejected; the v1 `encoding/json` API runs on it and keeps its v1 behaviour); `crypto/mldsa`; `strings.CutLast`, `bytes.CutLast`; `testing/synctest.Sleep`; the goroutine leak profile |

## Language Server

Go form of the language-server rule in `stack/SKILL.md`. `.go` files go through `scripts/go-lsp.sh`.

- **Server**: gopls — the one a `tool` directive of the root `go.mod` pins (`go tool gopls`), else the one on `PATH`, then in `$(go env GOBIN)` and `$(go env GOPATH)/bin`; the launcher says on stderr when it is missing. It runs from the project root and uses the `go.work` or `go.mod` it finds there, with the toolchain the `go` and `toolchain` directives select.
- **Diagnostics**: compiler errors for the whole workspace, vet analyzers, staticcheck checks (switched on in `.lsp.json`), and modernizer hints for the packages of the files it has open. golangci-lint findings are not among them.
- **What to ask**: hover for the type of an expression, the method set of a type, and the signature and docs of a dependency symbol at the required version; go to definition into `$(go env GOMODCACHE)` before relying on an API; find references before changing an exported signature, a struct field, or an interface method; go to implementation on an interface for its implementors (and on a type for the interfaces it satisfies) — Go's structural typing hides both from a text search.
- **Limits**: gopls analyses one build configuration — the host `GOOS`/`GOARCH` and no extra tags — so files behind other `//go:build` constraints are not type-checked there; generated code is stale until `go generate` runs; a module outside the workspace is invisible. The commands above stay the gate.

## Post-Quantum Cryptography

Go forms of the post-quantum rule in `stack/SKILL.md`. Versions are those of December 2026; check the current ones before you rely on them.

- **Toolchain floor**: post-quantum key exchange lives in `crypto/tls` itself, so the toolchain that builds the binary decides; `go version -m <binary>` shows it. Go 1.24+ prefers `X25519MLKEM768`; Go 1.26+ adds `SecP256r1MLKEM768` and `SecP384r1MLKEM1024` to the defaults; Go 1.27 adds ML-DSA signatures (`MLDSA44`, `MLDSA65`, `MLDSA87`) to TLS 1.3 and `crypto/x509`.
- **TLS**: a `tls.Config` with `CurvePreferences` left `nil` gets the hybrid groups, for clients and servers, in TLS 1.3 only. A `CurvePreferences` list without `tls.X25519MLKEM768`, `MaxVersion: tls.VersionTLS12`, or `GODEBUG` `tlsmlkem=0` (in the environment, a `godebug` line in `go.mod`, or `//go:debug` in the main package) turns it off.
- **Libraries on `crypto/tls`**: `net/http`, `google.golang.org/grpc` credentials, `quic-go`, database drivers (`pgx`, `go-sql-driver/mysql`), `go-redis`, and AWS, GCP, and Azure SDKs follow the toolchain's defaults unless the code sets `CurvePreferences`. Read each `tls.Config` the project builds.
- **Primitives outside TLS**: `crypto/mlkem` (Go 1.24+) for ML-KEM-768/1024, `crypto/hpke` (Go 1.26+) for hybrid public-key encryption, `crypto/mldsa` (Go 1.27+) for ML-DSA. The standard library has no SLH-DSA; `github.com/cloudflare/circl` provides it. In FIPS 140-3 mode (`GOFIPS140`), the v1.0.0 module has no ML-DSA; v1.26.0 and later have it.
- **SSH**: `golang.org/x/crypto/ssh` offers `mlkem768x25519-sha256` in its default key exchanges in current versions (check `defaultKexAlgos` of the pinned version); a `Config.KeyExchanges` list without it turns it off. Host and user keys stay classical.
- **Tokens**: `github.com/golang-jwt/jwt/v5` and `github.com/go-jose/go-jose/v4` have classical asymmetric algorithms only; ML-DSA JWS needs a library that implements it on `crypto/mldsa` — check before you choose one. `HS256` is symmetric and not a gap.
- **OpenSSL-backed builds**: toolchains that route crypto through OpenSSL (`golang-fips/openssl`, the Microsoft build of Go, `GOEXPERIMENT=boringcrypto`) follow the linked library: OpenSSL 3.5+ for post-quantum algorithms, and BoringCrypto mode has none of the hybrid groups.

```bash
go version -m <binary> | grep -E '^\s+(go|build\s+(GOEXPERIMENT|DefaultGODEBUG))'   # toolchain and GODEBUG defaults baked in
rg -n --type go 'CurvePreferences|MaxVersion|VersionTLS12|tlsmlkem|tlssecpmlkem|KeyExchanges|rsa\.GenerateKey|ecdsa\.GenerateKey|ed25519\.GenerateKey|SigningMethod(RS|ES|PS|EdDSA)'
rg -n '^godebug|//go:debug' go.mod $(rg -l --type go '//go:debug' || true)
go mod why -m github.com/golang-jwt/jwt/v5                        # for each classical-only module above
```

## Knowledge Skills

None. Verify newer language features and APIs against the `go` directive and the table above; `go fix -diff` and the `modernize` linter list the rewrites the floor allows.
