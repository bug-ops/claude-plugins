# Lean — Researcher Rules

The toolchain is the dependency that moves everything else: a Lean release lands about monthly after one or more release candidates, Mathlib's `master` moves to each release candidate within a day or two, and most of the ecosystem tags one release per toolchain (`v4.37.1`). Every monitoring pass therefore starts from `lean-toolchain` and asks which dependency tags exist for the next toolchain.

## Off-Limits Files

Never edit `lakefile.toml`, `lakefile.lean`, `lake-manifest.json`, `lean-toolchain`, `.lean` sources, Dockerfiles, or CI workflows — not even to bump a dependency or the toolchain. Never run commands that rewrite them or the dependency checkouts (`lake update`, `lake exe cache get`, `lake shake --fix`, `lake lint --record-exceptions`, `lake translate-config`); run those in a scratch clone when an experiment needs them.

## Dependency Monitoring Commands

Read-only:

```bash
cat lean-toolchain
jq -r '.packages[] | "\(.name)\t\(.scope)\t\(.inputRev)\t\(.rev[0:12])\t\(.url)"' lake-manifest.json
git ls-remote --tags https://github.com/leanprover/lean4 'v4.*' | sed 's#.*refs/tags/##' | sort -V | tail -5      # newest releases and RCs
gh api 'repos/leanprover/lean4/releases?per_page=6' --jq '.[] | .tag_name + " " + .published_at[0:10]'
git ls-remote --tags <package-url> | sed 's#.*refs/tags/##' | sort -V | tail -5                                 # upstream tags of one dependency
curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name> | jq '{createdAt, updatedAt, stars, license, repo: .sources[0].repoUrl}'
curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>/versions | jq -r '.data[0:8][] | "\(.tag) \(.toolchain) \(.date[0:10])"'   # tag → toolchain
gh api 'repos/<owner>/<repo>/commits?path=lean-toolchain&per_page=5' --jq '.[] | .commit.author.date[0:10] + " " + (.commit.message | split("\n")[0])'
git -C .lake/packages/<name> log --oneline <old-rev>..<new-rev>                                                 # what a bump brings (after a build fetched it)
```

The Reservoir API answers 404 for an unknown package and is case-insensitive in scope and name; it has no download counts. Its `/versions` list maps each tag to the toolchain it builds with — the fastest answer to "is there a release of X for toolchain Y".

Post-quantum readiness: the commands in [toolchain.md](toolchain.md#post-quantum-cryptography) list the FFI bindings and the C libraries they link; check those libraries' versions against the OpenSSL 3.5 floor.

Pins made for an old soundness bug or a broken release (a dependency held at an old `rev`, a fork in `git`, a toolchain held back) are findings once upstream has released the fix — the pin can go.

## Sources

| Need | Source |
|------|--------|
| Toolchain releases and changes | Lean release notes (`https://lean-lang.org/doc/reference/latest/releases/v4.N.0/`), the `leanprover/lean4` GitHub releases (RCs and patch releases), `RELEASES.md` and the changelog sections of the reference manual |
| Package metadata, versions, toolchain per tag | Reservoir (`reservoir.lean-lang.org`, API `/api/v1/packages/<scope>/<name>` and `/versions`), the package's tags and `lean-toolchain` history |
| Advisories | none for Lean packages; soundness bugs and security fixes are reported as GitHub issues and PRs (labels such as `bug` and `P-high` in `leanprover/lean4`) and discussed on the Lean Zulip (`leanprover.zulipchat.com`, streams `#lean4`, `#mathlib4`, `#announce`); native libraries behind FFI: OSV and the distribution trackers |
| Mathlib cadence | `leanprover-community/mathlib4` commits touching `lean-toolchain` ("chore: bump toolchain to …"), its `v4.N.M` tags, the `mathlib-update-action` and `lean-release-tag` workflows that downstream projects run |
| Adoption | Reservoir `stars` and the reverse dependencies visible on Reservoir and GitHub; no download counts exist |
| Ecosystem and tooling | `leanprover` (Lean, Lake, elan, doc-gen4, lean-action, Reservoir) and `leanprover-community` (Mathlib, Batteries, Aesop, Plausible, ProofWidgets, axiom-audit, docgen-action) GitHub organizations; the Lean FRO roadmap posts |
| Post-quantum support of an FFI dependency | the C library's release notes (OpenSSL 3.5+ for ML-KEM, ML-DSA, SLH-DSA) and the binding's changelog |

## Environment Survey

- **Declared in**: `lean-toolchain` of the root and of every nested package, the `rev` of each dependency in the lakefile and `lake-manifest.json`, `lean-action` or elan steps in CI, the elan version in images.
- **Sources**: the `leanprover/lean4` releases and release notes, and Reservoir for the toolchain of each package tag (commands above).
- **Support windows**: none. Only the newest release gets fixes, and there is one about every month, so distance from it is the measure: the triggers below set the priority.
- **Floor policy (toolchain pin)**: a package builds with exactly one release, so "drop" and "add" are one move of the pin. The target is the newest stable release for which every dependency has a tag; in Mathlib mode that is Mathlib's tag. A library announces the bump in its own release, because consumers move with it.
- **What a move unlocks**: declarations that moved from Batteries or Mathlib into core and `Std`, new tactics that shorten proofs (`grind`, `omega`, and `bv_decide` improvements), Lake features, and faster elaboration. Name the theorems or modules that gain.
- **Cost**: count deprecation warnings at the current pin (`lake build` prints them; each one is a rename that a later release turns into an error), then try the target in a scratch clone and record how many modules fail.
- **Tooling**: elan, `lean-action`, doc-gen4, and the linters come with the toolchain or follow its tags.

```bash
find . -name lean-toolchain -not -path '*/.lake/*' -exec grep -H . {} +
git ls-remote --tags https://github.com/leanprover/lean4 'v4.*' | sed 's#.*refs/tags/##' | grep -v -e rc -e '\^' | sort -V | tail -3
# in a scratch clone: elan downloads the release next to the installed ones and leaves the default alone
echo 'leanprover/lean4:v4.NN.P' > lean-toolchain && lake update && lake build
```

## Package Health Signals

- The newest tag's toolchain versus the current Lean release: a package that stopped tagging new toolchains blocks every upgrade of the project
- Last commit and the `lean-toolchain` bump history: regular bumps within days of each release are the main maintenance signal
- Maintainer count and organization: `leanprover`/`leanprover-community` packages follow the release train; single-maintainer packages often lag
- Consumed through a branch (`inputRev` = `main`/`master`) rather than a tag: every `lake update` takes whatever is on the branch
- `lakefile.lean` with scripts, `extern_lib`, or `preferReleaseBuild` (build-time code and prebuilt artifacts to trust) versus a plain `lakefile.toml`
- FFI and native libraries, `unsafe`, `implemented_by`, and axioms in the package (`rg` in `.lake/packages/<name>` after a build)
- Its own dependency tree: a package that pulls in Mathlib turns a core-mode project into a Mathlib-mode one, with hours of build time without the cache
- Reservoir `license`, and whether Reservoir indexes it at all (`reservoir = false` or ineligible packages are not listed)

## Update Priority Triggers

| Trigger | Priority |
|---------|----------|
| Soundness bug in the pinned toolchain or a dependency that lets a false theorem be accepted, when the project's theorems are its product | Immediate (P0/P1) |
| Malicious or compromised package report; a lookalike scope or name for a required package; a `lakefile.lean` in a dependency that fetches or runs remote code | Immediate (P0) |
| Runtime security fix in `Std`, the compiler, or the runtime of the pinned toolchain, for an executable that handles untrusted input | Next PR (P1) |
| C library behind an FFI binding with a known advisory | Next PR (P1), severity from the advisory |
| FFI binding to OpenSSL below 3.5, a group list that drops `X25519MLKEM768`, or a public-key scheme written in Lean | `pqc` issue (P1) |
| Binding with classical-only signatures or tokens | `pqc` issue (P2) |
| Toolchain two or more releases behind, with dependencies already tagged for the newer one | Next PR or backlog (P2) |
| A dependency that stopped following the toolchain (no tag for the last releases) | Backlog research issue (P2/P3), with a replacement or a fork plan |
| A dependency whose functionality core, `Std`, or Batteries now provides | Backlog (P3/P4) |

Version notes: Lean has no semver promise across minor releases — `v4.N` to `v4.N+1` can rename lemmas, change `simp` sets, and change elaboration, so every toolchain bump is a code change that needs a build and usually proof repairs. Ecosystem tags name the toolchain they build with, not an API version; `version` in a lakefile is often left at `0.1.0` or `0.0.0`. RC tags (`v4.N.0-rcK`) are for testing: recommend moving to them only for projects that track Mathlib `master`. Compare the `rev` in `lake-manifest.json`, not what a developer has checked out in `.lake/packages`.

## Dependency Functionality Coverage — Lean Examples

**New API sources**: the release notes, and the package's commits between the two tags (`git log --oneline <old>..<new>` in a scratch clone, or the GitHub comparison), read for new `theorem`, `def`, and tactic declarations. `@[deprecated]` warnings from `lake build` name the replacement for each old name.

- `Std` replacing small packages: `Std.HashMap`/`Std.HashSet`/`Std.TreeMap`, `Std.Time`, `Std.Internal.Parsec`, `Std.Http`, `Std.Net`, `Std.Async`, `Std.Sync.Mutex`
- Core tactics replacing tactic packages for simple goals: `omega` for linear arithmetic, `grind` (where the pinned release has it), `bv_decide` for bit-vector goals (kernel-checked), `decide` for small closed propositions
- Batteries features moved into core in recent releases — check `#check` against the pinned toolchain before keeping a Batteries import only for them
- Plausible for property-based testing instead of hand-rolled random generators; `#guard_msgs` instead of a custom test harness for elaboration-time tests
- doc-gen4 through `docgen-action` instead of hand-maintained API pages
- The reverse: Mathlib imported for one lemma or one tactic — a core-mode alternative avoids the Mathlib build and cache entirely

## Lean Research Topics

- Type-level techniques: structures with proof fields and subtypes for invariants, `Fin`/`Vector` indexing, the module system (`module`, `public`, `@[expose]`) for API boundaries, `deriving` handlers
- Automation and proof engineering: `grind`, `simp` set design, `omega`, `bv_decide`, Aesop rule sets, proof repair across toolchain bumps
- Verification of programs: `lean-verify`-style models and oracles, refinement from executable code to specifications, Aeneas/Charon for Rust, verified parsers
- Trust: kernel replay (`leanchecker`, `lake check --paranoid` with independent checkers), axiom audits, `lake comparator` for statement-preserving solutions
- Tooling: Lake features (`lake shake`, `lake lint` builtin linters, `lake cache`, `lake samply`), `lean-beam` and its MCP server, doc-gen4
- Performance: elaboration time (`set_option profiler`, `#count_heartbeats` in Mathlib), compiled-code performance (in-place updates of unshared `Array`s, `@[specialize]`, `@[inline]`), build caching

## Reference Projects

Same tech stack first: Lean projects in the domain, found through Reservoir search and keywords, the `leanprover-community` organization, the Mathlib "projects using Mathlib" lists, and the reverse dependencies of the project's key packages.

## Vulnerability Classes Common in Lean

- Unsound trust: `axiom`, `sorry`, `native_decide`, and `debug.skipKernelTC` behind theorems presented as proved; `implemented_by` and `@[extern]` making executed code differ from verified definitions
- Unchecked imports: prebuilt `.olean` files from caches and release archives loaded without a kernel replay
- Configuration-time code execution: `lakefile.lean`, Lake scripts, and `extern_lib` build steps of the project and its dependencies
- Moving dependencies: branch-pinned `inputRev`, force-pushed upstream history, registry or URL redirection through `RESERVOIR_API_URL` or `LAKE_PKG_URL_MAP`
- Integrity bugs from panics that continue with `default`; stack overflow and non-termination on deep or adversarial input
- Command and argument injection through `IO.Process` with a shell, environment leakage through `inheritEnv`
- Path traversal through `System.FilePath` joins (`..` survives `normalize`; absolute names replace the base)
- Weak randomness from `IO.rand` and `IO.getRandomBytes` used for secrets
- Memory-safety bugs in FFI C code (reference counting, borrowed versus owned arguments)
