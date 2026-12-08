# Python — Release Mechanics

Applied by the `release` skill to every distribution in scope. Commands from `toolchain.md` are referenced by name; `<run>` is the project's runner.

## Project Structure

- **Single distribution**: the root `pyproject.toml` with a `[project]` table.
- **Workspace**: `[tool.uv.workspace] members` globs in the root `pyproject.toml`, with one `uv.lock` at the root. A root without a `[project]` table, or with `[tool.uv] package = false`, is not a distribution and has no version to bump.
- Versioned units are the members that are published. Members that are never uploaded (applications, internal tooling; often marked with a `Private :: Do Not Upload` classifier, which PyPI rejects) are bumped only when the project keeps them in lockstep.
- List members: `uv workspace list`, or read the `members` globs directly.

## Release Tooling

Check before editing anything — when a tool owns versions, drive it instead:

| Marker | Tool | Version step |
|--------|------|--------------|
| `[tool.semantic_release]` in `pyproject.toml` | python-semantic-release | Versions are computed in CI from commits; this skill only finalizes docs |
| `release-please-config.json`, `.release-please-manifest.json` | release-please | Versions come from the release PR the bot opens; do not bump by hand |
| `[tool.bumpversion]`, `.bumpversion.toml` | bump-my-version | `<run> bump-my-version bump <patch\|minor\|major> --no-commit --no-tag` updates every file its config lists; `--dry-run` previews |
| `[tool.commitizen]`, `.cz.toml` | Commitizen | `<run> cz bump --files-only --increment <PATCH\|MINOR\|MAJOR>` updates the version files without committing or tagging |
| `[tool.towncrier]`, a `changelog.d/` or `newsfragments/` directory | towncrier | The changelog comes from fragments: `<run> towncrier build --draft --version X.Y.Z` to preview, then `--yes` in place of `--draft`; the version itself is bumped as below |
| `dynamic = ["version"]` with a VCS source (`hatch-vcs`, `setuptools-scm`, `uv-dynamic-versioning`, `versioningit`) | Version derived from git | The tag is the version: nothing to edit in a manifest |

With a version derived from git there is no version line to change: finalize the changelog and docs, then tell the user which tag creates the release. Without a pending fragment or releasable commit for a tool that needs one, stop and ask.

## Version Source of Truth

- **Static**: `[project].version` in `pyproject.toml`. `uv version --short` reads it; legacy Poetry projects keep it in `[tool.poetry].version` (`poetry version --short`).
- **Dynamic** (`dynamic = ["version"]`): the build backend names the source — hatchling `[tool.hatch.version] path = "src/<package>/__about__.py"`; setuptools `[tool.setuptools.dynamic] version = { attr = "<package>.__version__" }` or `{ file = "VERSION" }`; flit-core reads `__version__` from the package; pdm-backend `[tool.pdm.version]`; maturin takes the version from `Cargo.toml` (follow the Rust release file). Bump the source the backend names; never add a static `version` next to `dynamic`.
- Each published workspace member has its own version; lockstep workspaces keep them equal.

## Manifest Updates

1. The version of each versioned distribution, at its source of truth. Static version with uv: `uv version --bump <patch|minor|major>` or `uv version X.Y.Z` (`--package <name>` for a workspace member, `--dry-run` to preview); it updates `pyproject.toml` and refreshes the lockfile. Other tools: `poetry version <patch|minor|major>`, `hatch version <patch|minor|major>` (dynamic hatchling sources too). Otherwise the Edit tool.
2. Internal dependencies between workspace members: the `{ workspace = true }` source stays; the requirement in `[project].dependencies` is what consumers get. A sibling listed without a version constraint publishes as unconstrained — raise or add the lower bound (`"shop-core>=1.4"`) when the dependent needs the new release.
3. `requires-python`, dependency floors, and extras — change deliberately; raising a floor or removing an extra is breaking.

## Lockfile Refresh

Run the manager's lock so the lockfile records the new versions:

| Manager | Command |
|---------|---------|
| uv | `uv lock` (already done by `uv version`) |
| Poetry | `poetry lock` |
| PDM | `pdm lock --update-reuse` |

The diff must show only the project's own version lines; dependency versions that moved mean the lock picked up upstream releases, which is a separate change. Stage every changed `pyproject.toml`, version file, and the lockfile.

## Secondary Version Carriers

- `__version__ = "X.Y.Z"` constants in source, unless they are the dynamic source or read the metadata (`importlib.metadata.version("<distribution>")`).
- `CITATION.cff` (`version`, `date-released`), Sphinx `docs/conf.py` (`release`, `version`), the API version passed to the web framework (OpenAPI `info.version`), `Dockerfile` labels, Helm `appVersion`, conda recipes.
- Install snippets in docs (`pip install <name>==X.Y.Z`, `rev: vX.Y.Z` of a pre-commit hook).
- Native core from the same repo (PyO3 with maturin): `Cargo.toml` and the Python package move in lockstep — follow the Rust release file too.
- Add `--include="*.toml" --include="*.cfg" --include="*.cff" --include="*.py"` to the documentation grep, excluding `.venv/` and lockfiles.

## Pre-Release Gates

1. **Full check suite** from `toolchain.md`, including the type check and the build.
2. **Build**: remove old artifacts from `dist/`, then `uv build --no-sources` (builds as a consumer's installer will, without workspace and path sources) or `python -m build`. Both the source distribution and the wheel must build.
3. **Package contents**: `tar tzf dist/<name>-X.Y.Z.tar.gz` and `unzip -l dist/<name>-X.Y.Z-*.whl` — package modules, `py.typed`, data files, and the license present; no tests, fixtures, `.env`, or credentials. Then the **Package check** commands (`twine check --strict dist/*`, `check-wheel-contents dist/*.whl`).
4. **Installed-wheel smoke test**, from a directory outside the repository: `uv run --isolated --no-project --with <path>/dist/<wheel> -- python -c "import <package>"`, plus each console script. A failure here is a packaging bug the test suite cannot see.
5. **Types as shipped**: for a typed distribution, the **Public API breakage** completeness check (`pyright --verifytypes <package> --ignoreexternal`); a drop in completeness is an API regression.
6. **API compatibility**: `griffe check <package> -a <last-release-tag>` (`-s src` for a src layout; needs the full git history) lists breaking changes since the tag, and the bump must reflect them. Without griffe, diff the public modules and `__all__` against the tag.
7. **Version policy**: `requires-python` still matches the CI matrix minimum and the classifiers. Raising it is a breaking change.
8. **Version is free**: `curl -s -o /dev/null -w '%{http_code}' https://pypi.org/pypi/<name>/X.Y.Z/json` returns `404`. PyPI never accepts the same filename twice.

## Semver Notes

- Versions are PEP 440: `X.Y.Z`, pre-releases `X.Y.ZaN`, `bN`, `rcN` (no hyphen), `.postN`, `.devN`. The tag may carry a `v`; the version does not. Installers skip pre-releases unless asked.
- For `0.Y.Z`, a minor bump is the breaking one; `~=0.5.0` does not match `0.6.0`. Projects on calendar versions follow their own documented policy.
- Breaking: removing or renaming a public name or module, adding a required parameter, making a parameter keyword-only or reordering positional ones, narrowing an accepted type, widening a returned type, changing the exceptions raised, removing an extra or a console script, raising `requires-python` or a dependency floor, dropping `py.typed`.
- Type-only changes are API changes: typed consumers check against the annotations.
- Deprecate before removing: `warnings.deprecated` in a minor release, removal in the next major.

## Tags, Indexes, and Publishing

- Lockstep: one tag `vX.Y.Z`. Independent workspace versions: one tag per distribution (`<name>-vX.Y.Z`) — follow the project's existing tag history first.
- Publishing runs from CI after the tag (`uv publish`, `pypa/gh-action-pypi-publish`, `twine upload`), never from this skill.
- Trusted Publishing: publish from GitHub Actions with `permissions: id-token: write` and a trusted publisher configured on PyPI for that workflow and environment, so no long-lived API token is needed. `pypa/gh-action-pypi-publish` also uploads attestations; `uv publish` does not generate them.
- Platform wheels (cibuildwheel, maturin) are all built before the upload job starts; a release with a source distribution and half of its wheels forces source builds on the missing platforms.
- A pre-release (`X.Y.ZrcN`) goes to the same project and stays invisible to default installs. TestPyPI is for rehearsing a new publishing setup, not for versions users install.
- PyPI files are immutable and a filename cannot be reused after deletion; a bad release is fixed forward and yanked with a reason (installers then skip it unless it is pinned exactly).
