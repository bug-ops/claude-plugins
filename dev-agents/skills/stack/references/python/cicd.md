# Python — CI/CD Rules

SHAs below were resolved on 2026-12-08. Re-resolve them for the version you add (see Action Pinning in the agent prompt); never copy them blindly. Examples use uv; for Poetry or PDM replace the `astral-sh/setup-uv` step with `actions/setup-python` plus the manager's install (`pipx install poetry`, `poetry sync`; `pdm sync --clean`), and for pip use `actions/setup-python` with `cache: pip` and `pip install --require-hashes -r requirements.txt`. Prefer the repo's task runner over raw tool calls — it is the full check suite from `toolchain.md`. `main` in the templates stands for the repository's default branch: substitute the real one (`git remote show origin`) in `branches:`, `refs/heads/`, `origin/` filters, and the like.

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
      - uses: astral-sh/setup-uv@36300bab3f61b84e19f32b6bd26b7897f3c7e951 # v10.4.2
        with:
          enable-cache: true
      - run: uv sync --locked
      - run: uv run --no-sync ruff format --check
      - run: uv run --no-sync ruff check
      - run: uv run --no-sync basedpyright

  test:
    name: Test (${{ matrix.os }}, Python ${{ matrix.python }})
    needs: [check]
    runs-on: ${{ matrix.os }}
    timeout-minutes: 20
    strategy:
      fail-fast: false
      matrix:
        os: [ubuntu-latest, macos-latest, windows-latest]
        python: ["3.12", "3.13", "3.14", "3.15"]
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: astral-sh/setup-uv@36300bab3f61b84e19f32b6bd26b7897f3c7e951 # v10.4.2
        with:
          enable-cache: true
          python-version: ${{ matrix.python }}
      - run: uv sync --locked
      - run: uv run --no-sync pytest

  coverage:
    name: Coverage
    needs: [check]
    runs-on: ubuntu-latest
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: astral-sh/setup-uv@36300bab3f61b84e19f32b6bd26b7897f3c7e951 # v10.4.2
        with:
          enable-cache: true
      - run: uv sync --locked
      - run: uv run --no-sync pytest --cov --cov-branch --cov-report=xml
      - uses: codecov/codecov-action@303a32d7a59b442fa8d48b6a1cc6825c09c847a5 # v7.1.1
        with:
          token: ${{ secrets.CODECOV_TOKEN }}
          files: coverage.xml

  security:
    name: Security
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: astral-sh/setup-uv@36300bab3f61b84e19f32b6bd26b7897f3c7e951 # v10.4.2
      - run: uv audit --locked
      - if: github.event_name == 'pull_request'
        uses: actions/dependency-review-action@bbc44d14a204704ccc493733616cd1e93a0321ec # v5.0.1
        with:
          fail-on-severity: high
```

- **The type check is a required job**, next to lint and tests: the configured checker's command from `toolchain.md` replaces `basedpyright` above. It runs after `uv sync`, because the checker resolves imports against the project environment.
- `uv sync --locked` fails when `uv.lock` is stale; `uv run --no-sync` then reuses that environment without re-resolving. Workspaces add `--all-packages`.
- Python matrix: every supported CPython minor inside `requires-python` (check the Python release cycle — drop end-of-life versions, add a new one when it lands); the free-threaded build (`3.14t`) when the package claims it. Applications that deploy one version test only that one, from `.python-version`.
- Type-check matrix: a library that supports several Python versions type-checks against the floor as well (`--pythonversion 3.12`, `--python-version 3.12`), since typeshed and syntax differ by version.
- Coverage: `[tool.coverage.run] source = ["<package>"]`, `branch = true`; thresholds live in one place (`[tool.coverage.report] fail_under` or `codecov.yml`).
- Gradual mode: there is no type-check job yet. Propose one that covers the already-clean paths and grows; never add a job that is allowed to fail.

## Caching Strategies

### Package cache

`astral-sh/setup-uv` with `enable-cache: true` caches uv's download and build cache keyed on `uv.lock` (`cache-dependency-glob` for other lockfiles). `actions/setup-python` does the same for pip, Poetry, and Pipenv through `cache:`. Never cache `.venv` across lockfile changes.

### Tool caches

```yaml
- uses: actions/cache@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6.1.0
  with:
    path: |
      .mypy_cache
      .ruff_cache
    key: tools-${{ runner.os }}-${{ hashFiles('uv.lock') }}-${{ github.sha }}
    restore-keys: tools-${{ runner.os }}-${{ hashFiles('uv.lock') }}-
```

mypy's incremental cache is the one that pays; ruff, ty, pyrefly, and pyright are fast enough without one. Save caches only from `main` (`actions/cache/restore` on PRs, or a `save` step guarded by `if: github.ref == 'refs/heads/main'`).

### Monorepos

- uv workspace: `uv sync --locked --all-packages`, then `uv run --no-sync --package <name> pytest` per member, or a matrix over `uv workspace list`.
- Changed members only: a paths filter per member directory; shared root configuration (`pyproject.toml`, `uv.lock`) triggers every member.

## Security Scanning

- `uv audit --locked` (or `pip-audit`, `osv-scanner`; commands in `toolchain.md`) on every run and on a schedule, since advisories appear without a commit.
- `actions/dependency-review-action` blocks PRs that add vulnerable or disallowed-license dependencies (`allow-licenses` / `deny-licenses` inputs).
- Install policy in CI: `uv sync --locked` verifies the lockfile hashes; `no-build = true` and `exclude-newer` in `[tool.uv]` (see `security.md`) keep source builds and brand-new releases out.
- Post-quantum gate: assert the interpreter links OpenSSL 3.5 or newer (`uv run --no-sync python -c "import ssl, sys; sys.exit(ssl.OPENSSL_VERSION_INFO < (3, 5))"`) on the image and Python version the service deploys with, and ban the classical-only packages from `toolchain.md` with ruff `banned-api`.
- Secret scanning (gitleaks) on push; `ruff check --select S` is part of the lint job.

## Dependabot / Renovate

**.github/dependabot.yml:**
```yaml
version: 2
updates:
  - package-ecosystem: uv           # pip for requirements files, Poetry, and PDM
    directory: "/"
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

Renovate alternative (`renovate.json`): extend `config:recommended` and `helpers:pinGitHubActionDigests`, group minor and patch updates with a `packageRules` entry. Use one bot, not both.

## Minimum Version Check

```yaml
min-python:
  runs-on: ubuntu-latest
  timeout-minutes: 15
  steps:
    - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
    - uses: astral-sh/setup-uv@36300bab3f61b84e19f32b6bd26b7897f3c7e951 # v10.4.2
      with:
        enable-cache: true
    - id: floor
      run: echo "version=$(grep -m1 -oE 'requires-python *= *">=[0-9.]+' pyproject.toml | grep -oE '[0-9]+\.[0-9]+')" >> "$GITHUB_OUTPUT"
    - run: uv sync --locked --python ${{ steps.floor.outputs.version }}
    - run: uv run --no-sync pytest
```

Published libraries also test the lowest dependency versions they declare: `uv sync --resolution lowest-direct` in a separate job, without `--locked`.

## Release Workflow

Trusted publishing: PyPI exchanges the workflow's OIDC token for a short-lived upload token, so no API token is stored. Build once, publish the same files.

```yaml
name: Release

on:
  release:
    types: [published]

permissions:
  contents: read

jobs:
  build:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: astral-sh/setup-uv@36300bab3f61b84e19f32b6bd26b7897f3c7e951 # v10.4.2
      - run: uv build --no-sources
      - run: uvx twine check --strict dist/*
      - uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: dist
          path: dist/

  publish:
    needs: [build]
    runs-on: ubuntu-latest
    timeout-minutes: 10
    environment: pypi
    permissions:
      id-token: write
    steps:
      - uses: actions/download-artifact@9000827ccba6bdab643e8b6fd33ac0654aef8333 # v8.0.2
        with:
          name: dist
          path: dist/
      - uses: pypa/gh-action-pypi-publish@7245906fb61fa33a13554f9d5fb856fe61758086 # v1.14.3
```

- Configure the trusted publisher on PyPI for this repository, workflow file, and the `pypi` environment; protect that environment with required reviewers.
- `pypa/gh-action-pypi-publish` generates and uploads PEP 740 attestations by default. `uv publish` also supports trusted publishing, but only uploads attestations that already exist.
- `uv build --no-sources` builds against published metadata, without `[tool.uv.sources]` overrides — the way a consumer would install.
- Compiled extensions build wheels per platform with `cibuildwheel` (or `maturin` for PyO3) in a matrix, then publish from the same `publish` job.
- Run the package checks from `toolchain.md` (`twine check`, `check-wheel-contents`) and a smoke test that installs the built wheel into a clean environment before publishing.

## Configuration Matrix

Python has no compile-time features; the configurations that break independently are:

- **Interpreter versions and builds**: every supported minor, the free-threaded build when claimed, PyPy only when tested.
- **Extras**: test with no extra installed and with each one (`uv sync --locked --extra <name>`, `--all-extras`); an import of an optional dependency outside its guard fails only in the bare install.
- **Dependency bounds**: lowest declared versions (`--resolution lowest-direct`) and the latest ones (a scheduled job with `uv lock --upgrade`).
- **Platforms**: Linux, macOS, Windows for path handling, encodings, and process spawning; wheels for each claimed platform tag.
- **Type checkers**: a library that promises typed consumers runs `pyright --verifytypes <package> --ignoreexternal` and, when it claims mypy support too, `mypy` over a small consumer fixture.

## Common Issues & Solutions

**Slow builds:**
- Cache the package manager's download cache; install with `uv sync --locked`
- Run format, lint, type check, and tests as parallel jobs, not one serial job
- Parallel tests with `pytest -n auto` (pytest-xdist); split long suites with `pytest-split` or a path matrix
- Changed-member runs in workspaces

**Flaky tests:**
```yaml
- uses: nick-fields/retry@ad984534de44a9489a53aefd81eb77f87c70dc60 # v4.0.0
  with:
    max_attempts: 3
    timeout_minutes: 15
    command: uv run --no-sync pytest
```

Runner-level reruns (`pytest --reruns 2` with pytest-rerunfailures) are narrower than retrying the whole step; both are stopgaps. `pytest -p randomly --randomly-seed=<seed>` reproduces an order-dependent failure.

**Lockfile drift:** `uv sync --locked` (and `poetry check --lock`, `pdm lock --check`) fail when `pyproject.toml` and the lockfile disagree — fix by running the lock command locally and committing the lockfile, never by dropping the flag.

**Type check passes locally, fails in CI:** a different checker version (pin it as a dev dependency in the lockfile), a different Python version (typeshed differs), or an environment the checker cannot see (run it through `uv run`, after `uv sync`).
