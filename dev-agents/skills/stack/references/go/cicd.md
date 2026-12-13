# Go — CI/CD Rules

SHAs below were resolved on 2026-12-13. Re-resolve them for the version you add (see Action Pinning in the agent prompt); never copy them blindly. Tool versions passed to actions (`version:` of golangci-lint and GoReleaser) are pinned too, never `latest`: a new linter release reports new findings on unchanged code. Prefer the repo's task runner over raw tool calls — it is the full check suite from `toolchain.md`. `main` in the templates stands for the repository's default branch: substitute the real one (`git remote show origin`) in `branches:`, `refs/heads/`, and the like.

## Complete GitHub Actions Workflow

**.github/workflows/ci.yml:**

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

permissions:
  contents: read

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  check:
    name: Check
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version-file: go.mod
          cache-dependency-path: go.sum
      - run: go mod tidy -diff
      - run: go mod verify
      - run: go vet ./...
      - uses: golangci/golangci-lint-action@ba0d7d2ec06a0ea1cb5fa41b2e4a3ab91d21278a # v9.3.0
        with:
          version: v2.16.0

  test:
    name: Test (${{ matrix.os }}, Go ${{ matrix.go }})
    needs: [check]
    runs-on: ${{ matrix.os }}
    timeout-minutes: 20
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest, windows-latest]
        go: [floor, stable]
    env:
      GOTOOLCHAIN: local
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - id: floor
        shell: bash
        run: echo "version=$(grep -m1 -E '^go [0-9]' go.mod | cut -d' ' -f2)" >> "$GITHUB_OUTPUT"
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version: ${{ matrix.go == 'floor' && steps.floor.outputs.version || 'stable' }}
          cache-dependency-path: go.sum
      - run: go test -race -shuffle=on ./...

  coverage:
    name: Coverage
    needs: [check]
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version-file: go.mod
          cache-dependency-path: go.sum
      - run: go test -race -covermode=atomic -coverpkg=./... -coverprofile=coverage.out ./...
      - uses: codecov/codecov-action@303a32d7a59b442fa8d48b6a1cc6825c09c847a5 # v7.1.1
        with:
          token: ${{ secrets.CODECOV_TOKEN }}
          files: coverage.out

  build:
    name: Build (${{ matrix.goos }}/${{ matrix.goarch }})
    needs: [check]
    runs-on: ubuntu-latest
    timeout-minutes: 10
    strategy:
      fail-fast: false
      matrix:
        include:
          - { goos: linux, goarch: amd64 }
          - { goos: linux, goarch: arm64 }
          - { goos: darwin, goarch: arm64 }
          - { goos: windows, goarch: amd64 }
    env:
      CGO_ENABLED: "0"
      GOOS: ${{ matrix.goos }}
      GOARCH: ${{ matrix.goarch }}
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version-file: go.mod
          cache-dependency-path: go.sum
      - run: go vet ./...
      - run: go build -trimpath ./...

  security:
    name: Security
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: golang/govulncheck-action@032d45514ae346b1db93c04b0c90b841c370344f # v1.1.0
        with:
          go-version-file: go.mod
          repo-checkout: false
      - if: github.event_name == 'pull_request'
        uses: actions/dependency-review-action@bbc44d14a204704ccc493733616cd1e93a0321ec # v5.0.1
        with:
          fail-on-severity: high
```

- **Lint, vet, and module hygiene are required jobs**, never `continue-on-error` ([Lint Baseline](init.md#lint-baseline)). The `check` job shows the shape; replace its steps with the project's task-runner targets when they exist, and keep the tags, `GOFLAGS`, and `GOEXPERIMENT` values identical to the local full check suite.
- **Formatting**: with a `formatters` section in the configuration, `golangci-lint run` reports unformatted files as findings, so the lint step is also the format gate. Without one, add `test -z "$(gofmt -l .)"` as a step.
- `go mod tidy -diff` fails when `go.mod` or `go.sum` disagree with the imports; `go mod verify` fails when a module in the cache no longer matches `go.sum`. Fix by running `go mod tidy` locally and committing, never by dropping the step.
- **Go matrix**: the `go` directive (the floor) and `stable`. `GOTOOLCHAIN: local` keeps the floor job on the installed toolchain: without it a `toolchain` directive (or a dependency that requires a newer `go`) switches to another toolchain and the floor is never tested. A floor job that fails because a dependency requires a newer `go` is a real finding: raise the floor deliberately (breaking for a library, [toolchain.md](toolchain.md#project-facts)) or pin the dependency. Applications that deploy one toolchain test that one, from the `toolchain` directive (`go-version-file: go.mod` selects it when present).
- `-race` needs cgo and a C toolchain; the GitHub-hosted Linux, macOS, and Windows runners have one. On a runner without one, run the race job on Linux only rather than dropping `-race`.
- **Build matrix**: every `GOOS`/`GOARCH` and build tag the project ships or claims. `go vet` per target type-checks the files behind `//go:build` constraints that the host build skips. Projects that need cgo build natively per OS instead of cross-compiling.
- **Coverage**: `-coverpkg=./...` counts code exercised from other packages' tests; thresholds live in one place (`codecov.yml` or a script in the task runner) and are never lowered to pass.
- **Workspaces and nested modules**: run each job per module (`working-directory:` or `go -C <dir>`), with `GOWORK=off` when the repository does not commit `go.work`; a module that only builds inside the workspace is broken for its consumers. golangci-lint takes `working-directory:` in the action.

## Caching Strategies

### Module and build cache

`actions/setup-go` caches `GOMODCACHE` and `GOCACHE` by default (`cache: true`). Its key comes from `go.mod` unless `cache-dependency-path` names `go.sum` — set it, since `go.sum` changes with every dependency move. Workspaces and nested modules list every `go.sum` (`cache-dependency-path: "**/go.sum"`). Never cache `vendor/`; it is committed or absent.

### Lint cache

`golangci/golangci-lint-action` caches its own analysis results; do not add a second cache for it. Save caches only from `main` when PR churn evicts the useful entries (`actions/cache/restore` on PRs).

### Monorepos

- A matrix over module directories (`find . -name go.mod -not -path './.*' -exec dirname {} \;` in a setup job, or a fixed list).
- Changed modules only: a paths filter per module directory; shared root configuration (`.golangci.yml`, `go.work`) triggers every module.

## Security Scanning

- `govulncheck ./...` on every run and on a schedule (advisories appear without a commit). It reports only vulnerabilities the code reaches; `govulncheck -scan module` lists every affected module version, for triage. Run it per `GOOS`/build tag that ships when the code differs by platform (`-tags`, `GOOS=`).
- `golang/govulncheck-action` installs `govulncheck@latest` inside the action, so its version is not pinned. To pin it, run the tool from the module instead: a `tool` directive (`go tool govulncheck ./...`) or `go run golang.org/x/vuln/cmd/govulncheck@<version> ./...`.
- `govulncheck -mode=binary <binary>` scans a released binary; run it on the release artifacts before upload.
- `actions/dependency-review-action` blocks PRs that add vulnerable or disallowed-license dependencies.
- **Post-quantum gate**: build with a toolchain at or above the floor the post-quantum rules name, and fail on the settings that turn hybrid key exchange off ([toolchain.md](toolchain.md#post-quantum-cryptography)):

  ```yaml
  - name: Hybrid key exchange not disabled
    run: |
      if grep -rnE --include='go.mod' --include='*.go' 'tls(secp)?mlkem=0' .; then exit 1; fi
  ```

  Ban the classical-only modules the post-quantum section lists through a `depguard` rule with the reason and the replacement, so the lint job fails when one enters; an unavoidable one gets a risk issue, not an exception in the rule.
- Secret scanning (gitleaks) on push; `gosec` is part of the lint baseline.

## Dependabot / Renovate

**.github/dependabot.yml:**
```yaml
version: 2
updates:
  - package-ecosystem: gomod
    directory: "/"                  # one entry per module directory, or `directories:`
    schedule:
      interval: weekly
    groups:
      minor-patch:
        patterns: ["*"]
        update-types: [minor, patch]
  - package-ecosystem: github-actions
    directory: "/"
    schedule:
      interval: weekly
```

Dependabot does not move a dependency to a new major version (`/v2` is a new module path); that is a manual change. Renovate alternative (`renovate.json`): extend `config:recommended` and `helpers:pinGitHubActionDigests`, with `postUpdateOptions: ["gomodTidy"]`. Use one bot, not both.

## Minimum Version Check

The `floor` leg of the test matrix is the minimum version check. Libraries also check that the API they use exists at the floor: the `stdversion` vet check (`go vet ./...`, run by `go test` from Go 1.27) reports standard-library symbols newer than the `go` directive.

## Release Workflow

GoReleaser builds every target from one tag, writes checksums, and publishes the GitHub release; the attestation step signs SLSA build provenance for the checksummed files. Libraries have no build artifacts: the tag is the release ([release.md](release.md)).

```yaml
name: Release

on:
  push:
    tags: ['v*']

permissions:
  contents: read

jobs:
  release:
    runs-on: ubuntu-latest
    timeout-minutes: 30
    environment: release
    permissions:
      contents: write
      id-token: write
      attestations: write
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
      - uses: actions/setup-go@d8cbb8045d7f43706b9177cceb36c1f91a6644d5 # v7.1.0
        with:
          go-version-file: go.mod
          cache: false
      - uses: goreleaser/goreleaser-action@a4f02ab5355a589de60d917a659ce617ed19b3de # v7.3.0
        with:
          version: v2.20.6
          args: release --clean
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
      - uses: actions/attest-build-provenance@4d101475d8b20a2381f78447822ac1eab6504dd8 # v4.2.2
        with:
          subject-checksums: ./dist/checksums.txt
```

**.goreleaser.yaml:**
```yaml
version: 2

builds:
  - main: ./cmd/<name>
    env: [CGO_ENABLED=0]
    goos: [linux, darwin, windows]
    goarch: [amd64, arm64]
    flags: [-trimpath]
    ldflags: [-s -w -X main.version={{ .Version }}]
    mod_timestamp: "{{ .CommitTimestamp }}"

checksum:
  name_template: checksums.txt
```

- `fetch-depth: 0`: GoReleaser builds the changelog and the version from the tag history. `cache: false` on the release job: a cache restored from a PR run must not feed a release build.
- `goreleaser check` validates the configuration; `goreleaser release --snapshot --clean` builds everything locally without publishing — run both in CI on PRs that touch `.goreleaser.yaml`.
- **Reproducible builds**: the same toolchain (from `go.mod`), `-trimpath`, `CGO_ENABLED=0`, flags that do not embed the build time, and `mod_timestamp` give byte-identical binaries for a commit. Check it by building the same tag twice and comparing `sha256sum`; a difference points at an embedded timestamp, a cgo dependency, or a differing toolchain.
- Consumers verify provenance with `gh attestation verify <file> --repo <owner>/<repo>`.
- The `tags:` filter matches the project's tag form: `v*` for a root module; a nested module's tags carry its directory (`'<dir>/v*'`, [release.md](release.md)).

### Container images

- **ko** (no Dockerfile; builds with the Go toolchain onto a minimal static base image): `ko-build/setup-ko@61b4d1d396f5b2e7d6bb6fefdce3dc38d1a13445 # v0.10` with a pinned `version:`, then `ko build --platform=linux/amd64,linux/arm64 ./cmd/<name>` with `KO_DOCKER_REPO` set. The base image is set in `.ko.yaml` (`defaultBaseImage`), pinned by digest.
- **Docker multi-stage**: build in the `golang` image with `CGO_ENABLED=0 go build -trimpath -o /out/<name> ./cmd/<name>`, copy only the binary into `gcr.io/distroless/static:nonroot` or `scratch`, both pinned by digest. A `scratch` image has no CA certificates, `/etc/passwd`, or time-zone data: copy the certificates, run as a numeric non-root user, and embed `time/tzdata` when the code loads locations. Build and push with `docker/build-push-action` (with `provenance` and `sbom` set) and attest the pushed digest with `push-to-registry: true`.

## Configuration Matrix

The configurations that break independently in Go:

- **Toolchains**: the floor and the latest stable release; `GOTOOLCHAIN: local` so the matrix tests what it names.
- **Targets**: each shipped `GOOS`/`GOARCH`; `CGO_ENABLED=0` and `=1` when the project supports both (pure-Go fallbacks such as the `net` and `os/user` resolvers behave differently).
- **Build tags**: each tag the project defines (`integration`, `purego`, feature tags) builds and vets; a file behind a tag nothing builds rots unnoticed.
- **Modules**: each module of a workspace on its own (`GOWORK=off`), and the workspace as a whole.
- **GOEXPERIMENT and GODEBUG**: a project that documents an opt-out (`GOEXPERIMENT=nojsonv2`, a `godebug` line) tests both settings until the opt-out is removed.

## Common Issues & Solutions

**Slow builds:**
- Keep the default `setup-go` cache, keyed on `go.sum`
- Run lint, vet, tests, and builds as parallel jobs, not one serial job
- Split long test suites by package (`go list ./...` sharded across a matrix); `-race` costs several times the plain run, so keep a plain short-test job when PR feedback is slow — never drop `-race` from the required set
- Changed-module runs in monorepos

**Flaky tests:**
```yaml
- uses: nick-fields/retry@ad984534de44a9489a53aefd81eb77f87c70dc60 # v4.0.0
  with:
    max_attempts: 3
    timeout_minutes: 15
    command: go test -race -shuffle=on ./...
```

Retrying is a stopgap. `-shuffle=on` prints the seed; `go test -shuffle=<seed> -count=1 -run <Test> ./<pkg>` reproduces an order-dependent failure, and `-count=20` surfaces a timing one. Tests that sleep for time to pass belong in `testing/synctest` ([testing.md](testing.md)).

**Module drift:** `go mod tidy -diff` fails in CI but not locally — a different `go` version (tidy output differs by toolchain), a build-tagged or `GOOS`-specific file whose imports tidy keeps, or an uncommitted `go.sum`. Run tidy with the CI toolchain.

**Lint passes locally, fails in CI:** a different golangci-lint version (pin it once — a `.golangci-lint-version` file the action reads through `version-file:`, or a `tool` directive the local runs use — and keep the workflow's `version:` equal to it), a different `go` version, or a config the local run did not find (`golangci-lint config path`).
