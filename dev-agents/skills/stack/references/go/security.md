# Go — Security & Maintenance Rules

The standard library carries most of the security surface (`crypto/tls`, `net/http`, `html/template`, `os`), so the toolchain that builds the binary is a dependency like any module: its vulnerabilities are reported as `stdlib` and fixed by building with a newer patch release.

## Dependency Security

### Advisory audit

`govulncheck ./...` matches the Go vulnerability database (`vuln.go.dev`, `GO-YYYY-NNNN` ids with CVE and GHSA aliases) against the module graph and the toolchain, then keeps only the vulnerable symbols the code can reach through its call graph. Reachability is the default (`-scan symbol`); the summary also counts vulnerabilities in imported packages and required modules that no call reaches.

```bash
govulncheck ./...                          # reachable vulnerabilities; non-zero exit when one is found
govulncheck -show verbose ./...            # also lists the imported-but-not-called and required-but-not-imported ones
govulncheck -show traces ./...             # full call stack from your code to each vulnerable symbol
govulncheck -test -tags integration ./...  # include test files and the build tags CI uses
govulncheck -mode=binary ./bin/server      # what a built binary contains (symbols in the binary, toolchain version)
govulncheck -format sarif ./... > govulncheck.sarif   # for code scanning; json/sarif/openvex exit 0, gate on the text run
osv-scanner scan source -r .               # OSV / GHSA cross-check of every go.mod in the repo
```

A vulnerability that is required but not called is still upgraded in the next PR: a later code change can reach it, and other scanners report it anyway. A `stdlib` finding is closed by the Go patch release named in the advisory: raise the `toolchain` line or the Go version CI and the release build use (`go version -m <binary>` proves what shipped).

### Module integrity

`go.sum` pins the hash of every module version, and the checksum database (`sum.golang.org`) proves that everyone sees the same content for a version, so a tag moved after publication is detected.

- **Read-only builds**: `-mod=readonly` is the default outside vendor mode: a build that needs a `go.mod` change fails instead of rewriting it. CI never sets `GOFLAGS=-mod=mod`; `go mod tidy -diff` reports drift without writing.
- **Cache verification**: `go mod download && go mod verify` checks the module cache against `go.sum` before a release build.
- **Proxy and checksum database**: keep `GOPROXY=https://proxy.golang.org,direct` (or a company proxy) and `GOSUMDB` at its default. `GOSUMDB=off`, `GONOSUMDB` or `GOPRIVATE` patterns wider than the organization's own module paths, `GOINSECURE`, and `GOFLAGS=-insecure` in CI or Dockerfiles turn verification off.
- **Private modules**: `GOPRIVATE=<org-prefix>/*` keeps internal module paths away from the public proxy and checksum database; credentials for private hosts come from `GOAUTH` or `.netrc` in the CI secret store, never from a URL in `go.mod` or a committed config.
- **Toolchain downloads**: a `go` or `toolchain` line newer than the local Go makes the `go` command download `golang.org/toolchain` from the proxy, verified against the checksum database. `GOTOOLCHAIN=local` forbids the switch; CI pins the toolchain explicitly instead of trusting whatever the module asks for.
- **Vendoring**: with `vendor/` present, builds use it and nothing else; `go mod verify` does not check `vendor/`. A hand edit in `vendor/` is a silent fork: `go mod vendor` in a scratch clone followed by a diff proves the directory matches `go.mod`.

No Go module runs code on `go get` or `go build`: there are no install scripts. Build-time code is cgo (C compiled with flags the `#cgo` lines request, checked against an allowlist), `//go:generate` commands (run only by `go generate`), `go tool` dependencies, and test code.

### License and source policy

The `go` command ships no license gate; enforce an allowlist in CI with `osv-scanner --licenses` or `go-licenses check ./...` (`github.com/google/go-licenses`). A `replace` directive that points a dependency at a fork or a local path changes what ships; each one carries a comment with the reason and an issue to remove it.

### Outdated dependencies

```bash
go list -m -u all                         # every module with a newer version; retracted ones marked (`-json` adds `Deprecated`)
go get <module>@<version> && go mod tidy  # move one module; review its changelog and the go.mod diff first
go get -u=patch ./...                     # patch releases only
```

Minimal version selection means one `go get` can raise other modules and the `go` directive: read the full `go.mod` diff before committing it with `go.sum`.

## Unsafe Code Management

Escape hatches in this profile: `unsafe` (pointer arithmetic, `unsafe.Pointer` conversions, `unsafe.String`/`unsafe.Slice`), cgo (`import "C"`), `//go:linkname`, `reflect` that writes values or builds types, `any` and unchecked type assertions on external data, `encoding/gob` on untrusted input, `text/template` producing HTML, `template.HTML`/`template.JS`/`template.URL` conversions, `os/exec` with `sh -c`, and `//nolint`. Each one carries the comment from [toolchain.md](toolchain.md#markers-and-comment-syntax) and sits behind a narrow, typed API in one package.

```go
// Package rawbuf is the only package that imports unsafe.
package rawbuf

import "unsafe"

// String views b as a string without copying.
func String(b []byte) string {
	// b is never modified after this call: callers pass buffers they own and discard.
	return unsafe.String(unsafe.SliceData(b), len(b))
}
```

cgo code runs without Go's memory safety: lengths and pointers crossing into C come from Go values, every `C.CString` and `C.malloc` has a matching `C.free`, and C never keeps a Go pointer after the call returns (`GODEBUG=cgocheck=1`, the default, catches some violations at run time). Test cgo packages with `-race` and, where the C toolchain supports it, `go test -asan`.

`//go:linkname` to a standard-library internal is rejected by the linker from Go 1.23 unless the symbol is marked for it; `-ldflags=-checklinkname=0` to get around that is a finding.

**Measure the footprint:**

```bash
rg -n --type go 'unsafe\.|import "C"|//go:linkname|reflect\.(NewAt|Value\.Set|MakeFunc)|template\.(HTML|JS|URL|HTMLAttr|CSS)\(|//nolint'
go list -deps -f '{{if not .Standard}}{{range .Imports}}{{if eq . "unsafe"}}{{$.ImportPath}}{{end}}{{end}}{{end}}' ./...   # dependencies importing unsafe
go list -deps -f '{{if not .Standard}}{{with .CgoFiles}}{{$.ImportPath}}{{end}}{{end}}' ./...                               # dependencies using cgo
```

## Input Validation

```go
type SignupRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

type Signup struct {
	email    Email
	password Password
}

func DecodeSignup(w http.ResponseWriter, r *http.Request) (Signup, error) {
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10))
	dec.DisallowUnknownFields()
	var req SignupRequest
	if err := dec.Decode(&req); err != nil {
		return Signup{}, fmt.Errorf("decode signup: %w", err)
	}
	if dec.Decode(&struct{}{}) != io.EOF {
		return Signup{}, errors.New("decode signup: trailing data")
	}
	email, err := ParseEmail(req.Email)
	if err != nil {
		return Signup{}, err
	}
	password, err := NewPassword(req.Password) // length 8..128
	if err != nil {
		return Signup{}, err
	}
	return Signup{email: email, password: password}, nil
}
```

`MaxBytesReader` caps the body (or `http.MaxBytesHandler` for the whole server), `DisallowUnknownFields` rejects mass assignment, the trailing-data check rejects a second JSON value, and the constructors produce types that cannot hold an invalid value ([Type Safety Policy](toolchain.md#type-safety-policy)). Decoding into `any` turns every number into `float64`, so ids above 2^53 silently lose precision; decode ids into a defined integer or string type.

## SQL Injection Prevention

```go
// ❌ DANGEROUS
db.QueryContext(ctx, fmt.Sprintf("SELECT * FROM users WHERE id = '%s'", userID))
db.QueryContext(ctx, "SELECT * FROM users WHERE id = '"+userID+"'")

// ✅ SAFE: placeholders ($1 for PostgreSQL drivers, ? for MySQL and SQLite)
db.QueryRowContext(ctx, "SELECT id, email FROM users WHERE id = $1", userID)
```

Identifiers (table, column, `ORDER BY` direction) cannot be placeholders: map them from a typed enum to a constant string. `sqlc` and query builders that take placeholders keep queries static; `squirrel.Expr` and GORM `Raw`/`Where` with a formatted string are the escape hatches to grep for. `rows.Err()` and `rows.Close()` are checked (`rowserrcheck`, `sqlclosecheck`).

## Command Injection Prevention

```go
// ❌ DANGEROUS: the shell parses the string
exec.CommandContext(ctx, "sh", "-c", "convert "+file+" out.png")

// ✅ SAFE: no shell, discrete arguments, end of options marked, bounded by the context
exec.CommandContext(ctx, "/usr/bin/convert", "--", file, "out.png")
```

`exec.Command` never invokes a shell; argument injection (`file` starting with `-`) still needs `--`. Since Go 1.19, `exec.LookPath` does not resolve a program name in the current directory; an absolute path removes `PATH` from the question.

## Path Traversal Prevention

```go
// Opened once at startup; every access goes through it.
root, err := os.OpenRoot("/var/data")
if err != nil {
	return fmt.Errorf("open data root: %w", err)
}

func readUpload(root *os.Root, name string) ([]byte, error) {
	f, err := root.Open(name) // fails for "../x", absolute paths, and symlinks that leave the root
	if err != nil {
		return nil, fmt.Errorf("open %q: %w", name, err)
	}
	defer f.Close()
	return io.ReadAll(io.LimitReader(f, maxUpload))
}
```

`os.Root` (Go 1.24+, more methods in 1.25) blocks `..`, absolute names, and symlinks that escape; `os.OpenInRoot` is the one-shot form and `root.FS()` gives an `fs.FS` for `http.FileServerFS`. Below Go 1.24, check names with `filepath.IsLocal` before `filepath.Join`; `filepath.Join(base, name)` cleans `..` away from `base` and does not stop symlinks. `os.DirFS` and `http.Dir` follow symlinks out of the directory. Archive members (`archive/zip`, `archive/tar`) are names from input: write them through an `os.Root`, or reject names for which `filepath.IsLocal` is false.

## Deserialization and Resource Limits

- **`encoding/gob`** is documented as not hardened against adversarial input: never decode gob from an untrusted peer. `encoding/json`, `encoding/xml` (no external entities), and protobuf are the formats for untrusted data.
- **Body and stream caps**: `http.MaxBytesReader` on every request body, `io.LimitReader` on every other reader from outside, `http.Server.MaxHeaderBytes`; `Server.MaxHeaderValueCount` (Go 1.27) caps repeated header values.
- **Decompression bombs**: `gzip`, `zlib`, `flate`, `zip` members, and image decoders on input are read through `io.LimitReader` with a total-size cap and an entry-count cap; check `image.DecodeConfig` dimensions before `image.Decode`.
- **Allocation sizes from input**: `make([]T, n)` with `n` from a header or length prefix; integer conversions that truncate (`int32(n)`, gosec G115) before a bounds check.

## Network Hardening

### HTTP server

```go
srv := &http.Server{
	Addr:              addr,
	Handler:           http.MaxBytesHandler(mux, 1<<20),
	ReadHeaderTimeout: 5 * time.Second,
	ReadTimeout:       30 * time.Second,
	WriteTimeout:      30 * time.Second,
	IdleTimeout:       120 * time.Second,
	MaxHeaderBytes:    64 << 10,
}
```

`http.ListenAndServe(addr, h)` and a `Server` without `ReadHeaderTimeout` have no timeouts (Slowloris; gosec G112, G114). Long-lived routes (streaming, WebSocket) extend their deadline per request with `http.NewResponseController(w).SetWriteDeadline`. `net/http/pprof` registers on `http.DefaultServeMux` when imported: serve the application on its own mux and pprof only on a private listener (gosec G108). `httputil.ReverseProxy` uses `Rewrite`, not the deprecated `Director`; `Rewrite` strips inbound `Forwarded` and `X-Forwarded-*` headers.

### HTTP client and SSRF

`http.DefaultClient`, `http.Get`, and `http.Post` have no timeout: build a `http.Client` with `Timeout` and send requests created with `http.NewRequestWithContext` (`noctx`). For URLs from input, check the resolved address in the dialer, after DNS, so rebinding cannot bypass it:

```go
dialer := &net.Dialer{
	Timeout: 5 * time.Second,
	ControlContext: func(_ context.Context, _, address string, _ syscall.RawConn) error {
		ap, err := netip.ParseAddrPort(address)
		if err != nil {
			return err
		}
		ip := ap.Addr().Unmap()
		if ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsUnspecified() || ip.IsMulticast() {
			return fmt.Errorf("blocked address %s", ip)
		}
		return nil
	},
}
```

Use it as the `DialContext` of a dedicated `http.Transport` with `Proxy: nil` (a proxy would do the dialing), allowlist schemes (`https` only), and set `CheckRedirect` to cap or refuse redirects.

### TLS

Keep `tls.Config` minimal: `MinVersion: tls.VersionTLS12` or `VersionTLS13`, no `CipherSuites`, `CurvePreferences` left `nil` ([Post-Quantum Cryptography](#post-quantum-cryptography)), never `InsecureSkipVerify: true` outside tests (gosec G402). A custom `VerifyPeerCertificate` or `VerifyConnection` runs in addition to normal verification only when `InsecureSkipVerify` is false. `golang.org/x/crypto/ssh` clients use `knownhosts.New`, never `ssh.InsecureIgnoreHostKey` (gosec G106).

## Secrets Management

```go
// ❌ NEVER
const apiKey = "sk-1234567890abcdef"
// ❌ NEVER: -ldflags "-X main.apiKey=..." — build settings, -ldflags included, are readable with `go version -m`

// ✅ Loaded once at startup, kept out of logs
type Secret struct{ value string }

func (Secret) String() string                 { return "[REDACTED]" }
func (Secret) LogValue() slog.Value           { return slog.StringValue("[REDACTED]") }
func (s Secret) MarshalJSON() ([]byte, error) { return []byte(`"[REDACTED]"`), nil }
func (s Secret) Reveal() string               { return s.value }

func LoadConfig() (Config, error) {
	key, ok := os.LookupEnv("APP_API_KEY")
	if !ok || key == "" {
		return Config{}, errors.New("APP_API_KEY not set")
	}
	return Config{APIKey: Secret{value: key}}, nil
}
```

`fmt`'s `%v` and `%+v` print every field of a struct unless the type has a `String` method; `slog` uses `LogValue`. Never log a config struct, an `*http.Request` with its headers, or an error that wraps a DSN. Tokens and ids come from `crypto/rand` (`rand.Text()` from Go 1.24, `rand.Read`), never `math/rand` or `math/rand/v2` (gosec G404; the [lint baseline](init.md#lint-baseline) bans `math/rand`); compare them with `subtle.ConstantTimeCompare` or `hmac.Equal`. Strings are immutable and the garbage collector copies freely: zeroizing a secret is best effort, a hardening note only.

## Password Hashing

```go
import "golang.org/x/crypto/argon2"

const (
	argonTime    = 1
	argonMemory  = 64 * 1024 // KiB
	argonThreads = 4
	argonKeyLen  = 32
)

func HashPassword(password Password) (PasswordHash, error) {
	salt := make([]byte, 16)
	if _, err := rand.Read(salt); err != nil { // crypto/rand
		return PasswordHash{}, err
	}
	key := argon2.IDKey([]byte(password.Reveal()), salt, argonTime, argonMemory, argonThreads, argonKeyLen)
	return PasswordHash{salt: salt, key: key, time: argonTime, memory: argonMemory, threads: argonThreads}, nil
}

func (h PasswordHash) Verify(password Password) bool {
	key := argon2.IDKey([]byte(password.Reveal()), h.salt, h.time, h.memory, h.threads, uint32(len(h.key)))
	return subtle.ConstantTimeCompare(key, h.key) == 1
}
```

Store the parameters with the hash so they can be raised later. `golang.org/x/crypto/bcrypt` is acceptable and has a 72-byte input limit (it returns `ErrPasswordTooLong`); `crypto/pbkdf2` (Go 1.24+) only where a standard demands PBKDF2.

## Post-Quantum Cryptography

Toolchain floors, libraries, and check commands: [toolchain.md](toolchain.md#post-quantum-cryptography). Closing a `PQC gap`, in order of preference:

1. Build with a supported toolchain (Go 1.24+ for `X25519MLKEM768`, Go 1.27 for ML-DSA in TLS and `crypto/x509`) and remove every `CurvePreferences` list without `tls.X25519MLKEM768`, every `MaxVersion: tls.VersionTLS12` cap, and every `tlsmlkem=0` setting (environment, `godebug` in `go.mod`, `//go:debug`); upgrade `golang.org/x/crypto` until `ssh` offers `mlkem768x25519-sha256`.
2. Move key establishment to `crypto/mlkem` or `crypto/hpke`, signatures to `crypto/mldsa` (SLH-DSA from `github.com/cloudflare/circl`), and tokens to a JOSE library that implements ML-DSA; replace pre-standard Kyber or Dilithium code and builds whose crypto backend has no hybrid groups (`GOEXPERIMENT=boringcrypto`, OpenSSL below 3.5).
3. When the library, the protocol, or the peer has no post-quantum path yet, keep the code working, keep the risk issue open with the upstream tracking link, and say so in the handoff.

Raising the `go` directive of a published module is a breaking change for its consumers: state it in the handoff.

## Error Handling Security

```go
// ❌ BAD: leaks which part failed, and skips the hash for unknown users
user, err := users.ByName(ctx, name)
if errors.Is(err, ErrNotFound) {
	return Token{}, errors.New("user not found")
}
if !user.Hash.Verify(password) {
	return Token{}, errors.New("wrong password")
}

// ✅ GOOD: one generic failure, the same work on both paths, details logged server-side
user, err := users.ByName(ctx, name)
hash := dummyHash
if err == nil {
	hash = user.Hash
}
ok := hash.Verify(password)
if err != nil || !ok {
	slog.WarnContext(ctx, "login failed", "user", name, "err", err)
	return Token{}, ErrAuthFailed
}
```

HTTP handlers return a generic message to the client (`http.Error(w, "internal error", http.StatusInternalServerError)`) and log the wrapped error; never write `err.Error()` into a response. A handler panic is recovered by `net/http` per request, but a panic in a goroutine the handler starts ends the process.

## Checklist Additions

- [ ] `govulncheck ./...` (with the CI tags and `-test`) reports no called vulnerability; the release toolchain is the newest patch release of a supported Go
- [ ] `go.sum` committed, `GOFLAGS` without `-mod=mod`, `GOSUMDB` on, `GONOSUMDB`/`GOPRIVATE` limited to the organization's own paths, `vendor/` matches `go mod vendor`
- [ ] No secret in source, in `-ldflags -X`, in a `fmt`/`slog` output, or in a committed `.env`
- [ ] Every escape hatch (`unsafe`, cgo, `//go:linkname`, `reflect` writes, `template.HTML`, `sh -c`, `encoding/gob` on input, `//nolint:gosec`) documented and wrapped
- [ ] Every request body capped, every `http.Server` has `ReadHeaderTimeout`, every `http.Client` a `Timeout`; outbound URLs from input pass a dial-time address check
- [ ] Passwords hashed with argon2id (or bcrypt); tokens from `crypto/rand`, compared in constant time
- [ ] Binaries built with Go 1.24+, no `tls.Config` or `GODEBUG` setting drops the hybrid group, no classical-only token or signature library on a new path, and every remaining `PQC gap` has an open risk issue
- [ ] `gosec` enabled in the [lint baseline](init.md#lint-baseline), with `depguard`/`forbidigo` entries for the unsafe APIs the project forbids

## Tools

```bash
govulncheck ./...                       # reachable advisories from vuln.go.dev
govulncheck -mode=binary <binary>       # what a release binary contains
osv-scanner scan source -r .            # OSV / GHSA cross-check
go mod verify                           # module cache matches go.sum
golangci-lint run --enable-only gosec   # security rules alone, for triage
go list -m -u all
```

`gosec` runs inside golangci-lint; tune it in `linters.settings.gosec` (`excludes` takes rule ids such as `G104`) only with a reason recorded next to the entry, and prefer `//nolint:gosec // G304: <reason>` on the one line over a project-wide exclude.
