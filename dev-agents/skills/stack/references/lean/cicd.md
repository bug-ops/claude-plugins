# Lean — CI/CD Rules

SHAs below were resolved on 2026-12-20. Re-resolve them for the version you add (see Action Pinning in the agent prompt); never copy them blindly. Three Lean-community actions publish no release tags, only a moving `v1` branch (`docgen-action`, `mathlib-update-action`, `lean-release-tag`): pin the commit the branch points to (`gh api repos/<owner>/<repo>/branches/v1 --jq .commit.sha`), mark it `# v1 branch head`, and re-resolve it on purpose — Dependabot can only propose updates for tagged actions. The toolchain comes from `lean-toolchain` through elan, never from an action input. `leanprover/lean-action` is the full check suite from `toolchain.md`: keep its inputs equal to what developers run locally. `main` in the templates stands for the repository's default branch: substitute the real one (`git remote show origin`) in `branches:`, `refs/heads/`, and the like.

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
  build:
    name: Build, test, lint, axioms
    runs-on: ubuntu-latest
    timeout-minutes: 60
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: leanprover/lean-action@841eaf6e2f0625d0822542fb7d8c2ebde453927c # v1.8.0
        with:
          build-args: "--wfail"
          axiom-audit: "true"          # allowlist defaults to propext,Classical.choice,Quot.sound
      # Module-system packages only (every file opens with `module`); delete the step otherwise.
      # Runs after the build: it reads the built .olean files and exits 1 when an import can go.
      - name: Unused imports
        run: lake shake

  kernel:
    name: Kernel replay (lake check)
    needs: [build]
    runs-on: ubuntu-latest
    timeout-minutes: 60
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      # bubblewrap needs unprivileged user namespaces, which GitHub-hosted Ubuntu runners restrict.
      - run: sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
      - uses: leanprover/lean-action@841eaf6e2f0625d0822542fb7d8c2ebde453927c # v1.8.0
        with:
          lake-check: "true"           # "paranoid" adds every bundled independent checker
```

- **`lake build --wfail` is the type-safety gate** and a required job, never `continue-on-error`: it fails on `sorry`, on linter warnings from the [Lakefile Baseline](init.md#lakefile-baseline) (`linter.missingDocs`, unused variables), and on deprecation warnings. `lake test` and `lake lint` run through lean-action's `auto-config`, which turns them on when the workspace has a test or lint driver; set `test: "true"` / `lint: "true"` to make a missing driver fail instead of being skipped silently.
- **Axiom audit**: `axiom-audit: "true"` builds `leanprover-community/axiom-audit` with the project's toolchain and fails when a declaration under the root namespace depends on an axiom outside `axiom-audit-allow` (it sees `sorryAx`, the `<decl>._native.native_decide.ax_…` axioms of `native_decide`, and axioms that arrive through imports). Widen `axiom-audit-allow` only with an exception recorded in the code ([Type Safety Policy](toolchain.md#type-safety-policy)); `axiom-audit-root` overrides the namespace it detects from the first `lean_lib`.
- **Kernel replay**: `lake-check` builds the project from source inside a bubblewrap sandbox, exports it, and replays it through the kernel (Linux only, Lean v4.35.0-rc1 or newer; `paranoid` needs v4.35.0-rc2). The `sysctl` line lifts the namespace restriction for the whole runner; an AppArmor profile for `bwrap` alone is the narrower alternative. `leanchecker: "true"` (`lake env leanchecker` on the built environment) is the lighter replay; Mathlib-dependent projects set `LEAN_NUM_THREADS` on that step to cap its memory. `nanoda` is deprecated in lean-action: use `lake-check: "paranoid"`.
- **Mathlib mode**: `use-mathlib-cache` defaults to `auto` and runs `lake exe cache get` when Mathlib is a dependency; never build Mathlib from source in CI. Add `mk_all-check: "true"` when the project keeps a root file that imports every module (`lake exe mk_all --check`; the `mk_all` executable comes with Mathlib).
- **Formal package** (`lean-verify`): its own workflow comes from [formal-ci.yml.tmpl](../../../lean-verify/templates/formal-ci.yml.tmpl) (and `formal-ci-diff.yml.tmpl` for the oracle diff) — lean-action with `lake-package-directory: formal`, then `formal/scripts/check-gate.sh`, which alone decides proof status. Keep that workflow as the template generates it; raise its lean-action pin together with this one.
- **Several packages in one repository**: one job per package directory (`lake-package-directory:`), each with its own `lean-toolchain` and cache key.

## Caching Strategies

### Lake build directory

lean-action caches `<lake-package-directory>/.lake` with `actions/cache` (`use-github-cache`, default `true`), keyed on OS, architecture, `lean-toolchain`, `lake-manifest.json`, and the commit, falling back to the newest entry with the same toolchain and manifest. Do not add a second cache for `.lake` or `~/.elan`. A toolchain or manifest change starts cold; in Mathlib mode the Mathlib cache makes that cheap.

### Mathlib cache

`lake exe cache get` downloads prebuilt Mathlib `.olean` files for the pinned Mathlib commit from Mathlib's cache server; lean-action runs it when it detects Mathlib. It only helps when the `rev` in `lake-manifest.json` is a Mathlib commit the cache has (a tag or a `master` commit) and the toolchain matches Mathlib's `lean-toolchain`. These artifacts are trusted without re-checking: the `kernel` job is what replays them ([security.md](security.md)).

### Release builds

A release job does not restore caches (`use-github-cache: "false"`): a cache written by a PR run must not feed a release build.

## Security Scanning

- **No advisory scanner exists for Lean packages** (Dependabot and Renovate have no Lake ecosystem, OSV has no Lean entries): the review of each `lake-manifest.json` change is the dependency gate ([security.md](security.md) **Advisory audit**). Make it visible: a PR that changes `lake-manifest.json`, `lakefile.*`, or `lean-toolchain` gets a CODEOWNERS entry that requires a maintainer's review.
- The axiom audit and `lake-check` above are the soundness scanners; both are required jobs for a project whose theorems are its product.
- **Committed manifest**: CI builds what is committed. A step that runs `lake update` in the main workflow is a finding — resolution belongs in the update workflow below, through a PR.
- **Post-quantum gate**: run the check commands from [toolchain.md](toolchain.md#post-quantum-cryptography) as a step, and fail when a lakefile links a crypto library the project has not reviewed:

  ```yaml
  - name: Crypto links reviewed
    run: |
      if rg -n 'moreLinkArgs|moreLeancArgs|extern_lib' lakefile.toml lakefile.lean 2>/dev/null | rg -q -- '-lssl|-lcrypto|-lsodium|-lmbedcrypto'; then
        echo "Crypto library linked: check its version against the post-quantum rules and record the review"; exit 1
      fi
  ```

  Once reviewed, replace the failure with a version check of the linked library (OpenSSL 3.5+); an unavoidable classical-only binding gets a risk issue, not a silenced step.
- Secret scanning (gitleaks) on push.

## Dependabot / Renovate

**.github/dependabot.yml:**
```yaml
version: 2
updates:
  - package-ecosystem: github-actions
    directory: "/"
    schedule:
      interval: weekly
```

Neither Dependabot nor Renovate updates Lake dependencies or `lean-toolchain`, and neither updates the branch-pinned `v1` actions. Lean updates come from one of two workflows:

**Mathlib mode — `.github/workflows/update.yml`** (the workflow `lake new <name> math` generates, pinned):

```yaml
name: Update Dependencies

on:
  schedule:
    - cron: "0 8 * * 1"
  workflow_dispatch:

permissions:
  contents: read

jobs:
  check-for-updates:
    runs-on: ubuntu-latest
    outputs:
      is-update-available: ${{ steps.check.outputs.is-update-available }}
      new-tags: ${{ steps.check.outputs.new-tags }}
    steps:
      - id: check
        uses: leanprover-community/mathlib-update-action@d2813fb906f1f47c9e3bee0345f199fd404fefdf # v1 branch head
        with:
          intermediate_releases: latest     # all | latest | master
  do-update:
    needs: check-for-updates
    if: needs.check-for-updates.outputs.is-update-available == 'true'
    runs-on: ubuntu-latest
    permissions:
      contents: write
      issues: write
      pull-requests: write
    strategy:
      max-parallel: 1
      matrix:
        tag: ${{ fromJSON(needs.check-for-updates.outputs.new-tags) }}
    steps:
      - uses: leanprover-community/mathlib-update-action/do-update@d2813fb906f1f47c9e3bee0345f199fd404fefdf # v1 branch head
        with:
          tag: ${{ matrix.tag }}
          on_update_succeeds: pr
          on_update_fails: issue
```

It moves Mathlib to each new release tag (with its toolchain), builds, and opens a PR or, when the build breaks, an issue. The PR still gets the manifest review; it is never auto-merged. The action pins its own inner `checkout` and `lean-action` versions.

**Core mode**: a scheduled job that runs `lake update` and `lake build --wfail` in CI without committing anything, so a broken upstream shows up as a failed run; the bump itself is a developer's PR. Watch new Lean releases the same way: the [researcher.md](researcher.md) commands list them.

## Minimum Version Check

Lean has no version ranges: `lean-toolchain` names the one toolchain the package builds with, and consumers must use a toolchain their whole dependency graph agrees on. There is no floor to test. What CI can do is look ahead: an optional, non-required job that sets `lean-toolchain` to the newest release candidate (`echo leanprover/lean4:v4.N.0-rcK > lean-toolchain` in the job, never committed) and builds, so the next bump's breakage is known early. Mathlib-mode projects get this from Mathlib's own release-candidate tags through the update workflow.

## Release Workflow

The tag is the release ([release.md](release.md)). Libraries need no workflow beyond optional toolchain tags; executables and packages that publish prebuilt archives (`preferReleaseBuild` consumers) build on the tag.

**Toolchain tags** (Mathlib-ecosystem convention) — `.github/workflows/create-release.yml`:

```yaml
name: Create Release

on:
  push:
    branches: [main]
    paths: [lean-toolchain]

permissions:
  contents: read

jobs:
  lean-release-tag:
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - uses: leanprover-community/lean-release-tag@9ca7ed09e240259871327bfc3a3a8d8c4bcb41aa # v1 branch head
        with:
          do-release: true
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

It tags the first commit that moves `lean-toolchain` to each new Lean release (`v4.37.1`) and, with `do-release`, creates a GitHub release for it.

**Binaries and build archives on a version tag:**

```yaml
name: Release

on:
  push:
    tags: ['v*']

permissions:
  contents: read

jobs:
  create:
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - run: gh release create "$GITHUB_REF_NAME" --repo "$GITHUB_REPOSITORY" --verify-tag --generate-notes
        env:
          GH_TOKEN: ${{ github.token }}

  build:
    needs: [create]
    runs-on: ${{ matrix.os }}
    timeout-minutes: 60
    environment: release
    strategy:
      matrix:
        os: [ubuntu-latest, macos-latest]
    permissions:
      contents: write
      id-token: write
      attestations: write
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: leanprover/lean-action@841eaf6e2f0625d0822542fb7d8c2ebde453927c # v1.8.0
        with:
          build-args: "--wfail"
          use-github-cache: "false"
      - run: lake pack
      - uses: actions/attest-build-provenance@4d101475d8b20a2381f78447822ac1eab6504dd8 # v4.2.2
        with:
          subject-path: |
            .lake/*.tar.gz
            .lake/build/bin/<exe-name>
      - run: gh release upload "$GITHUB_REF_NAME" .lake/*.tar.gz
        env:
          GH_TOKEN: ${{ github.token }}
```

- `lake pack` writes `.lake/<package>-<platform-target>.tar.gz` (the default `buildArchive`) from the existing build directory; it does not build. `lake upload <tag>` packs and uploads in one step through `gh`; the separate steps above let the archive be attested first. A dependency with `preferReleaseBuild` downloads exactly this archive by name, so keep the default name or set `buildArchive` on both sides.
- Lean compiles through its bundled C toolchain for the host: build each shipped platform natively in the matrix, not by cross-compiling. Proof-only packages ship no archive.
- Consumers verify provenance with `gh attestation verify <file> --repo <owner>/<repo>`.
- The `tags:` filter matches the project's tag form; with both toolchain tags and version tags, narrow it (and `versionTags`) to the release form ([release.md](release.md)).

### Documentation site

`leanprover-community/docgen-action@56dff2bb89f3e9b8c1b6d5c8410362c19de2d904 # v1 branch head` builds doc-gen4 API docs (and a blueprint with `blueprint: true`) and deploys them to GitHub Pages on `push` events. It runs `lake` from the elan that lean-action installed, so it follows a lean-action step in the same job; give that job `pages: write` and `id-token: write`, and only on `main` — never grant them to the PR workflow.

## Configuration Matrix

The configurations that break independently in Lean:

- **Toolchain**: exactly the pinned `lean-toolchain`; the next release candidate only in the optional look-ahead job.
- **Operating systems**: proofs and pure libraries are platform-independent — Linux is enough. Executables and anything with `@[extern]`, `extern_lib`, or `moreLinkArgs` build and test on each shipped OS (`ubuntu-latest`, `macos-latest`, `windows-latest`).
- **Packages**: each Lake package in the repository on its own (`lake-package-directory`), including `formal/`.
- **Dependency mode**: a library that supports use with and without Mathlib builds both ways; a Mathlib-mode project builds against the Mathlib commit in its manifest only.
- **Build options**: options passed with `-K` in CI (`lake build -Kenv=dev`) or per-package `leanOptions` are part of the configuration — the local full check suite uses the same ones.

## Common Issues & Solutions

**Slow builds:**
- In Mathlib mode, the Mathlib cache must hit: a `rev` that is not a Mathlib tag or `master` commit, or a `lean-toolchain` different from Mathlib's, makes `lake exe cache get` fetch nothing and CI builds Mathlib for hours. Align both, then rerun.
- Keep lean-action's `.lake` cache; split slow optional checks (`lake-check`, `leanchecker`, docs) into jobs that run after `build`.
- Profile slow files (`set_option profiler true`, [performance.md](performance.md)) rather than raising `timeout-minutes`.

**Out of memory:** `leanchecker` and `lake-check` on large environments run many threads; set `LEAN_NUM_THREADS` (start with `"1"`, raise it while memory allows) on that step.

**`lake check` fails at once on GitHub-hosted runners:** the sandbox cannot start without unprivileged user namespaces — add the `sysctl` step (or an AppArmor profile for `bwrap`). Namespace-style container runners need a privileged container instead.

**`lake shake` fails:** "`lake shake` only works with `module`s" means the package is not on the module system — remove the step; "out of date oleans" means it ran before `lake build`. A report with exit 1 lists imports to remove: apply them locally with `lake shake --fix` and rebuild.

**`--wfail` fails after a dependency update:** deprecation warnings from the new version. Move to the replacement names the warning gives; never drop `--wfail` or turn off the linter to land the update.

**Passes locally, fails in CI:** a stale `.lake` locally (run `lake build` from clean, `rm -rf .lake/build`), an uncommitted module the root imports, a `lake-manifest.json` that differs from the lakefile (CI resolves what is committed), or different `-K` options. In Mathlib mode, a local Mathlib built from source instead of the cache can hide a toolchain mismatch.

**Flaky failures:** elaboration is deterministic; a flaky Lean job is a resource limit (heartbeats near the limit, memory) or a network step (toolchain or cache download). Raise `maxHeartbeats` only for the one declaration with a reason comment, and rerun network failures — never retry `lake build` in a loop.
