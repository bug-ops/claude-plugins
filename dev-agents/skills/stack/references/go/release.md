# Go — Release Mechanics

Applied by the `release` skill to every Go module in scope. Commands from `toolchain.md` are referenced by name. Go has no version field in `go.mod`: **the git tag is the version**. A release prepares the changelog, the docs, and the checks; the tag the user pushes after the merge publishes it.

## Project Structure

```bash
# Every module in the repository (skips hidden directories, testdata, and vendor)
find . -name go.mod -not -path '*/.*' -not -path '*/testdata/*' -not -path '*/vendor/*' -exec dirname {} \;

# Workspace members, when go.work is committed
go work edit -json | jq -r '.Use[].DiskPath'
```

- **Single module**: `go.mod` at the root; one tag per release.
- **Several modules**: each directory with a `go.mod` is a module with its own versions and tags; `go.work` only joins them for development and is not a release unit. Modules released together still get one tag each.
- **Applications**: a module that is only built (`cmd/` binaries, no importers) is versioned by its tag too; its version reaches users through the binary ([Secondary Version Carriers](#secondary-version-carriers)).

## Release Tooling

Check before preparing anything — when a tool owns versions or changelogs, drive it instead:

| Marker | Tool | Version step |
|--------|------|--------------|
| `.goreleaser.yaml`, `.goreleaser.yml` | GoReleaser | Builds and publishes binaries, archives, and images from the tag in CI; it does not choose the version. `goreleaser check` validates the configuration |
| `release-please-config.json` with `"release-type": "go"`, `.release-please-manifest.json` | release-please | The bot's release PR carries the changelog and creates the tag on merge; do not tag by hand |
| `.releaserc*`, a `release` key in `package.json` | semantic-release | Versions and tags are computed in CI from commits; this skill only finalizes docs |
| `.changie.yaml`, a `.changes/` directory | changie | The changelog comes from fragments: `changie batch <version>` then `changie merge`; the version itself is the tag |

Without a pending fragment or releasable commit for a tool that needs one, stop and ask.

## Version Source of Truth

- **Tags**: `git tag --list 'v*' --sort=-v:refname | head -1` for a root module; `git tag --list '<dir>/v*' --sort=-v:refname | head -1` for a module in `<dir>`. The proxy's view: `go list -m -versions <module>`.
- **Tag form**: `vX.Y.Z` at the repository root. A module in a subdirectory is tagged `<dir>/vX.Y.Z`, where `<dir>` is its path from the repository root (`tools/lint/v1.4.0`). A major-version subdirectory (module `example.com/repo/v2` in `v2/`) is tagged without it: `v2.0.0`.
- **Major version in the module path**: from v2 on, the `module` line ends in `/vN` (`module example.com/repo/v2`); a `v2.0.0` tag on a module path without `/v2` is unusable (`+incompatible` at best). The version on the tag and the suffix on the path move together.

## Manifest Updates

1. **Minor and patch**: nothing in `go.mod` changes. Never add a version comment or file to stand in for the tag.
2. **New major version (v2+)**: `go mod edit -module <path>/vN`, then rewrite every import of the module's own packages to the `/vN` path (the compiler lists the ones you miss: `go build ./...`), and the import paths in docs and examples. This is the only Go release that edits the manifest.
3. **Modules that depend on each other in one repository**: a dependent's `require` names the sibling's released version (`go get <sibling>@vX.Y.Z` after the sibling's tag exists, then `go mod tidy`). A `replace` to a local path works only in the repository: consumers ignore it, so a released module that relies on one does not build for them. Release in dependency order — dependencies first, then the requirement bump in the dependent, then its tag.
4. **`go` directive and requirements**: change deliberately; raising the `go` directive or a requirement past what consumers have is breaking for a library ([toolchain.md](toolchain.md#project-facts)).

## Lockfile Refresh

Go has no lockfile to refresh: `go.sum` records checksums, not chosen versions, and the release changes neither. Run **Module hygiene** (`go mod tidy -diff`, `go mod verify`): it must be clean. A tidy change found here is a separate commit, not part of the release diff.

## Secondary Version Carriers

- **Linker-injected version**: `var version = "dev"` in `package main`, set with `-ldflags "-X main.version=X.Y.Z"` by GoReleaser or the build script; nothing to edit, but check the variable still exists and is a `string` `var` (`-X` cannot set a constant and silently does nothing for a missing name).
- **Build info**: `runtime/debug.ReadBuildInfo()` gives `Main.Version` — the module version for `go install <module>/cmd/<name>@vX.Y.Z`, and from Go 1.24 the tag (or a pseudo-version, `+dirty` with uncommitted changes) for `go build` in a checkout. Code that prints it needs no edit.
- **Constants in source**: `const Version = "X.Y.Z"`, a `version.go`, or a user-agent string — update them, or replace them with one of the two mechanisms above.
- **Elsewhere**: the API version passed to the HTTP or gRPC layer (OpenAPI `info.version`), `Dockerfile` labels, Helm `appVersion`, install snippets in docs (`go install <module>/cmd/<name>@vX.Y.Z`, `go get <module>@vX.Y.Z`), and the `/vN` import paths on a major release.
- Add `--include="*.go" --include="go.mod" --include="*.yaml"` to the documentation grep, excluding `vendor/` and `testdata/`.

## Pre-Release Gates

1. **Full check suite** from `toolchain.md`, for every module released, with the build tags and targets CI covers.
2. **Release build**: `goreleaser release --snapshot --clean` when GoReleaser is configured (builds every target into `dist/` without publishing; inspect the archive list), else `CGO_ENABLED=0 go build -trimpath ./...` per shipped `GOOS`/`GOARCH`. For binaries, `go version -m <binary>` shows the toolchain, the module versions, and the build settings that shipped.
3. **Package dry run**: there is no upload for a library — the proxy serves the tagged tree. Check what a consumer gets: `go.mod` has no `replace` the module relies on, the `module` path matches the major version, generated files the build needs are committed, and nothing secret is in the tree. A consumer module under `.local/` that requires the module through a local `replace` and builds its examples catches the rest.
4. **API compatibility**: **Public API breakage** — `gorelease -base=<previous version> -version=vX.Y.Z`, run in the module directory. `-base` is the bare version (`v1.4.0`), also for a module tagged `<dir>/v1.4.0`; `-base=none` for the first release of a new major version. It exits non-zero on an incompatible change for v1+ and suggests the lowest valid version when `-version` is omitted; the bump must agree with it. Without gorelease, `apidiff` per package against the previous tag.
5. **Version policy**: the `go` directive still matches the floor of the CI matrix; a raise is called out as breaking in the changelog.
6. **Retractions**: a previous version that must not be used gets a `retract` directive in `go.mod` (`retract v1.4.1 // corrupts the index on upgrade`, ranges as `retract [v1.4.0, v1.4.2]`) in this release — it takes effect only through a newer version that carries it.
7. **Version is free**: no tag exists (`git ls-remote --tags origin '<tag>'` prints nothing) and the proxy has never seen it (`go list -m <module>@vX.Y.Z` fails). A version the proxy or the checksum database has recorded can never be served with different content.

## Semver Notes

- Versions are `vX.Y.Z` with a `v`; pre-releases `vX.Y.Z-rc.1`; build metadata (`+meta`) is not accepted. `go get <module>@latest` skips pre-releases.
- `v0.Y.Z` promises no compatibility; projects bump the minor for breaking changes by convention. `v1` and up follow semver strictly, and a breaking change requires a new major version — a new module path (`/v2`).
- Breaking: removing or renaming an exported identifier or package; changing a function or method signature (adding a parameter, even a variadic one, breaks function values and interface satisfaction); adding a method to an exported interface without an unexported method (every outside implementation stops compiling); changing a field's or constant's type; making a comparable struct incomparable (adding a slice, map, or func field); moving a package under `internal/`; raising the `go` directive (by convention).
- Compatible: new exported identifiers and packages, new methods on concrete types, new fields in structs (consumers use keyed literals), new methods on a sealed interface (one with an unexported method).
- Behavioural changes gorelease cannot see — a changed default, a different error value returned, a new panic — are breaking too; name them in the changelog.
- Deprecate before removing: a `// Deprecated:` paragraph in a minor release, removal only in the next major.

## Tags, Proxy, and Publishing

- Root module: one tag `vX.Y.Z`. Nested modules: one tag per module, `<dir>/vX.Y.Z`. Several modules released together get one tag each, created on the same commit — follow the project's tag history first.
- The tag publishes a library: the module proxy fetches it on the first request. After the user pushes the tag, `GOPROXY=https://proxy.golang.org go list -m <module>@vX.Y.Z` makes the proxy fetch it, and pkg.go.dev indexes it shortly after (the "Request" button on `https://pkg.go.dev/<module>@vX.Y.Z` when it does not). That is the user's step; this skill never tags or pushes.
- Binaries and images are published by the release workflow on the tag (GoReleaser, ko; see `cicd.md`), never from this skill.
- Tags are immutable once the proxy or the checksum database has seen them: moving or re-pushing a tag gives every consumer a checksum mismatch (`SECURITY ERROR` from `go`). A bad release is fixed forward — a new patch version that `retract`s the bad one — never re-tagged or deleted.
- Private modules are fetched directly (`GOPRIVATE`), not through the proxy; the same immutability applies to every consumer that has cached them.
