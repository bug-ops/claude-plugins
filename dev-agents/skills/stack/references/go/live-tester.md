# Go — Live Tester Rules

Live testing runs the built binary, the way users get it. The race detector takes part in one place only: a second, `-race` build of the same binary for the session's concurrent flows.

## Off-Limits Files

Read-only for the whole session: `*.go`, `go.mod`, `go.sum`, `go.work`, `go.work.sum`, `vendor/`, `testdata/`, generator inputs (`*.proto`, `buf*.yaml`, `sqlc.yaml`, OpenAPI specs that `oapi-codegen` reads) and their generated output, `.golangci.yml`, `.goreleaser.yaml`, `.ko.yaml`, `Dockerfile`, the task runner (`Makefile`, `justfile`, `Taskfile.yml`, `magefile.go`), database migrations, CI workflows. Never run a command that writes them: `go get`, `go mod tidy`, `go mod vendor`, `go work sync`, `go generate`, `go fix` without `-diff`, `golangci-lint fmt`, `GOFLAGS=-mod=mod`.

## Project Discovery

1. `go.mod` and `go.work` — the module path, the `go` and `toolchain` directives (the toolchain to test with), workspace members.
2. Entry points — `go list -f '{{if eq .Name "main"}}{{.ImportPath}}{{end}}' ./...` lists every `main` package (`cmd/<name>/` by convention, sometimes the module root); the rest are libraries, driven through a binary or a scratch consumer.
3. Framework from imports and `go.mod` — `net/http` with `http.ServeMux`, chi, echo, gin, or fiber servers; gRPC (`google.golang.org/grpc`, `connectrpc.com/connect`); cobra, urfave/cli, kong, or `flag` CLIs; queue consumers; Bubble Tea TUIs — decides the run commands and what to probe. Build tags (`//go:build`) and `-tags` in the task runner switch features on.
4. Env and test configs: `.env`, `.env.example`, `.local/config/`, the config struct and its env prefix or flag set, `docker-compose*.yml` for backing services, `testdata/` fixtures.
5. Runtime: the toolchain from `go.mod` (`go version` must agree, or `GOTOOLCHAIN` switches it), the shipped `GOOS`/`GOARCH` and `CGO_ENABLED` setting (`.goreleaser.yaml`, `Dockerfile`), and the debug endpoints the server exposes (`net/http/pprof`, `expvar`, a metrics port).

## Running the Project

Test the binary users get: built with the flags the release uses, never `go run`, which rebuilds each time, stamps no version, and hides start-up cost. Build output goes to `.local/testing/bin/` under the main repository root.

```bash
go build -trimpath -o .local/testing/bin/<name> ./cmd/<name>          # the release flags from .goreleaser.yaml or the Makefile, plus their -ldflags and -tags
go build -race -o .local/testing/bin/<name>-race ./cmd/<name>         # the race build for concurrent flows
go build -cover -o .local/testing/bin/<name>-cover ./cmd/<name>       # coverage of a live session
go version -m .local/testing/bin/<name>                               # toolchain, module versions, and build settings baked in
.local/testing/bin/<name> --help
```

- **Race build**: run the server or the concurrent CLI flows against the `-race` binary with `GORACE="log_path=.local/testing/debug/race halt_on_error=1"`; every report is a finding, even when the output looked right. It is several times slower and uses more memory — never use it for timing or resource numbers.
- **Session coverage**: run the `-cover` binary with `GOCOVERDIR=.local/testing/cover/<session>` (the directory must exist), then `go tool covdata percent -i=.local/testing/cover/<session>`; `go tool covdata textfmt -i=<dir> -o .local/testing/cover/<session>.out` feeds `go tool cover -html`. The packages with low live coverage are where the next session goes.
- **Libraries**: write a scratch consumer module under `.local/testing/consumer/` (`go mod init example.com/consumer`, `go mod edit -replace <module>=<repo path>`, `go mod tidy` inside that directory only) that calls the public API, and `go vet` it. For a published version, `go get <module>@vX.Y.Z` there instead of the `replace`: it catches a missing `/vN`, a `replace` the module relied on, and generated files that were never committed.
- **Servers**: start in the background on a test port, capture stdout and stderr to `.local/testing/debug/`, exercise with `curl` (`-sS -o /dev/null -w '%{http_code} %{time_total}\n'` for status and latency) or a script, then stop the process with `SIGTERM` and check it shuts down cleanly within its timeout. Probe the health endpoints and every route the mux registers (`rg -n 'HandleFunc|Handle\(|\.(GET|POST|PUT|PATCH|DELETE)\(' --type go`).
- **gRPC**: with server reflection, `grpcurl -plaintext localhost:<port> list` and `describe` show every service; call with `grpcurl -plaintext -d '{"id":"x"}' localhost:<port> <pkg>.<Service>/<Method>`. Without reflection, pass the protos: `grpcurl -import-path <dir> -proto <file>.proto ...`. `grpc.health.v1.Health/Check` when the server registers health. Use grpcurl only when it is installed; otherwise write a small Go client in the scratch consumer.
- **CLIs**: each subcommand's `--help`, invalid flags and arguments, piped input and output (`| head -1` must not print a broken-pipe error), `NO_COLOR`, and the exit codes. Cobra apps: `<name> completion bash` must produce a script.
- **Containers**: when the project ships an image, run it too — distroless and `scratch` images miss CA certificates, time-zone data, and a writable home directory, which only fail there.

## UI Flows (Playwright)

Only when the server renders a web UI (`html/template`, an `embed.FS` with a built frontend, htmx). Prefer the project's own Playwright setup; for exploratory flows install Playwright into `.local/testing/ui/` (`npm init -y && npm install -D playwright && npx playwright install chromium`) and write a helper script there:

```js
// .local/testing/ui/flow.mjs
import { chromium } from "playwright";

const problems = [];
const browser = await chromium.launch();
const page = await browser.newPage();
page.on("console", (msg) => ["error", "warning"].includes(msg.type()) && problems.push(msg.text()));
page.on("pageerror", (err) => problems.push(`pageerror: ${err.message}`));
page.on("requestfailed", (req) => problems.push(`requestfailed: ${req.url()}`));
page.on("response", (res) => res.status() >= 500 && problems.push(`${res.status()} ${res.url()}`));

await page.goto("http://localhost:8080/");
await page.getByRole("button", { name: "Sign in" }).click();
await page.screenshot({ path: "../debug/sign-in.png", fullPage: true });
await browser.close();
console.log(problems.join("\n"));
```

Check every flow at a desktop and a mobile viewport, with in-app navigation and a hard reload of the same URL. Use test accounts from the project's seed or fixture files only.

## Debug Output

```bash
GOTRACEBACK=all .local/testing/bin/<name> <args> 2>.local/testing/debug/session.log   # every goroutine's stack on a panic
GODEBUG=gctrace=1 .local/testing/bin/<name> <args>                                     # one line per GC: heap sizes and pause times
GODEBUG=http2debug=1 .local/testing/bin/<name> <args>                                  # net/http HTTP/2 logging (2 adds frames)
kill -QUIT <pid>                                                                       # dump every goroutine's stack and exit: where a hung process stands
```

Log-level switches (an `slog` level flag or env var, `-v` flags, zap or zerolog config) are project-specific — read the logger setup in `main` before guessing.

## Crash and Warning Signatures

Grep logs, stderr, and browser console output for:

- `panic:` followed by `goroutine N [running]:` — an unrecovered panic ends the process with exit code 2; a panic shown to a CLI user instead of a message is at least P1
- `panic: runtime error: invalid memory address or nil pointer dereference` with `[signal SIGSEGV: segmentation violation ...]`, `index out of range`, `slice bounds out of range`, `assignment to entry in nil map`, `interface conversion:` (an unchecked type assertion), `send on closed channel`, `close of closed channel`
- `fatal error:` — not recoverable: `concurrent map writes`, `concurrent map read and map write`, `all goroutines are asleep - deadlock!`, `runtime: out of memory`, `stack overflow` (with `goroutine stack exceeds`), `sync: unlock of unlocked mutex`
- `WARNING: DATA RACE` from the race build (exit code 66 by default); `sync: negative WaitGroup counter`
- Servers: `http: panic serving <addr>:` — `net/http` recovered a handler panic and kept running, so the process survives but the request failed (P1 all the same); a panic in a goroutine a handler started is not recovered and kills the server; 500 responses; a stack trace or internal error text in a response body; `http: superfluous response.WriteHeader call`
- `bind: address already in use`, `connection refused`, `connection reset by peer`, `i/o timeout`, `context deadline exceeded` and `context canceled` where no caller gave up, `too many open files` (a descriptor leak, often an unclosed response body), `broken pipe` from a CLI piped into `head`
- TLS and certificates in containers: `x509: certificate signed by unknown authority`, `unknown time zone`
- A server that stops answering while its process stays alive — suspect a deadlock, a blocked channel, or an exhausted pool; `kill -QUIT` or the goroutine profile shows where every goroutine waits
- CLIs: exit code 0 on failure, a non-zero exit with no message, output on the wrong stream, `os.Exit` skipping deferred cleanup (temp files left behind)

## Resource Usage

Peak memory and wall time: `/usr/bin/time -l <cmd>` (macOS) or `/usr/bin/time -v <cmd>` (Linux), on the plain build. Long sessions: sample RSS (`ps -o rss= -p <pid>`) and, when the server exposes `net/http/pprof`, the goroutine count (`curl -s 'http://localhost:<debug-port>/debug/pprof/goroutine?debug=1' | head -1` prints `goroutine profile: total N`) under a constant workload — steady growth of either is a leak finding. `go tool pprof -top http://localhost:<debug-port>/debug/pprof/heap` names the allocation sites; the `goroutineleak` profile (Go 1.27+) names leaked goroutines directly when the server exposes it. `expvar` (`/debug/vars`) carries `memstats` without pprof. Never expose a debug endpoint the project does not already expose.

## Cross-Interface Pairs

- CLI vs HTTP API vs gRPC vs the Go API (the scratch consumer) over the same core
- Plain build vs race build: a flow that passes only without `-race` has a data race
- Release flags vs a plain `go build` (`-trimpath`, `-ldflags -X` version, tags): the version output and embedded paths differ
- `CGO_ENABLED=0` vs `=1` when the project ships both (DNS resolution, `os/user`, SQLite drivers)
- The container image vs the local binary (CA certificates, time-zone data, file permissions, a non-root user)
- HTTP/1.1 vs HTTP/2 against the same server (`curl --http1.1`, `--http2`, `--http2-prior-knowledge` for h2c)
- The lowest vs the newest toolchain of the CI matrix (`GOTOOLCHAIN=go1.X.Y go build ...`) when behaviour depends on `GODEBUG` defaults
- Linux vs macOS vs Windows when the project claims them (path separators, signals, file locking)

## Dependency Moves (Unchanged HEAD)

`git log --since=<last-session-date> --oneline -- go.mod go.sum` (each module's) lists dependency moves; `git diff <old>..HEAD -- go.mod` shows the requirement changes. Record `go version -m .local/testing/bin/<name>` in the session journal and diff it with the previous session's: it also catches a toolchain change from the `toolchain` directive or `GOTOOLCHAIN`.

## Benchmarks

Detect: `func Benchmark` in `_test.go` files (`rg -l '^func Benchmark' --type go`), or a benchmark target in the task runner.

```bash
go test -run '^$' -bench . -benchmem -count 10 ./... > .local/testing/bench/ci-NNN.txt
benchstat .local/testing/bench/ci-PREV.txt .local/testing/bench/ci-NNN.txt
```

`benchstat` comes from the module's `tool` directive (`go tool benchstat`) or `go run golang.org/x/perf/cmd/benchstat@<version>`. It marks noise with `~`; only changes it reports as significant count toward the regression threshold. `-count` of at least 6 gives it enough samples; run on an idle machine and compare runs from the same machine only.

## Environment Hygiene

Stale state gives false results: remove `.local/testing/bin/`, `.local/testing/cover/`, the scratch consumer's `go.sum`, and leftover `*.test` binaries before a comprehensive session; `go clean -testcache` when cached test results would hide a re-run. Builds use the module cache read-only (`-mod=readonly` is the default); never `go clean -modcache`, never edit the module cache, and never let a command resolve dependencies anew in the project module. Stop every process the session started.
