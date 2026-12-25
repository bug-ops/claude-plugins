# Go — Researcher Rules

The toolchain is a dependency too: standard-library advisories are fixed by a Go patch release, and the Go version the release build uses is part of every monitoring pass.

## Off-Limits Files

Never edit `go.mod`, `go.sum`, `go.work`, `go.work.sum`, `vendor/`, `.golangci.*`, `tools/go.mod` or other tool modules, source files, Dockerfiles, or CI workflows — not even to bump a dependency or the toolchain version. Never run commands that rewrite them (`go get`, `go mod tidy` without `-diff`, `go mod vendor`, `go work sync`, `go fix` without `-diff`); run those in a scratch clone when an experiment needs them.

## Dependency Monitoring Commands

Read-only by default (`-mod=readonly`); in a workspace without a committed `go.work`, run them in each module directory:

```bash
go list -m -u all                                   # every module with a newer version; retracted ones marked (`-json` adds `Deprecated`)
go list -m -u -f '{{if and .Update (not .Indirect)}}{{.Path}} {{.Version}} -> {{.Update.Version}}{{end}}' all   # direct only
go list -m -u -json all | jq -c 'select(.Retracted or .Deprecated) | {Path, Version, Retracted, Deprecated}'
go list -m -versions -retracted <module>            # every published version, retracted ones included
govulncheck ./...                                   # reachable advisories from vuln.go.dev, stdlib included
govulncheck -show verbose ./...                     # also the imported-but-not-called and required-only ones
osv-scanner scan source -r .                        # OSV / GHSA cross-check of every go.mod in the repo
go mod why -m <module>                              # shortest import path that needs a module
go mod graph | grep ' <module>@'                    # which modules require it, at which versions
go version -m <binary>                              # toolchain and module versions of a shipped binary
curl -s https://proxy.golang.org/<module>/@latest | jq '{Version, Time}'
curl -s https://proxy.golang.org/<module>/@v/list | sort -V | tail -5          # tagged versions (unsorted, no pseudo-versions)
curl -s https://proxy.golang.org/<module>/@v/<version>.info                    # publication time of one version
curl -s https://proxy.golang.org/<module>/@v/<version>.mod                     # its go directive and requirements
curl -s "https://api.deps.dev/v3/systems/go/packages/$(jq -rn --arg m '<module>' '$m|@uri')" \
  | jq '[.versions[] | {v: .versionKey.version, publishedAt, isDeprecated}] | .[-5:]'
curl -s https://vuln.go.dev/ID/GO-YYYY-NNNN.json | jq '{id, aliases, summary, affected: [.affected[] | {module: .package.name, ranges}]}'
```

Module paths with uppercase letters are escaped in proxy URLs (`!` plus the lowercase letter: `github.com/!burnt!sushi/toml`). The `.mod` file of a candidate version shows whether it raises the `go` directive before anyone runs `go get`.

Post-quantum readiness: the commands in [toolchain.md](toolchain.md#post-quantum-cryptography) show the toolchain baked into the binary, the `tls.Config` and `GODEBUG` settings, and the classical-only modules in the graph.

Pins made for an old advisory or a broken release (`exclude`, a `replace` to an older version or a fork, a `toolchain` line held back) are findings once the upstream fix is released — the pin can go.

## Sources

| Need | Source |
|------|--------|
| Versions, publication times, `go.mod` of a version | proxy.golang.org (`/<module>/@v/list`, `/@latest`, `/@v/<version>.info`, `.mod`), `go list -m -versions` |
| Package docs, license, importers, retracted and deprecated marks | pkg.go.dev (the "Imported by" count, the "Versions" tab, the license detected for the module) |
| Adoption | no download counts exist for Go modules: importers on pkg.go.dev, dependents on deps.dev, GitHub "Used by" |
| Advisories | Go vulnerability database (vuln.go.dev, pkg.go.dev/vuln, `GO-YYYY-NNNN` ids with CVE and GHSA aliases), GitHub Advisory Database (Go ecosystem), OSV, NVD |
| Supply-chain signals | deps.dev, OpenSSF Scorecard, Socket, the module's release signing and attestations |
| Toolchain releases and fixes | Go release history (go.dev/doc/devel/release), release notes of each major release, the golang-announce list (pre-announcements of security releases), the Go security policy |
| Language and library evolution | golang/go issues and proposals (`proposal:` titles, proposal review minutes), the Go blog, `go fix` modernizer and gopls release notes |
| Tooling evolution | release notes of golangci-lint, gopls, govulncheck (`golang.org/x/vuln`), staticcheck |
| Post-quantum support of the toolchain or a module | `crypto/tls`, `crypto/mlkem`, `crypto/mldsa`, `crypto/hpke` docs and the Go release notes, `golang.org/x/crypto` commit log (`ssh` key exchanges), the module's changelog and upstream tracking issue |

## Environment Survey

- **Declared in**: the `go` and `toolchain` directives of every `go.mod` and `go.work`, `go-version` or `go-version-file` in CI, `golang:*` images, `run.go` in `.golangci.*`, `GOTOOLCHAIN` in scripts, the toolchain recorded in the shipped binary (`go version -m <binary>`).
- **Sources**: `https://go.dev/dl/?mode=json` (the supported releases and their newest patch), go.dev/doc/devel/release, the release notes, and the API list of a release (below).
- **Support windows**: the two newest majors, one release every February and August. A major reaches end of life on the day the second one after it ships.
- **Floor policy**: the release build uses the newest patch of a supported major, whatever the floor says. A library keeps the `go` directive at the older supported major or lower, because it forces every consumer's toolchain up; an application can move to the newest one.
- **What a raise unlocks**: [Language Features by Version](toolchain.md#language-features-by-version), modules replaced by the standard library (the reverse list below), changed `GODEBUG` defaults (they follow the `go` directive: read them in the release notes as a behavior change), and the rewrites of `go fix`, which are gated by the directive (below).
- **Tooling**: golangci-lint, gopls, govulncheck, staticcheck, code generators, and everything under the `tool` directive or in `tools/go.mod`.

```bash
rg -n '^(go|toolchain) ' -g 'go.mod' -g 'go.work'
curl -s 'https://go.dev/dl/?mode=json' | jq -r '.[].version'
curl -s https://raw.githubusercontent.com/golang/go/release-branch.go1.NN/api/go1.NN.txt          # every API added in one release
# in a scratch clone: what the raise lets go fix modernize, and the trial run; GOTOOLCHAIN downloads into the module cache only
go mod edit -go=1.NN && GOTOOLCHAIN=go1.NN.P go fix -diff ./...
GOTOOLCHAIN=go1.NN.P go test ./...
```

## Package Health Signals

- Last tagged release and commit activity, maintainer count (bus factor), issue and PR response time; an archived repository
- A `// Deprecated:` comment on the `module` line of the latest `go.mod` (the `Deprecated` field of `go list -m -u -json`, and pkg.go.dev), usually naming the successor
- Retracted versions (`retract` in `go.mod`) — the reason comment says whether it was a security or correctness defect
- Consumed only at a pseudo-version (`v0.0.0-<timestamp>-<commit>`): no tagged releases, or the project depends on an untagged commit
- `+incompatible` versions: a v2+ tag without a `/vN` module path — the module predates modules or never migrated, and its major versions are not isolated
- Major version migration: a newer `/vN` path exists while the project stays on an older major that no longer gets fixes
- The `go` directive of the latest version vs the project's floor — a higher one raises the project's `go` directive on upgrade
- Transitive requirement count (`go mod graph`), cgo use (needs a C toolchain, breaks `CGO_ENABLED=0` and cross-compilation), and `unsafe` use
- Importers on pkg.go.dev and dependents on deps.dev as adoption signals, never as the only one
- Signed or attested releases and an OpenSSF Scorecard result

## Update Priority Triggers

| Trigger | Priority |
|---------|----------|
| Called (symbol-level) vulnerability in a runtime module or the standard library of the release toolchain | Immediate (P0/P1) |
| Malicious-module report, lookalike path, or compromised-maintainer report for any required module | Immediate (P0) |
| Release toolchain out of support (below the two newest majors) | Next PR (P1) |
| Release binary built with Go below 1.24, a `CurvePreferences`/`MaxVersion` setting or `tlsmlkem=0` that drops `X25519MLKEM768`, or a `golang.org/x/crypto` version whose `ssh` lacks `mlkem768x25519-sha256` | `pqc` issue (P1) |
| Token, signature, or certificate module with classical algorithms only (`golang-jwt/jwt`, `go-jose` used with asymmetric algorithms), or pre-standard Kyber/Dilithium code | `pqc` issue (P2) |
| Imported-but-not-called or required-only advisory in a runtime module | Next PR (P2) |
| Advisory only in a tool or test-only module | Next PR (P2) |
| Required version retracted; direct dependency deprecated or archived | Next PR or backlog (P2/P3), with the suggested successor |
| New major version (`/vN`) of a direct dependency; old major unmaintained | Backlog research issue (P3) |
| Direct dependency replaceable by the standard library at the project's `go` floor | Backlog (P3/P4) |

Version notes: modules follow semver, and the import compatibility rule means a breaking change requires a new major version path (`/v2`) — a breaking change inside one major is a defect to report upstream. `v0` versions promise nothing: any minor bump can break. Pseudo-versions name commits, not releases; compare their timestamps, not their numbers. `+incompatible` versions sit outside the rule. Minimal version selection picks the highest version any requirement names, so upgrading one module can raise others and the `go` directive: read the full `go.mod` diff of the scratch-clone upgrade before recommending it. Pre-releases are skipped unless requested. Compare required versions in `go.mod` (`go list -m all`), not what a developer has cached.

## Dependency Functionality Coverage — Go Examples

**New API sources**: the release notes; the "added in vX.Y.Z" marks on pkg.go.dev; the exported declarations of both versions from the module cache: `go mod download -json <module>@<version> | jq -r .Dir` for each, then `diff -r` of the package directories. `staticcheck` reports calls of deprecated symbols (SA1019).

- `net/http` (1.22+ method and wildcard patterns in `ServeMux`, `http.CrossOriginProtection` in 1.25) replacing a router or CSRF middleware the project uses only for basics
- `log/slog` handlers and `slog.NewMultiHandler` (1.26) replacing logging wrappers; `context` propagation through `slog.*Context`
- `database/sql` with `sqlc` or `pgx` features (batching, `CopyFrom`, typed scanning) the project reimplements
- `golang.org/x/sync/errgroup` (`SetLimit`) and `sync.WaitGroup.Go` (1.25) replacing hand-written worker pools
- `testing/synctest` (1.25), `T.Context`, `B.Loop`, `httptest.NewTestServer` (1.27) replacing sleeps, fake clocks, and custom harnesses
- The reverse: modules replaced by the standard library — `slices`, `maps`, `cmp` (`golang.org/x/exp`), `errors` with `%w` and `errors.AsType` (`github.com/pkg/errors`), `log/slog` (`golang.org/x/exp/slog`), `math/rand/v2`, `sync/atomic` typed values (`go.uber.org/atomic`), `crypto/sha3`, `crypto/hkdf`, `crypto/pbkdf2` (`golang.org/x/crypto` packages), `crypto/mlkem` (`filippo.io/mlkem768`, circl Kyber), the `uuid` package of 1.27 (`github.com/google/uuid`; compare the API first), the `tool` directive (a `tools.go` file with blank imports) — check against the `go` directive

## Go Research Topics

- Type-level techniques: generic methods (1.27), self-referential constraints (1.26), sealed interfaces with `gochecksumtype`, defined types for ids and units, iterators (`iter.Seq`), `encoding/json/v2` options
- Static analysis: golangci-lint v2 linters, gopls modernizers and `go fix`, NilAway, staticcheck, custom `go/analysis` passes for project-specific rules
- Toolchain and runtime: the Green Tea GC, container-aware `GOMAXPROCS`, PGO (`default.pgo`), the goroutine leak profile, the flight recorder, FIPS 140-3 mode (`GOFIPS140`)
- Security: govulncheck in CI and on binaries, `os.Root`, post-quantum TLS and ML-DSA certificates, reproducible builds and SLSA provenance
- Performance: allocation reduction, `sync.Pool`, escape analysis (`-gcflags=-m`), `B.Loop` benchmarks, PGO
- Ecosystem cleanup: dependencies replaceable by the standard library or `golang.org/x/...`

## Reference Projects

Same tech stack first: Go projects in the domain, found through pkg.go.dev search, GitHub topics, awesome-go, and the importers of the project's key modules on pkg.go.dev.

## Vulnerability Classes Common in Go

- Denial of service: missing server timeouts (Slowloris), unbounded `io.ReadAll` and decompression, panics in goroutines without recovery, goroutine leaks, input-sized allocations, in the standard library as much as in modules
- SSRF through `http.Client` calls to user-supplied URLs, followed redirects, and `httputil.ReverseProxy` targets
- Path traversal through `filepath.Join` with untrusted names, zip-slip in `archive/zip` and `archive/tar` extraction, symlinks followed by `os.DirFS` and `http.Dir`
- SQL injection through `fmt.Sprintf` into `database/sql` and ORM raw-query escape hatches
- Command and argument injection through `exec.Command("sh", "-c", ...)` and unguarded leading `-`
- XSS through `text/template` serving HTML and `template.HTML` conversions of input
- TLS misconfiguration: `InsecureSkipVerify`, `ssh.InsecureIgnoreHostKey`, custom verification callbacks
- Weak randomness from `math/rand` for tokens; timing leaks from `==` on secrets
- JWT algorithm confusion when the key function ignores `token.Method`
- Data races on shared state, which can corrupt memory
- Supply chain: lookalike module paths cached by the proxy, `replace` to forks, disabled checksum verification, unpinned `go install ...@latest` in CI
