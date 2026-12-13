# Go — Project Init Facts

Applied by the `init-project` skill after `scaffold.sh` runs. Use it to review what the script generated.

## What the Scaffold Detects

- **Marker**: `go.mod` or `go.work` at the root; otherwise a `go.mod` one level down (`backend/`, `server/`).
- **Units**: with a `go.work`, every directory its `use` directives list (block and single-line form); without one, the root module. Names come from the last element of each `module` path (a `/vN` major-version suffix is skipped), else the directory.
- **Lint configuration**: `.golangci.yml`, `.golangci.yaml`, `.golangci.toml`, or `.golangci.json` at the module or workspace root; a `formatters:` section switches the format step to `golangci-lint fmt`. A `tool` directive for `golangci-lint` makes the commands `go tool golangci-lint`.
- **Not detected**: modules in deeper directories without a `go.work`, `use` entries outside the repository, build tags and `GOOS`/`GOARCH` targets CI covers, code generation steps (`go generate`, `buf`, `sqlc`) the build needs first — fix them by hand.

## Verify Skill Review

- **Build and Vet**: `go build ./...` and `go vet ./...` per unit. Add the tags and targets CI builds (`-tags integration`, `GOOS=windows go build ./...`) and the `go generate ./...` step when generated files are not committed.
- **Lint**: `golangci-lint run` when a configuration exists; without one the scaffold writes `go vet` only and the missing baseline is the first gap ([Lint Baseline](#lint-baseline)). The step is part of the skill's "Before a commit" list, and Claude Code runs that skill before each commit, so the lint gate holds without an extra hook. Pin the golangci-lint version CI uses.
- **Format**: `golangci-lint fmt --diff` with a `formatters` section, else `test -z "$(gofmt -l .)"`.
- **Test**: `go test -race ./...`. Replace it with the task runner's target and add the flags CI uses (`-shuffle=on`, `-count=1`, tags, `-coverprofile`).
- **Run**: one `go run ./cmd/<name>` per `cmd/<name>/` directory with a `main` package; else `go run .` when the module root is a `main` package. Fix the list when:
  - the project is a server: build the binary the way production does (`go build -o .local/testing/bin/<name> ./cmd/<name>`), start it on a test port, and drive it with `curl` or the end-to-end suite;
  - the project is a library: verification goes through the test suite and examples, plus a consumer module that imports the published version ([live-tester.md](live-tester.md));
  - the entry point needs flags, env vars, or a backing service from `docker-compose`.
- **Env**: copy `.env.example` to `.env` with test values; never commit real secrets.

## Rule Templates

- `branching.md` pre-PR block: the task-runner targets that CI runs; fall back to the full check suite from `toolchain.md` (format check, vet, lint, tests with `-race`, `go mod tidy -diff`), with the tags and env vars of the CI workflow.
- `continuous-improvement.md` Test Configuration: `go build -o .local/testing/bin/<name> ./cmd/<name>` then the binary with its arguments; debug output via the project's log-level switch (an `slog` level flag or env var), `GOTRACEBACK=all` for crashes, and `GODEBUG=gctrace=1` for memory behaviour.
- Interfaces and critical paths usually map to `cmd/` binaries, HTTP and gRPC handlers, JSON and protobuf decoding at API boundaries, queue consumers, and database migrations (`goose`, `golang-migrate`, `atlas`).

## .gitignore

The scaffold adds `.local/` and `.claude/agent-memory-local/` only. Confirm the project also ignores built binaries (`/bin/`, `/dist/`, the `cmd` names at the root), coverage output (`*.out`, `coverage.*`), `*.test` binaries, and `.env` files other than `.env.example`. `go.mod` and `go.sum` are committed; `vendor/` only when the project vendors; `go.work` and `go.work.sum` as the repository decides ([toolchain.md](toolchain.md#project-facts)).

## Lint Baseline

The single lint baseline of the Go profile; `toolchain.md`, `architect.md`, `testing.md`, `arch-inspect.md`, and `security-audit.md` link here instead of restating it. `init-project` audits a project against it and reports gaps; it never edits manifests or lint configs. The scaffolded `verify` skill runs `golangci-lint run` as its Lint step, and Claude Code runs that skill before each commit (2.1.286+), so the baseline gates commits without an extra hook.

```yaml
# .golangci.yml — golangci-lint v2
version: "2"

linters:
  default: standard            # errcheck, govet, ineffassign, staticcheck, unused
  enable:
    - bodyclose
    - containedctx
    - contextcheck
    - depguard
    - errname
    - errorlint
    - exhaustive
    - forbidigo
    - forcetypeassert
    - gochecksumtype
    - gocritic
    - gosec
    - iface
    - modernize
    - musttag
    - nilerr
    - nilnil
    - noctx
    - nolintlint
    - recvcheck
    - revive
    - rowserrcheck
    - sqlclosecheck
    - unconvert
    - unparam
    - usestdlibvars
  settings:
    errcheck:
      check-blank: true
    govet:
      enable-all: true
      disable:
        - fieldalignment
    exhaustive:
      default-signifies-exhaustive: false
    gochecksumtype:
      default-signifies-exhaustive: false
    nolintlint:
      require-explanation: true
      require-specific: true
      allow-unused: false
    revive:
      rules:
        - name: exported
        - name: package-comments
        - name: unexported-return
        - name: context-as-argument
        - name: error-return
        - name: error-strings
    depguard:
      rules:
        main:
          deny:
            - pkg: io/ioutil
              desc: deprecated; use io and os
            - pkg: github.com/pkg/errors
              desc: use errors and fmt.Errorf with %w
            - pkg: math/rand$
              desc: use math/rand/v2, or crypto/rand for secrets
    forbidigo:
      analyze-types: true
      forbid:
        - pattern: ^(fmt\.Print.*|print|println)$
          msg: use the project's logger
  exclusions:
    generated: strict
    presets: []
    rules:
      - path: _test\.go
        linters: [forcetypeassert, gosec, noctx]

formatters:
  enable:
    - gofmt
    - goimports
  settings:
    gofmt:
      simplify: true
```

- **One configuration**: one `.golangci.yml` at the module or workspace root; `golangci-lint config verify` checks it against the schema of the installed version. A file without `version: "2"` is a v1 configuration that v2 refuses: migrate it with `golangci-lint migrate`.
- **Standard set plus closures**: `default: standard` keeps `errcheck`, `govet`, `ineffassign`, `staticcheck`, and `unused`. The additions close the type-system escape hatches — unchecked assertions (`forcetypeassert`), non-exhaustive switches over enums (`exhaustive`) and sealed interfaces (`gochecksumtype`), `nil, nil` returns and swallowed errors (`nilnil`, `nilerr`, `errorlint`), JSON tags missing on encoded structs (`musttag`) — and the resource and context leaks (`bodyclose`, `rowserrcheck`, `sqlclosecheck`, `noctx`, `contextcheck`, `containedctx`).
- **Suppressions**: `nolintlint` with `require-explanation`, `require-specific`, and `allow-unused: false` makes `//nolint:<linter> // <reason>` the only accepted form and reports stale ones ([toolchain.md](toolchain.md#type-safety-policy)).
- **`govet`**: `enable-all` turns on the analyzers that are off by default (`shadow`, `nilness`, `unusedwrite`, ...); `fieldalignment` stays off — struct layout is a performance decision ([performance.md](performance.md)), not a lint gate.
- **Exclusions**: `presets: []` keeps every finding the presets would hide; `generated: strict` skips only files with the standard `// Code generated ... DO NOT EDIT.` header. Tests relax `forcetypeassert`, `gosec`, and `noctx` only; no rule covers a source path.
- **API bans**: each `depguard` and `forbidigo` entry carries the reason and the replacement; add entries for the bug classes of the project.
- **Optional steps**: `wrapcheck` (every error from another package wrapped), `exhaustruct_v5` for configuration and option structs, `ireturn`, `varnamelen`, `paralleltest`; NilAway (`go.uber.org/nilaway`) as a separate CI job for nil-flow analysis across packages.
- **Floor**: golangci-lint reads the language version from the `go` directive; `run.go` stays unset so the floor decides.
- **Pinned tool**: CI pins the golangci-lint version (`golangci/golangci-lint-action` with `version: vX.Y.Z`, or a `tool` directive); a local run with another version can report other findings.
- **Tests**: `go test` runs with `-race`; a coverage threshold, when the project keeps one, is enforced in CI, never lowered to pass.
- **CI**: lint, vet, and `go mod tidy -diff` are required jobs of the workflow, never `continue-on-error` ([cicd.md](cicd.md)).

Audit every item against the project and list each gap as an unchecked item.
