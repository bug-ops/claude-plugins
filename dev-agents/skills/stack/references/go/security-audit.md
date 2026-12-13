# Go — Security Audit Checklist

Language checklist for the `security-audit` protocol; section numbers match the protocol. Covers Go modules and workspaces: services, CLIs, and libraries. Read-only scope covers source files, `go.mod`, `go.sum`, `go.work`, `vendor/modules.txt`, the golangci-lint configuration, Dockerfiles, and CI workflows; building, vetting, linting, running the tests, and `govulncheck` are allowed (they write only to the build and module caches). Commands that rewrite files (`go mod tidy` without `-diff`, `go get`, `go mod vendor`, `go fix` without `-diff`) run in a scratch clone only. Extra reference frameworks: the OWASP Cheat Sheet Series, the Go security best practices page (go.dev/doc/security/best-practices), the Go security policy, and the package docs of `crypto/tls`, `net/http`, `html/template`, and `os` (`Root`). Exclude `vendor/`, `testdata/`, and generated files (`// Code generated ... DO NOT EDIT.`) from every search unless the item names them; secure-coding rules are in [security.md](security.md).

## 1. Dependency Vulnerabilities

```bash
govulncheck ./...                              # reachable vulnerabilities in modules and the toolchain (stdlib)
govulncheck -show verbose -test ./...          # plus imported-but-not-called and required-only ones, test code included
govulncheck -mode=binary <release-binary>      # what actually shipped (module versions and toolchain from build info)
osv-scanner scan source -r .                   # OSV + GHSA across every go.mod in the repo
go list -m -u -f '{{if or .Retracted .Deprecated}}{{.Path}} {{.Version}} retracted={{.Retracted}} deprecated={{.Deprecated}}{{end}}' all
go mod why -m <module>                         # which import path pulls a vulnerable module in
```

Repeat with each `-tags` set and `GOOS`/`GOARCH` the release builds; `govulncheck` analyses one build configuration.

- **Matched advisories** — record the `GO-YYYY-NNNN` id with its CVE and GHSA aliases, and the reachability level govulncheck reports: called (symbol), imported (package), or required (module). A called vulnerability on the request path is the full severity; imported and required are lower but still listed.
- **Standard library** — findings in module `stdlib` are fixed by the toolchain: compare the Go version of the release build (`go version -m <binary>`, the CI `setup-go` version, the Dockerfile `golang:` tag) with the fixed version in the advisory. A release built with an unsupported Go (below the two newest majors) gets no security fixes at all.
- **Retracted and deprecated** — a required version the author retracted, or a module whose `go.mod` carries a `// Deprecated:` comment.
- **Unmaintained** — no tagged release and open security issues for years; an archived repository; a module consumed only at a pseudo-version of an old commit.
- **Vendored and copied code** — `vendor/` is scanned through `go.mod`, but a hand edit there is not; code copied into `internal/third_party/` or similar is invisible to every scanner: identify the upstream version and check it by hand.
- **Pins that hold a vulnerable version** — a `replace` to an old version or a fork, an `exclude` that blocks the fixed release, or a `go.work` `replace` that differs from the modules' own `go.mod`.
- **Multiple major versions** — `/v2` and `/v3` of the same module both in `go list -m all` double the audit surface.
- **Licenses** — no built-in gate; check the project's license tool (`go-licenses`, `osv-scanner --licenses`).

## 2. Unsafe and Escape-Hatch Code (`unsafe`)

```bash
rg -n --type go 'unsafe\.|import "C"|//go:linkname|//go:nosplit|//go:noescape'
rg -n --type go 'reflect\.(NewAt|MakeFunc)|\.Elem\(\)\.Set|map\[string\](any|interface\{\})'
rg -n --type go '//nolint|#nosec'
go list -deps -f '{{if not .Standard}}{{range .Imports}}{{if eq . "unsafe"}}{{$.ImportPath}}{{end}}{{end}}{{end}}' ./...
go list -deps -f '{{if not .Standard}}{{with .CgoFiles}}{{$.ImportPath}}{{end}}{{end}}' ./...
golangci-lint run --enable-only gosec,forcetypeassert,errcheck --issues-exit-code 0
```

- **`unsafe` without an invariant** — every `unsafe.Pointer` conversion, `unsafe.String`, `unsafe.Slice`, and pointer arithmetic needs the comment from [toolchain.md](toolchain.md#markers-and-comment-syntax) and must follow the `unsafe.Pointer` conversion rules (`go vet`'s `unsafeptr` catches some violations). Lengths or offsets from input reaching `unsafe` code are memory corruption.
- **cgo** — buffers and lengths from input crossing into C; `C.CString`/`C.malloc` without `C.free`; Go pointers retained by C; a C library pulled in by a dependency (listed above) that has its own advisories outside the Go database. `GODEBUG=cgocheck=0` in the environment or a `//go:debug` line is a finding.
- **`//go:linkname`** — pulls into runtime or standard-library internals that change between releases; `-ldflags=-checklinkname=0` in the build is a finding.
- **Type confusion** — an unchecked type assertion (`v.(T)`) on decoded data panics; `map[string]any` from `json.Unmarshal` handed to domain code trusts a shape nothing checked; `reflect` writes driven by input field names (mass assignment through reflection).
- **Suppressions** — `//nolint:gosec`, `//nolint:errcheck`, and `#nosec` without a rule id and a reason, a bare `//nolint`, and `linters.exclusions` rules or `gosec.excludes` entries that cover source paths ([lint baseline](init.md#lint-baseline)).
- **Data races** — the race detector is the only evidence; a request-path package whose tests never ran under `-race` has none. Concurrent map writes are a fatal error, and a race on a slice or interface value can corrupt memory: in Go a race is a safety bug, not only a logic bug.

## 3. Secrets and Sensitive Data

```bash
rg -n -i 'api[_-]?key|secret|password|passwd|token|BEGIN (RSA|EC|OPENSSH) PRIVATE KEY' --type go
rg -n --hidden -i 'ldflags.*-X|://[^/@ ]+:[^/@ ]+@|GOAUTH|machine .* password' -g '*.{yml,yaml,toml,json,mk,sh}' -g 'Makefile' -g 'Dockerfile*' -g '!vendor'
rg -n --type go '//go:embed'
```

- **Secrets in source and builds** — string constants, struct defaults, `-ldflags "-X pkg.var=<secret>"` (build settings, `-ldflags` included, are readable with `go version -m` on the binary), files embedded with `//go:embed` (`.env`, keys, certificates with private keys), and committed `.env` or `config.yaml`.
- **Secrets in logs and errors** — a config struct printed with `%v`/`%+v` or passed to `slog` without a `String`/`LogValue` redaction; `httputil.DumpRequest` output with `Authorization` and `Cookie`; an error that wraps a DSN or a URL with credentials (`*url.Error` includes the URL); `err.Error()` written into an HTTP response.
- **Debug endpoints** — `net/http/pprof` or `expvar` imported for side effects registers on `http.DefaultServeMux`; when the application serves that mux on a public listener, heap profiles and `cmdline` leak memory contents and flags.
- **Module credentials** — `.netrc`, `GOAUTH`, or a token in a `GOPROXY` URL committed or printed in CI logs; private module paths sent to the public proxy because `GOPRIVATE` is unset (an information leak).
- **Lingering secrets** — strings are immutable and the garbage collector moves memory: zeroizing is best effort; long-lived keys in `[]byte` cleared after use is a hardening note only.

## 4. Input Validation and Injection

```bash
rg -n --type go '(Query|QueryRow|Exec|Prepare)(Context)?\(\s*[^,]*(fmt\.Sprintf|\+ )'
rg -n --type go 'exec\.Command(Context)?\(\s*[^,]*"(sh|bash|cmd|powershell)(\.exe)?"'
rg -n --type go '"text/template"|template\.(HTML|JS|URL|HTMLAttr|CSS|JSStr|Srcset)\('
rg -n --type go 'filepath\.Join\(|os\.(Open|OpenFile|ReadFile|Create|WriteFile|Remove|RemoveAll)\(|http\.(Dir|ServeFile)\(|os\.DirFS\('
rg -n --type go 'gob\.NewDecoder|json\.Unmarshal\([^)]*&?\w*any|map\[string\](any|interface\{\})'
golangci-lint run --enable-only gosec --issues-exit-code 0   # G201/G202 SQL, G204 exec, G203 template, G304/G305 paths, G115 conversions
```

- **Boundary parsing** — request bodies, query parameters, headers, env vars, files, and queue messages decoded into `any` or `map[string]any`, or into a struct without `DisallowUnknownFields` where extra fields matter; decoded values used without the constructor that validates them ([Type Safety Policy](toolchain.md#type-safety-policy)).
- **SQL injection** — `fmt.Sprintf` or concatenation into `Query`, `QueryRow`, `Exec`, `Prepare`, GORM `Raw`/`Where`/`Order`, `squirrel.Expr`, or `sqlx` named queries; identifiers (`ORDER BY` column and direction, table names) from input without an allowlist.
- **Command injection** — `exec.Command("sh", "-c", ...)` with input; arguments from input without `--` (argument injection into `git`, `tar`, `curl`, `ssh`); a program name from input.
- **Template injection and XSS** — `text/template` producing HTML; `html/template` fed `template.HTML`, `template.JS`, or `template.URL` built from input; a template parsed from input (`template.New(...).Parse(userInput)`, which also exposes every method of the data passed in).
- **Path traversal** — `filepath.Join(base, name)` with `name` from input and no `os.Root` or `filepath.IsLocal` check; `http.ServeFile` with a path from the request; `os.DirFS` and `http.Dir` following symlinks out of the tree; upload filenames used as paths.
- **Unsafe deserialization** — `encoding/gob` from an untrusted peer (documented as not hardened); `encoding/xml` and `json` on bodies without `http.MaxBytesReader`; YAML decoded from input into `any` without a size cap (alias expansion multiplies the input).
- **Integers and sizes** — `strconv.Atoi` results converted to a smaller type before the bounds check (gosec G109, G115); `make([]T, n)` or `bytes.Repeat` with `n` from input; length prefixes in binary protocols trusted before allocation.
- **ReDoS** — `regexp` is RE2 (linear time), so backtracking blowups do not apply; `regexp.MustCompile` of a pattern from input still panics on a bad pattern, and very large patterns cost memory — use `regexp.Compile` and cap the length.
- **Header and log injection** — header values from input are checked by `net/http` (CR/LF rejected), but log lines built with `fmt.Sprintf` from input allow forged entries; use `slog` attributes.

## 5. Cryptography

```bash
rg -n --type go '"crypto/(md5|sha1|des|rc4)"|"math/rand(/v2)?"|InsecureSkipVerify|MinVersion|MaxVersion|CipherSuites|CurvePreferences|InsecureIgnoreHostKey'
rg -n --type go 'subtle\.ConstantTimeCompare|hmac\.Equal|bytes\.Equal\(.*(mac|sig|token|hash)' -i
```

- **Weak algorithms** — `crypto/md5`, `crypto/sha1`, `crypto/des`, `crypto/rc4` for passwords, signatures, MACs, or tokens (gosec G401, G501–G505); AES in ECB built by hand from `cipher.Block`; CBC without a MAC. MD5 or SHA-1 for cache keys and ETags is not a finding.
- **Vetted libraries** — the standard library (`crypto/aes` with `cipher.NewGCM`, `crypto/hkdf`, `crypto/hpke`, `crypto/mlkem`, `crypto/mldsa`) and `golang.org/x/crypto` (`chacha20poly1305`, `argon2`, `bcrypt`, `nacl/secretbox`); hand-built constructions on `crypto/cipher` primitives need a reason.
- **Non-CSPRNG** — `math/rand` or `math/rand/v2` (including `rand.N`, `ChaCha8` with a fixed seed), `time.Now().UnixNano()`, or a counter for tokens, session ids, OTPs, nonces, salts, or reset links (gosec G404). Require `crypto/rand` (`rand.Text`, `rand.Read`).
- **Password KDF** — `golang.org/x/crypto/argon2` (`IDKey`), `bcrypt` (72-byte limit), `scrypt`, or `crypto/pbkdf2` with a high iteration count; a plain SHA-256 of a password is a finding.
- **Constant-time comparison** — `==`, `bytes.Equal`, or `strings.EqualFold` on MACs, API keys, or tokens leaks timing; require `hmac.Equal` or `subtle.ConstantTimeCompare`.
- **Nonces** — `cipher.AEAD.Seal` with a constant, counter-reset, or reused nonce; require a random nonce per message from `crypto/rand` (or `cipher.NewGCMWithRandomNonce`, Go 1.24+).
- **TLS configuration** — `InsecureSkipVerify: true` outside tests (gosec G402), a `VerifyPeerCertificate` that returns `nil` for everything, `MinVersion` below `tls.VersionTLS12`, a hand-picked `CipherSuites` list, `ssh.InsecureIgnoreHostKey` (gosec G106).
- **Post-quantum readiness** — run the commands from [toolchain.md](toolchain.md#post-quantum-cryptography) against the release binary, not only the `go` directive. Findings: a binary built with Go below 1.24; a `CurvePreferences` list without `tls.X25519MLKEM768`, a `MaxVersion: tls.VersionTLS12` cap, or `tlsmlkem=0` (environment, `godebug` in `go.mod`, `//go:debug`); a `golang.org/x/crypto/ssh` version or `KeyExchanges` list without `mlkem768x25519-sha256`; RSA, ECDSA, Ed25519, or X25519 keys used for signatures and key agreement with no post-quantum counterpart beside them; JWTs signed with `RS*`, `PS*`, `ES*`, or `EdDSA` only (`golang-jwt/jwt`, `go-jose`); pre-standard Kyber or Dilithium code; `GOEXPERIMENT=boringcrypto` or an OpenSSL-backed toolchain linked to OpenSSL below 3.5. For internet-facing services, check the handshake at the public endpoint (CDN, proxy, load balancer), not only at the Go process.

## 6. Authentication and Authorization

- **JWT** — `jwt.Parse` with a key function that does not check `token.Method` (or without `jwt.WithValidMethods`), so an `alg` from the token header picks the algorithm (key confusion, `none`); missing `jwt.WithAudience`, `WithIssuer`, or expiry checks; `ParseUnverified` on an authentication path.
- **Authorization placement** — middleware applied per route instead of on the router or the subtree (`http.ServeMux` patterns, chi or gin groups), so a new route is unprotected by default; object-level access without an owner filter in the query; gRPC services without a unary and a stream interceptor for auth (a stream interceptor is a separate hook).
- **Mass assignment** — a request decoded straight into a storage struct with privileged fields (`Role`, `IsAdmin`, `OwnerID`); one struct used for input and persistence; GORM `Updates(map)` from request data.
- **Sessions and cookies** — `http.Cookie` without `Secure`, `HttpOnly`, and `SameSite`; signing keys for `gorilla/securecookie` or sessions hardcoded or generated per process start (every restart logs everyone out, every replica disagrees); no session rotation on login.
- **Login flows** — distinct errors or timings for "no such user" and "wrong password" ([security.md](security.md)); tokens from `math/rand`; no rate limit on login and reset routes.
- **Context values** — authentication results stored in `context.Context` under a string key (collisions across packages); require an unexported key type.

## 7. Crash and Resource-Exhaustion DoS (`panics`)

```bash
rg -n --type go '\bgo func|\bgo \w+\('
rg -n --type go 'regexp\.MustCompile\(|\[\d*\]|\.\(\w+\)\s*$|panic\('
rg -n --type go 'http\.ListenAndServe(TLS)?\(|&http\.Server\{|http\.(Get|Post|Head)\(|http\.DefaultClient'
```

- **Panics outside the request boundary** — `net/http` recovers a panic per request, but a panic in a goroutine started by a handler, a consumer loop, or a worker pool ends the whole process; each `go` statement on the request path needs its own `recover` boundary or must not be able to panic. gRPC servers need a recovery interceptor.
- **Crash on malformed input** — unchecked type assertions, index and slice expressions with input-derived bounds, nil map writes, nil pointer dereferences on optional JSON fields (`*T` left `nil`), `regexp.MustCompile` or `template.Must` on input; a poison message that panics and is redelivered forever.
- **Missing timeouts** — `http.ListenAndServe` and a `Server` without `ReadHeaderTimeout` (Slowloris, gosec G112/G114); `http.DefaultClient`, `http.Get`, and clients without `Timeout`; database and RPC calls without a context deadline; `net.Conn` reads without `SetReadDeadline`.
- **Unbounded reads and allocation** — `io.ReadAll` on a request body or response without `http.MaxBytesReader`/`io.LimitReader`; `make` sized from input; multipart forms parsed with a large `ParseMultipartForm` memory limit; decompression without a total-size cap (gosec G110).
- **Unbounded fan-out and buffering** — a goroutine per item of an input-sized list without `errgroup.SetLimit` or a semaphore; unbounded channels emulated with growing slices; caches and maps keyed by input with no eviction; `sync.Pool` holding very large buffers.
- **Goroutine leaks** — goroutines blocked forever on a channel send or receive after the request returns (no `ctx.Done()` case); the `goroutineleak` profile (Go 1.27) and `goleak` in tests are the evidence.
- **Unbounded recursion** — recursive walkers over nested input overflow the goroutine stack, which is a fatal error, not a recoverable panic; require a depth cap.
- **Cancellation** — handlers that ignore `r.Context()` and keep working after the client disconnects; multi-step mutations without a transaction when a context deadline fires mid-way.

## 8. Supply-Chain Trust

```bash
rg -n 'GOFLAGS|GOPROXY|GOSUMDB|GONOSUMDB|GOPRIVATE|GONOPROXY|GOINSECURE|GOTOOLCHAIN|-mod=mod|go install .*@latest' -g '*.{yml,yaml,sh,mk,env}' -g 'Makefile' -g 'Dockerfile*'
rg -n '^\s*(replace|exclude|retract|toolchain|godebug|tool)\b|=>' go.mod go.work 2>/dev/null
rg -n --type go '//go:generate|#cgo '
go mod verify                                   # module cache matches go.sum (does not cover vendor/)
```

- **Checksum verification off** — `GOSUMDB=off`, `GONOSUMDB`/`GOPRIVATE`/`GONOPROXY` patterns wider than the organization's own module paths, `GOINSECURE`, or `GOFLAGS=-insecure` in CI or Dockerfiles; a missing or partial `go.sum`.
- **Writable builds** — `GOFLAGS=-mod=mod` in CI lets the build rewrite `go.mod` and resolve new versions; `go mod tidy` without `-diff` as a CI step that does not fail on change.
- **`replace` directives** — a `replace` to a fork, an unpinned path, or a local directory changes what ships; in a published library it is ignored by consumers, so tests prove nothing about what they get. Each one needs a reason and an issue.
- **Typosquatting and lookalike paths** — module paths are repository URLs: a lookalike owner (`github.com/boltdb-go/bolt` for `github.com/boltdb/bolt`), a fork with no history, or a path suggested from memory and never checked on pkg.go.dev. The module proxy caches a version for good, so a malicious version stays fetchable after the repository is cleaned or deleted.
- **Pseudo-versions and moved tags** — dependencies at pseudo-versions of untagged commits; a tag moved after publication is caught by the checksum database, so a `go.sum` mismatch on a public module is an incident, not a nuisance.
- **Build-time code** — no module code runs on `go get` or `go build`, except cgo: C sources and `#cgo` flags (checked against `CGO_*_ALLOW` allowlists; widened allowlists in the environment are a finding). `//go:generate` commands, `go tool` dependencies, and `go run <module>@<version>` in scripts run third-party code with CI credentials; `go install ...@latest` in CI or a Dockerfile is unpinned.
- **Toolchain** — `GOTOOLCHAIN` set to accept downloads from a non-default proxy; a CI `setup-go` version or `golang:` image tag that floats (`1.x`, `latest`) or is pinned below a supported release; base images not pinned by digest.
- **Vendoring** — a `vendor/` tree that does not match `go mod vendor` (check in a scratch clone); `vendor/modules.txt` entries without `## explicit` for direct requirements.
- **Provenance** — the project's own release binaries signed or attested (cosign, GitHub artifact attestations, SLSA provenance) and built reproducibly (`-trimpath`, pinned toolchain); `go version -m` on the artifact matches the tagged `go.mod`.

## 9. Network and Service Hardening

- **SSRF** — `http.Get`, a `Client.Do`, `net.Dial`, or a gRPC dial with a URL, host, or port from input; webhooks, URL previews, image fetchers, `httputil.ReverseProxy` targets chosen from the request. Require the dial-time address check from [security.md](security.md) (a `net.Dialer.ControlContext` that rejects loopback, private, link-local, and unspecified addresses after DNS), no proxy on that transport, a scheme allowlist, and `CheckRedirect` capped. A hostname check before the request is bypassed by DNS rebinding and redirects.
- **Reverse proxies** — `ReverseProxy` with the deprecated `Director` keeps client-supplied `X-Forwarded-For` (IP spoofing into rate limits and audit logs); require `Rewrite`. Client IP read from `X-Forwarded-For` or `X-Real-IP` without a trusted-proxy list.
- **Limits** — `ReadHeaderTimeout`, `ReadTimeout`, `WriteTimeout`, `IdleTimeout`, `MaxHeaderBytes`, body caps, `MaxHeaderValueCount` (Go 1.27); gRPC `MaxRecvMsgSize` and keepalive enforcement; rate limiting on login and expensive routes.
- **CORS and CSRF** — `rs/cors` or a hand-written middleware echoing any `Origin` with `Access-Control-Allow-Credentials: true`; `AllowOriginFunc` that returns `true` for everything. Cookie-authenticated mutations need `SameSite` plus a CSRF token or an origin check (`http.CrossOriginProtection`, Go 1.25+, or `gorilla/csrf`).
- **XSS** — §4 template items; `w.Write` of HTML assembled with `fmt.Sprintf`; JSON responses without `Content-Type: application/json` (content sniffing); `href`/`src` bound to user URLs without a scheme allowlist (`html/template` replaces `javascript:` URLs only in attributes it recognizes as URLs).
- **Headers** — no `Content-Security-Policy`, HSTS, or `X-Content-Type-Options: nosniff` on HTML responses.
- **Open redirects** — `http.Redirect(w, r, r.URL.Query().Get("next"), ...)` without a host check.
- **Insecure defaults** — `net/http/pprof` and `expvar` on the public mux (gosec G108); listening on `0.0.0.0` for an admin port; gRPC reflection and `grpc.WithInsecure`/`insecure.NewCredentials()` toward production; `gin.SetMode(gin.DebugMode)` or verbose error pages in production.

## 10. Filesystem and Archives

- **Containment** — file access under a directory derived from input goes through `os.Root` (`os.OpenRoot`, `os.OpenInRoot`, `Root.FS()`), Go 1.24+; below that, `filepath.IsLocal` before `filepath.Join` and no symlink following. `os.Root` documents a race for `Chmod`, `Chown`, and `Chtimes` on Unix.
- **TOCTOU** — `os.Stat` or `os.Lstat` followed by `os.Open` or `os.Remove`; open first and inspect the open file, `os.O_EXCL|os.O_CREATE` for exclusive creation.
- **Temporary files** — `os.CreateTemp` and `os.MkdirTemp`, or `t.TempDir()` in tests; never a fixed or predictable name under `os.TempDir()` (gosec G303).
- **Permission modes** — `os.WriteFile`/`OpenFile` with `0o644` or wider for secrets, `0o777` directories, `os.Chmod` broadening modes (gosec G301, G302, G306).
- **Archive extraction** — `archive/zip` and `archive/tar` member names joined with the destination without a containment check (zip-slip, gosec G305); symlink and hard-link entries (`tar.TypeSymlink`, `tar.TypeLink`) followed out of the destination; extraction through an `os.Root` solves both.
- **Decompression bombs** — `gzip.NewReader`, `zlib`, `flate`, `zstd`, zip members, and `image.Decode` read with `io.Copy`/`io.ReadAll` and no `io.LimitReader` total cap or entry-count cap (gosec G110); check `image.DecodeConfig` dimensions first.
- **Uploads** — client filenames and `Content-Type` trusted as given (`http.DetectContentType` sniffs only); uploads stored under a directory served by `http.FileServer`.

## 11. Verification Gates

- The [lint baseline](init.md#lint-baseline) is a required CI job with `gosec`, `forcetypeassert`, `errcheck` (`check-blank`), `noctx`, `bodyclose`, and `nolintlint` enabled, and `depguard`/`forbidigo` entries for the APIs the project forbids (`math/rand` for secrets, `encoding/gob` on network input, `text/template` in web packages).
- `go vet` and `go test -race` run in CI on every package, the request path included.
- Native fuzz targets (`func FuzzX(f *testing.F)`, run with `go test -fuzz`) for every parser of untrusted input on the §0 map, with their corpus in `testdata/fuzz/`; round-trip tests for encoders and decoders.
- `govulncheck` in CI on the source (with the release tags) and on the release binary, failing on a called vulnerability; `go mod tidy -diff` and `go mod verify` as required steps; the toolchain pinned to a supported patch release.
- Secret scanning (gitleaks) on push; CI actions pinned by commit SHA.
- A `depguard` rule (with the risk issue in `desc`) that fails the build when a classical-only signature or token library enters a new package, and a check that no `tls.Config` sets `CurvePreferences` without the hybrid group.

## Triage Mapping

- Critical: a called vulnerability of Critical severity on the request path; a secret in source, in an embedded file, or in `-ldflags`; command execution, SQL, or template parsing built from input; `encoding/gob` from an untrusted peer; checksum verification disabled for public modules.
- High: XSS through `text/template` or a `template.HTML` conversion, path traversal, SSRF without a dial-time check, JWT parsing without an algorithm check, tokens from `math/rand`, `InsecureSkipVerify` toward a production endpoint, `unsafe` or cgo reachable with input-derived lengths, a data race on shared request-path state, a release toolchain that is out of support, TLS or key establishment built without post-quantum support.
- Medium: missing server or client timeouts, unbounded reads and decompression, panics reachable from input in goroutines without recovery, goroutine leaks per request, imported-but-not-called advisories in runtime modules, classical-only signatures and tokens.

**False positives**: `math/rand/v2` for jitter, sampling, and load balancing; `md5`/`sha1` for cache keys, ETags, and non-security checksums; `exec.Command` with constant arguments in build tools; `unsafe` inside a well-known dependency's audited internals (report the module, not each line); `InsecureSkipVerify` in `_test.go` against `httptest` servers; type assertions in tests (the baseline exempts them); `//go:embed` of public assets; `0.0.0.0` binds inside a container image; `regexp` patterns from input (RE2 cannot backtrack — only length caps matter).

**Handoff scanner line**: `` `govulncheck`: <N called / N imported / N required> | `osv-scanner`: <N> | `gosec`: <N> | race tests: <yes / no> | release toolchain: <go1.X.Y> ``. References cite `GO-YYYY-NNNN` with its CVE and `GHSA-xxxx-xxxx-xxxx` aliases.
