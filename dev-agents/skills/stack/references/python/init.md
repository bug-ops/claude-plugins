# Python — Project Init Facts

Applied by the `init-project` skill after `scaffold.sh` runs. Use it to review what the script generated.

## What the Scaffold Detects

- **Marker**: `pyproject.toml`, `setup.py`, `setup.cfg`, `requirements.txt`, or `Pipfile` at the root; otherwise a `pyproject.toml` one level down (`backend/`, `python/`).
- **Mode**: typed when a checker is configured, tested in this order — `[tool.basedpyright]`; `pyrightconfig.json` or `[tool.pyright]` (basedpyright when `pyproject.toml` names it); `mypy.ini` or `[tool.mypy]`; `ty.toml` or `[tool.ty]`; `pyrefly.toml` or `[tool.pyrefly]`. Otherwise gradual mode: the verify skill gets the touched-files type check instead of a gate.
- **Package manager**: the lockfile (`uv.lock` → uv, `poetry.lock` → Poetry, `pdm.lock` → PDM, `Pipfile.lock` or `Pipfile` → Pipenv); else a tool table (`[tool.hatch.envs]` → Hatch, `[tool.uv]`, `[tool.poetry]`, `[tool.pdm]`); else pip with a `.venv`.
- **Units**: with `[tool.uv.workspace]`, every `members` entry that has a `pyproject.toml` (simple globs such as `packages/*` are expanded), plus the root when it has a `[project]` table. Without a workspace, the single distribution. Names come from `[project] name` (or the legacy `[tool.poetry] name`), else the directory.
- **Not detected**: workspace `exclude` globs, members behind `**` globs deeper than one level, Poetry, PDM, and Hatch monorepo layouts, mypy configured in `setup.cfg` or `tox.ini`, a checker that only CI configures — fix them by hand.

## Verify Skill Review

- **Install**: the locked install for the detected manager (`uv sync --locked`, with `--all-packages` in a workspace; `poetry sync`; `pdm sync --clean`; `pipenv sync --dev`; pip into `.venv`). Add the extras and dependency groups CI installs (`--all-extras`, `--group <name>`). A `rust,python` project built with maturin gets its extension built by `uv sync` or `maturin develop`.
- **Type check**: the configured checker through the runner, with no path arguments. The step is part of the skill's "Before a commit" list, and Claude Code runs that skill before each commit, so the type gate holds without an extra hook. Fix it when the project wraps the checker in a task (`just typecheck`, `nox -s typecheck`), or when two checkers are configured (keep the one CI gates on). In gradual mode the scaffold writes the touched-files form; replace it once a checker is configured ([Lint Baseline](#lint-baseline)).
- **Lint and Test**: `ruff check` and `ruff format --check` when ruff is configured; `pytest` when a `tests/` directory or a pytest configuration exists. Replace them with the task runner's targets and add the flags CI uses (markers, `-n auto`, a coverage threshold).
- **Build**: present only when `[build-system]` exists.
- **Run**: one command per `[project.scripts]` entry (`uv run --package <member> <script>` for a workspace member); else `python manage.py check` for Django; else `python -m <package>` when a `__main__.py` exists. Fix the list when:
  - the project is a web service: start the server the way production does (`uvicorn <package>.main:app`, `gunicorn`) on a test port, and drive it with `curl` or the end-to-end suite;
  - the project is a library: verification goes through the test suite plus a consumer smoke test of the built wheel ([live-tester.md](live-tester.md));
  - the entry point needs an extra, env vars, or a backing service from `docker-compose`.
- **Env**: copy `.env.example` to `.env` with test values; never commit real secrets.

## Rule Templates

- `branching.md` pre-PR block: the task-runner targets that CI runs; fall back to the full check suite from `toolchain.md` (format check, lint, type check, tests, build), with the extras and env vars of the CI workflow.
- `continuous-improvement.md` Test Configuration: the run command through the runner with `--no-sync`; debug output via `python -X dev`, `PYTHONWARNINGS=default`, and the project's log-level switch.
- Interfaces and critical paths usually map to console scripts, HTTP route handlers, schema validation at API boundaries, task-queue consumers, and database migrations (Alembic, Django).

## .gitignore

The scaffold adds `.local/` and `.claude/agent-memory-local/` only. Confirm the project also ignores `.venv/`, `__pycache__/`, `*.py[cod]`, build output (`dist/`, `build/`, `*.egg-info/`), tool caches (`.pytest_cache/`, `.ruff_cache/`, `.mypy_cache/`, `.hypothesis/`), coverage data (`.coverage`, `htmlcov/`), and `.env` files other than `.env.example`. The lockfile and `.python-version` are committed.

## Lint Baseline

The single type-check and lint baseline of the Python profile; `toolchain.md`, `architect.md`, `testing.md`, `arch-inspect.md`, and `security-audit.md` link here instead of restating it. `init-project` audits a project against it and reports gaps; it never edits manifests or lint configs. The scaffolded `verify` skill runs the configured checker as its Type check step and ruff as its Lint step, and Claude Code runs that skill before each commit (2.1.286+), so the baseline gates commits without an extra hook.

One type checker is the gate. Audit against the block of the checker the project configures; a project in gradual mode has no gate at all, which is the first gap to list.

```toml
# pyproject.toml — basedpyright
[tool.basedpyright]
typeCheckingMode = "recommended"   # the default: every rule on, warnings fail, `# type: ignore` not honoured

[[tool.basedpyright.executionEnvironments]]   # optional: tests may discard call results
root = "tests"
extraPaths = ["src"]
reportUnusedCallResult = "none"

[[tool.basedpyright.executionEnvironments]]
root = "."
```

```toml
# pyproject.toml — pyright
[tool.pyright]
typeCheckingMode = "strict"
enableTypeIgnoreComments = false
reportUnnecessaryTypeIgnoreComment = "error"
reportImplicitOverride = "error"
reportPropertyTypeMismatch = "error"
reportImportCycles = "error"
```

```toml
# pyproject.toml — mypy
[tool.mypy]
strict = true
warn_unreachable = true
warn_unused_configs = true
enable_error_code = [
  "ignore-without-code", "redundant-expr", "truthy-bool", "truthy-iterable", "possibly-undefined",
  "explicit-override", "exhaustive-match", "unused-awaitable", "mutable-override", "unimported-reveal",
  "deprecated",
]
```

```toml
# pyproject.toml — ty
[tool.ty.rules]
all = "error"

[tool.ty.analysis]
respect-type-ignore-comments = false
```

```toml
# pyproject.toml — pyrefly
[tool.pyrefly]
preset = "strict"
min-severity = "warn"
enabled-ignores = ["pyrefly"]
```

```toml
# pyproject.toml — ruff
[tool.ruff.lint]
select = [
  "E", "W", "F", "I", "N", "UP", "B", "A", "C4", "SIM", "RET", "PIE", "PTH", "PL", "PERF", "FURB", "RUF",
  "ANN", "TC", "PYI", "FBT", "SLF", "ARG",
  "S", "BLE", "TRY", "EM", "ASYNC", "DTZ", "T20", "LOG", "G", "PGH", "ERA", "TID", "PT",
]

[tool.ruff.lint.per-file-ignores]
"tests/**" = ["S101", "PLR2004", "SLF001"]

[tool.ruff.lint.flake8-tidy-imports.banned-api]
"os.system".msg = "runs a shell; use subprocess.run with an argument list"
"datetime.datetime.utcnow".msg = "returns a naive datetime; use datetime.now(tz=UTC)"
```

```toml
# pyproject.toml — pytest 9
[tool.pytest]
strict = true
addopts = ["--import-mode=importlib"]
filterwarnings = ["error"]
```

- **One gate**: exactly one checker block. `[tool.pyright]` next to `[tool.basedpyright]` is a configuration error, and a second gating checker needs a second set of suppression comments, since checkers ignore each other's.
- **basedpyright**: legacy code that cannot pass yet goes into the baseline file (`basedpyright --writebaseline`), never into a lower mode. Only `# pyright: ignore[rule]` suppresses.
- **pyright**: `strict` leaves the four listed rules off; `enableTypeIgnoreComments = false` makes `# pyright: ignore[rule]` the only suppression.
- **mypy**: `strict` includes neither `warn_unreachable` nor the listed error codes; `ignore-without-code` bans the bare `# type: ignore`, and `warn_unused_ignores` (part of `strict`) reports stale ones. `disallow_any_explicit = true` is the optional step that bans explicit `Any` outright. mypy has no language server ([toolchain.md](toolchain.md#language-server)).
- **ty**: `all = "error"` raises every rule to an error; `respect-type-ignore-comments = false` leaves `# ty: ignore[rule]` as the only suppression.
- **pyrefly**: without a configuration it runs the weak `basic` preset, so the block is required. `min-severity = "warn"` makes warnings count; `enabled-ignores = ["pyrefly"]` leaves `# pyrefly: ignore[kind]` as the only suppression.
- **Floor**: ruff and ty read the Python floor from `requires-python`. pyright, basedpyright, mypy, and pyrefly default to the interpreter that runs them: set `pythonVersion`, `python_version`, or `python-version` to the floor, so that newer syntax and APIs fail the check.
- **Scope**: the checker covers `src` and `tests`; no source directory in `exclude`, no file-level directive or per-module override that lowers checking. A legacy override names a linked issue, and new modules never join it.
- **Pinned tools**: the checker and ruff are dev dependencies (`[dependency-groups]`), locked with everything else and run through `<run>`, never through `uvx` or a global install.
- **Ruff**: an explicit `select`; ruff's default rule set changes between releases. `ANN` requires annotations (`ANN401` flags `Any`), `TC` keeps type-only imports out of the runtime, `PGH003` and `PGH004` ban blanket suppressions, `RUF100` reports unused `# noqa`. Tests relax `S101`, `PLR2004`, and `SLF001` only. Each `banned-api` message carries the reason and the replacement. The `D` rules join when the project documents a docstring convention.
- **pytest**: `strict = true` turns on strict markers, strict configuration, and strict `xfail`; `filterwarnings = ["error"]` makes a new deprecation a failure. pytest 8 keeps the same settings under `[tool.pytest.ini_options]` (`addopts = "--strict-markers --strict-config"`, `xfail_strict = true`).
- **Typed distribution**: a published library ships `py.typed` and reports full completeness in `pyright --verifytypes`.
- **CI**: the type check is a required job of the workflow, never `continue-on-error` ([cicd.md](cicd.md)).

Audit every item against the project and list each gap as an unchecked item.
