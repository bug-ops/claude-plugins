# Python — Live Tester Rules

Gradual mode applies unchanged: live testing runs the installed artifact. The type checker takes part in one place only — a typed library is also exercised by a typed consumer.

## Off-Limits Files

Read-only for the whole session: `*.py`, `*.pyi`, `*.ipynb`, `pyproject.toml`, `setup.py`, `setup.cfg`, every lockfile (`uv.lock`, `poetry.lock`, `pdm.lock`, `Pipfile.lock`, `pylock*.toml`, `requirements*.txt`), `.python-version`, type-checker and lint configs (`pyrightconfig.json`, `mypy.ini`, `ty.toml`, `pyrefly.toml`, `ruff.toml`), `tox.ini`, `noxfile.py`, framework settings and migrations, CI workflows.

## Project Discovery

1. `pyproject.toml` — `[project.scripts]` and `[project.gui-scripts]` (CLI entry points), `[project.entry-points]` (plugins), `[project.optional-dependencies]` (extras that switch features on), `requires-python`, `[build-system]`.
2. Workspace (`[tool.uv.workspace] members`, `uv workspace list`) — which members are applications (a script or a server entry) and which are libraries (driven through an application or a scratch consumer).
3. Framework from dependencies — FastAPI, Starlette, Litestar (ASGI under `uvicorn`, `hypercorn`, `granian`), Django (`manage.py`), Flask (WSGI under `gunicorn`), Typer, Click, or argparse CLIs, Celery, RQ, or arq workers, Streamlit or Gradio apps — decides the run commands and the production-like mode.
4. Env and test configs: `.env`, `.env.test`, `.env.example`, `.local/config/`, the settings class and its env prefix, `[tool.pytest]` or `pytest.ini`, `docker-compose*.yml` for backing services.
5. Runtime: the interpreter version (`.python-version`, `requires-python`, the CI matrix), and the free-threaded build when the project claims support — test on the interpreter the project ships for.

## Running the Project

Test the artifact users get: the installed package, never a module path that happens to work from the repository root. Every `uv run` carries `--no-sync` (or `--locked`), so a run never rewrites the lockfile.

```bash
uv sync --locked                                              # environment from the lockfile; fails instead of rewriting it
uv run --no-sync <script-name> <args>                         # CLI: a name from [project.scripts]
uv run --no-sync python -m <package> <args>
uv run --no-sync uvicorn <package>.main:app --port 8000       # ASGI server, no --reload
uv run --no-sync gunicorn -w 2 "<package>.wsgi:application"   # WSGI server, more than one worker
uv run --no-sync python manage.py check --deploy              # Django deployment checks
```

Other managers: the same commands behind `poetry run`, `pdm run`, `pipenv run`, `hatch run`, or the virtual environment's `bin/`.

- Published distributions: build the wheel and install it into a scratch environment — missing package data, a missing `py.typed`, and broken entry points show only there. Run from outside the repository root so the working tree cannot be imported by accident.

  ```bash
  uv build --out-dir .local/testing/dist
  uv venv --python <version> .local/testing/venv
  uv pip install --python .local/testing/venv .local/testing/dist/<name>-<version>-py3-none-any.whl
  .local/testing/venv/bin/<script-name> --help
  .local/testing/venv/bin/python -c "import <package>; print(<package>.__file__)"   # must point into the scratch environment
  ```

- Typed libraries (`py.typed`): write a short consumer script under `.local/testing/` that calls the public API, and type-check it with the project's checker pointed at the scratch interpreter (`--pythonpath` for pyright and basedpyright, `--python-executable` for mypy, `--python` for ty). Unresolved imports or `Unknown` types there mean the types did not ship.
- Running sources from the project environment (an editable install) is fine for quick probes, but a finding about packaging must reproduce against the wheel.
- Long-running servers and workers: start in the background, capture stdout and stderr to `.local/testing/debug/`, exercise with `curl` or a script, then stop the process. Development servers (`--reload`, `manage.py runserver`, `flask run`, debug mode) are for dev-only flows, never the sole check.
- HTTP APIs: the generated OpenAPI document (`/openapi.json` in FastAPI and Litestar) lists every route to cover; `schemathesis run http://localhost:8000/openapi.json` fuzzes them when the project has schemathesis.

## UI Flows (Playwright)

For web apps, drive the real browser. Prefer the project's own Playwright setup (`pytest-playwright`, existing page objects); for exploratory flows write a helper script under `.local/testing/`:

```python
from playwright.sync_api import sync_playwright

problems: list[str] = []
with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page()
    page.on("console", lambda msg: problems.append(msg.text) if msg.type in {"error", "warning"} else None)
    page.on("pageerror", lambda err: problems.append(f"pageerror: {err}"))
    page.on("requestfailed", lambda req: problems.append(f"requestfailed: {req.url}"))
    page.on("response", lambda res: problems.append(f"{res.status} {res.url}") if res.status >= 500 else None)

    page.goto("http://localhost:8000/")
    page.get_by_role("button", name="Sign in").click()
    page.screenshot(path=".local/testing/debug/sign-in.png", full_page=True)
    browser.close()
print("\n".join(problems))
```

Check every flow at a desktop and a mobile viewport, with in-app navigation and a hard reload of the same URL. `playwright codegen <url>` records a starting script for a new flow. Use test accounts from the project's seed or fixture files only.

## Debug Output

```bash
uv run --no-sync python -X dev -m <package> <args> 2>.local/testing/debug/session.log   # ResourceWarning, asyncio debug mode, faulthandler
PYTHONWARNINGS=default uv run --no-sync <script-name> <args>                             # deprecation warnings from every module
PYTHONFAULTHANDLER=1 uv run --no-sync <script-name> <args>                               # Python stack on a hard crash
```

Log-level switches (`LOG_LEVEL`, `--log-level` of uvicorn and gunicorn, `-v` flags, Django `LOGGING`) are project-specific — read the logging setup before guessing.

## Crash and Warning Signatures

Grep logs, stderr, and browser console output for:

- `Traceback (most recent call last):` — an unhandled exception that ends the process, or a traceback shown to a CLI user instead of a message, is at least P1
- `Fatal Python error:`, `Segmentation fault`, `MemoryError`, `RecursionError`, exit codes 139 (segfault) and 137 (killed, usually out of memory)
- Packaging breakage visible only in the installed wheel: `ModuleNotFoundError`, `ImportError`, `FileNotFoundError` for templates or data files, `importlib.metadata.PackageNotFoundError`, a script from `[project.scripts]` that is not on `PATH`
- Async defects: `RuntimeWarning: coroutine '...' was never awaited`, `Task exception was never retrieved`, `Task was destroyed but it is pending!`, `Unclosed client session`, `Executing <Task ...> took N seconds`
- `ResourceWarning: unclosed` files and sockets; `DeprecationWarning`, `PendingDeprecationWarning`, and `FutureWarning` — an API about to break
- `OSError: [Errno 98] Address already in use` (`Errno 48` on macOS), `ConnectionResetError`, `ConnectionRefusedError`, `TimeoutError`, `OSError: [Errno 24] Too many open files` (descriptor leak), `BrokenPipeError` from a CLI piped into `head`
- Servers: 500 responses, a traceback or settings dump in a response body (debug mode in a production run), `WORKER TIMEOUT` and worker restarts, a validation error of the project's own response model
- A server that stops answering while its process stays alive — suspect a blocked event loop, a deadlock, or an exhausted thread pool; `py-spy dump --pid <pid>` shows where every thread stands
- CLIs: exit code 0 on failure, a non-zero exit with no message, output on the wrong stream

## Resource Usage

Peak memory and wall time: `/usr/bin/time -l <cmd>` (macOS) or `/usr/bin/time -v <cmd>` (Linux). Long sessions: sample the server's RSS over time (`ps -o rss= -p <pid>`) — steady growth under a constant workload is a leak finding. CLIs: compare start-up time and `python -X importtime -m <package> --help` with the previous session.

## Cross-Interface Pairs

- CLI vs HTTP API vs the Python API (`import <package>`) over the same core
- Sync vs async entry points of the same library
- Installed wheel vs the source tree (package data, entry points, `py.typed`)
- Lowest vs highest Python version of the CI matrix: `uv run --isolated --python <version> ...`
- Default install vs each extra: a feature behind a missing extra fails with a clear message, never an `ImportError` traceback
- Production server (several workers) vs development server (debug flags, static files, in-process state that one worker hid)
- Linux vs macOS vs Windows when the project claims them (path separators, `spawn` vs `fork`)

## Dependency Moves (Unchanged HEAD)

`git log --since=<last-session-date> --oneline -- uv.lock` (or the project's lockfile) lists dependency moves; `git diff <old>..HEAD -- pyproject.toml` shows declared range changes. A project without a committed lockfile resolves anew on every install: record `uv pip freeze` in the session journal and diff it with the previous session.

## Benchmarks

Detect: a `tests/benchmarks/` directory, tests that take the `benchmark` fixture, `pytest-benchmark` or `pytest-codspeed` in the dev dependencies, or `asv.conf.json`.

```bash
uv run --no-sync pytest tests/benchmarks --benchmark-only --benchmark-json .local/testing/bench/ci-NNN.json
uv run --no-sync pytest-benchmark compare .local/testing/bench/ci-PREV.json .local/testing/bench/ci-NNN.json
```

Script-based suites: record their printed numbers in the journal and compare by hand.

## Environment Hygiene

Stale state gives false results: remove `dist/`, `build/`, `*.egg-info/`, `__pycache__/`, `.pytest_cache/`, and the scratch environments under `.local/testing/` before a comprehensive session. Recreate the environment only from the lockfile (`uv sync --locked`, `poetry sync`, `pdm sync --clean`, `pipenv sync --dev`); never run a command that resolves anew (`uv lock`, `uv add`, a plain `uv run` or `uv sync` after the manifest changed).
