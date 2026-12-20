# Lean — Release Mechanics

Applied by the `release` skill to every Lake package in scope. Commands from `toolchain.md` are referenced by name. A Lean package is consumed from its Git repository: **the git tag is the release**, `version` in the lakefile is metadata, and Reservoir indexes the tags it finds. A release prepares the version field, the changelog, the docs, and the checks; the tag the user pushes after the merge publishes it.

## Project Structure

```bash
# Every Lake package in the repository (skips hidden directories and dependency checkouts)
find . \( -name lakefile.toml -o -name lakefile.lean \) -not -path '*/.*' -not -path '*/.lake/*' -exec dirname {} \;

# The toolchain each one pins
find . -name lean-toolchain -not -path '*/.lake/*' -exec sh -c 'echo "$1: $(cat "$1")"' _ {} \;
```

- **Single package**: lakefile, `lean-toolchain`, and `lake-manifest.json` at the root; one tag per release.
- **Several packages in one repository**: each directory with a lakefile is a package; consumers reach one in a subdirectory through `[[require]]` with `git` and `subDir`, at the repository's tag. One tag covers every package on that commit, so they release together.
- **Formal package**: a `lean-verify` `formal/` package is not released on its own — it versions with the code it verifies, and its gate (`formal/scripts/check-gate.sh`) is a pre-release gate of that release.
- **Applications**: a package whose product is a `lean_exe` reaches users as a binary; its version reaches them through the binary ([Secondary Version Carriers](#secondary-version-carriers)).

## Release Tooling

Check before preparing anything — when a tool owns versions or tags, drive it instead:

| Marker | Tool | Version step |
|--------|------|--------------|
| A workflow using `leanprover-community/lean-release-tag` | lean-release-tag | Creates a `v4.N.M` tag (and, with `do-release: true`, a GitHub release) on the first commit that moves `lean-toolchain` to a new release. Toolchain tags come from this action on push; do not create them by hand |
| `release-please-config.json`, `.release-please-manifest.json` | release-please | The bot's release PR carries the changelog and creates the tag on merge; it needs a `generic` extra-file entry for the lakefile `version` |
| `.releaserc*` | semantic-release | Versions and tags are computed in CI from commits; this skill only finalizes docs |
| `releaseRepo`, `buildArchive`, or `preferReleaseBuild` in the lakefile | Lake cloud releases | A workflow builds on the tag and attaches the archive with `lake upload <tag>` ([cicd.md](cicd.md)); the release itself still starts from the tag |

Without a releasable change for a tool that needs one, stop and ask.

## Version Source of Truth

- **Two schemes, decide which one the project uses** from its tag history: `git tag --list 'v*' --sort=-v:refname | head`.
  - **Toolchain tags** (`v4.37.1`): the Mathlib-ecosystem convention — one tag per Lean release the package builds with, created by `lean-release-tag`. The package version is the toolchain it targets; the `version` field stays at its default or `0.1.0`.
  - **Package versions** (`v1.4.0`): semver tags for a package with its own API promise; `version` in the lakefile carries the same number without the `v`.
- **Reservoir's view**: `curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>/versions | jq -r '.data[] | "\(.tag) \(.version) \(.toolchain)"'` lists each indexed tag with the lakefile `version` and the toolchain at that tag.
- **`versionTags`**: Lake and Reservoir treat tags that start with `v` and a digit as versions. A project that has both schemes, or tags that are not releases (`v2-wip`), sets `versionTags` to a pattern (`versionTags = {startsWith = "release-"}` in TOML) so only release tags count.

## Manifest Updates

1. **`version`** (package-version scheme): set `version = "X.Y.Z"` in `lakefile.toml` (`version := v!"X.Y.Z"` in `lakefile.lean`); a pre-release is `X.Y.Z-rc.1`. Nothing else in the lakefile changes for a release.
2. **`lean-toolchain`**: never moved by a release. A toolchain bump is its own change with its own build and proof repairs, and for a library it is breaking for every consumer still on the older toolchain ([toolchain.md](toolchain.md#project-facts)); under the toolchain-tag scheme it is what creates the next tag.
3. **Packages in one repository that require each other**: a `path` dependency works only inside the repository; consumers resolve the sibling through the `git`/`subDir` requirement at the released tag. Check that each lakefile's `[[require]]` for a sibling names the tag being released or a path the consumer's checkout also has.
4. **Reservoir metadata**: `description`, `keywords`, `homepage`, `license` (SPDX), `licenseFiles`, `readmeFile` are read at each tag; update them in the release commit when they are stale. `reservoir = false` keeps a package out of the index.

## Lockfile Refresh

`lake-manifest.json` pins every dependency's commit; a release moves none of them. Run `lake build` and confirm `git status --porcelain lake-manifest.json` prints nothing: a manifest Lake rewrites means the lakefile and the manifest disagree, and that fix is a separate commit (`lake update <name>`), not part of the release diff. Consumers do not use this manifest's revisions for their own dependency resolution, but they see the toolchain and the `rev` of shared dependencies such as Mathlib: a library that pins a different Mathlib commit than its consumers forces them to choose.

## Secondary Version Carriers

- **Constants in source**: `def version : String := "X.Y.Z"` for a `--version` flag or a user agent — update it, or generate it from the lakefile in a `lakefile.lean` target.
- **Docs**: `[[require]]` snippets in the README and docs (`rev = "vX.Y.Z"` or `version = "X.Y.Z"`), the stated `lean-toolchain`, the Mathlib version a library is tested with, and the doc-gen4 site title.
- **Elsewhere**: `Dockerfile` labels, the CLI's help text, and the `formal/trace.yaml` notes that cite a code version.
- Add `--include="*.lean" --include="lakefile.toml" --include="*.md"` to the documentation grep, excluding `.lake/`.

## Pre-Release Gates

1. **Full check suite** from `toolchain.md` — `lake build --wfail`, `lake test`, `lake lint`, `lake shake` on a module-system package, and the axiom audit — with the inputs the CI workflow passes. In Mathlib mode run `lake exe cache get` first.
2. **Soundness**: no `sorry` in released modules (`--wfail` fails on it), `#print axioms` of every public theorem at most `propext`, `Classical.choice`, `Quot.sound`, and a kernel replay (`lake env leanchecker`) on the release commit. In a formal package, the `lean-verify` gate passes at the level the release claims.
3. **Clean build from the tag's content**: in a fresh clone under `.local/` (`git clone --depth 1 file://$PWD .local/release-check`), `lake build` with only the committed `lake-manifest.json` — it catches generated files, path dependencies, and an untracked module the root imports.
4. **Release artifacts**, when the project ships them: the `lean_exe` binaries built in CI for each target, or `lake build` followed by `lake pack` (packs the existing build directory; it does not build) and an inspection of the archive. `lake upload <tag>` attaches it to a GitHub release that must already exist — the workflow's step on the tag, never this skill's.
5. **API compatibility**: no Lean tool diffs a package's API. Review `git diff <previous-tag> -- '*.lean'` for removed or renamed `def`, `theorem`, `structure`, and `instance` declarations, changed signatures and statements, and `simp` attributes added or removed (a changed `simp` set breaks downstream proofs); a removed name needs a `@[deprecated newName (since := "YYYY-MM-DD")]` alias for a release cycle first. In a module-system package, only `public` declarations count.
6. **Reservoir eligibility**: a package meant to be indexed is a public GitHub repository with an OSI-approved SPDX license, a committed `lake-manifest.json`, and at least two stars; lean-action's `check-reservoir-eligibility` input checks exactly these in CI.
7. **Version is free**: no tag exists (`git ls-remote --tags origin '<tag>'` prints nothing).

## Semver Notes

- Lake reads `version` as `X.Y.Z` with an optional `-` suffix (a pre-release); tags carry the `v`. Lake's own guidance: a major bump needs migration work from users, a minor bump should be easy to adopt, a patch bump is fixes only — and it warns that any bump can break downstream code, because imports are transitive and proofs depend on reducibility and `simp` sets.
- `v0.Y.Z` promises nothing; projects bump the minor for breaking changes by convention.
- Breaking: removing or renaming a public declaration; changing a definition's type or a theorem's statement (including strengthening hypotheses); making a definition irreducible or changing its unfolding behaviour; adding or removing `@[simp]`, `@[ext]`, or instances that downstream elaboration picks up; changing an instance priority; moving declarations between modules (consumers import modules by name); raising `lean-toolchain` or the Mathlib pin.
- Compatible: new declarations in new modules, new theorems, proof changes that keep the statement, new namespaces. A new declaration in an existing module can still clash with a consumer's name in an `open` namespace — note it.
- Under the toolchain-tag scheme there is no semver: every tag may break consumers, and the changelog names the breaking changes per toolchain.
- Deprecate before removing: `@[deprecated]` with `since` in one release, removal in a later one.

## Tags, Reservoir, and Publishing

- One tag per release on the merge commit, `vX.Y.Z` or the toolchain tag. Several packages in one repository share it. Follow the project's tag history first.
- The tag publishes the package: consumers require it with `rev = "<tag>"` (Git) or `version` (Reservoir), and Reservoir's periodic index picks up new tags without an upload step. After the user pushes the tag, `curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>/versions | jq -r '.data[0].tag'` shows when it has been indexed. Pushing is the user's step; this skill never tags or pushes.
- Binaries and release archives are published by the release workflow on the tag ([cicd.md](cicd.md)), never from this skill.
- Tags are immutable once consumed: `lake-manifest.json` files downstream record the commit, so a moved tag leaves consumers on the old commit while new resolutions get the new one. A bad release is fixed forward with a new tag, never re-tagged or deleted.
