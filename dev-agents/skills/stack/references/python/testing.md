# Python — Testing Rules

Applies to typed and gradual mode. Test code is annotated and type-checked like production code; in gradual mode the type-level tests need a checker, so state it in the handoff when none is installed.

## Tools

Use what the repo configures; for new setups default to pytest.

- Runner: `pytest` (the tests command in `toolchain.md`), or `unittest` where the suite uses it. Never introduce a second runner.
- Configuration: `[tool.pytest]` (pytest 9+; `[tool.pytest.ini_options]` before) with `strict = true` (strict markers, strict config, strict xfail), `filterwarnings = ["error"]`, and `addopts = ["--import-mode=importlib"]`.
- Coverage: `pytest --cov=<package> --cov-branch --cov-report=term-missing` (`pytest-cov` over `coverage`); thresholds in `[tool.coverage.report] fail_under`.
- Async: `pytest-asyncio` (`asyncio_mode = "auto"`, `asyncio_default_fixture_loop_scope = "function"`) or the `anyio` pytest plugin, whichever matches the project's async library; never both in auto mode.
- HTTP: `respx` or `pytest-httpx` for `httpx`, `responses` for `requests`, `aioresponses` for `aiohttp`, intercepting at the transport.
- Time: `time-machine` (`@time_machine.travel(..., tick=False)`); never real sleeps.
- Property tests: `hypothesis`.
- Parametric tests: `@pytest.mark.parametrize` with `pytest.param(..., id="...")`; `subtests` (pytest 9) for a loop of independent checks.
- Type-level tests: `assert_type` cases read by the project's type checker (see Type-Level Tests); `pytest-mypy-plugins` for mypy message-level cases.
- Parallel and order: `pytest-xdist` (`-n auto`), `pytest-randomly`; per-test deadline with `pytest-timeout`.
- Snapshots: `syrupy` or `inline-snapshot` where the repo uses them.
- Benchmarks: `pytest-benchmark` or `pytest-codspeed`; `pyperf` for standalone micro-benchmarks.

## Test Layout

Follow the repo's convention; the common ones:

- Separate tree: `tests/test_<module>.py` mirroring `src/<package>/<module>.py` — the default with a `src/` layout.
- Split by kind: `tests/unit/`, `tests/integration/`, `tests/e2e/`, selected by path or by a marker registered in the config (`markers = ["integration: needs external services"]`).
- Shared fixtures in `conftest.py` at the level that needs them; factories and fakes under `tests/` as plain modules.
- Tests import the installed package, never through a `sys.path` edit.

**Acceptance tests** (dedicated test files the developer never edits): `tests/test_<feature>.py`. Acceptance tests against a new function need signature stubs first: the function with its full annotations, its docstring, and the body `raise NotImplementedError`, so the type check and ruff pass and the test fails at the stub. Under basedpyright's `recommended` mode a stub also needs `del <parameters>` before the `raise` (`reportUnusedParameter`).

**Naming**: `test_<function>_<scenario>` — the function under test, then the behaviour (`test_divide_raises_on_division_by_zero`).

```python
# src/shop/calculator.py
def add(a: int, b: int) -> int:
    return a + b


def divide(a: int, b: int) -> float:
    if b == 0:
        msg = "division by zero"
        raise ZeroDivisionError(msg)
    return a / b
```

```python
# tests/test_calculator.py
import pytest

from shop.calculator import add, divide


def test_add_adds_positive_numbers() -> None:
    assert add(2, 3) == 5


def test_divide_raises_on_division_by_zero() -> None:
    with pytest.raises(ZeroDivisionError, match="division by zero"):
        divide(10, 0)
```

Parametric cases carry ids, and a boolean case parameter is keyword-only:

```python
@pytest.mark.parametrize(
    ("raw", "valid"),
    [
        pytest.param("a@example.com", True, id="plain"),
        pytest.param("no-at-sign", False, id="missing-at"),
        pytest.param("a@" + "x" * 254, False, id="too-long"),
    ],
)
def test_email_validation(raw: str, *, valid: bool) -> None:
    if valid:
        assert Email(raw).value == raw
    else:
        with pytest.raises(InvalidEmailError):
            Email(raw)
```

## Type-Guaranteed Inputs

Under the strict type check these are excluded at internal call sites, so they get no runtime test: `None` for a non-optional parameter, a wrong type, a string outside a `Literal` or `Enum`, a missing required argument, a plain `str` where a `NewType` or a value object is required. A test that passes such a value behind `cast`, `Any`, or a suppression comment to see the function raise tests the suppression.

- Test a value object or schema once, at its constructor (`Email(...)`, the pydantic model); functions taking the result do not re-test invalid values.
- A `match` over a closed union that ends in `assert_never` is exhaustive: one test per distinct behaviour, not per member.
- No tests for dataclass field assignment, generated `__eq__`/`__repr__`, or properties that return a field.
- Annotations are not enforced at runtime, so trust boundaries keep their runtime tests: `json.loads`, request bodies, environment variables, `argv`, files, database rows, values from an untyped dependency, and the public API of a published library (callers may not run a type checker). Test the schema or guard there with every invalid class.
- Weaker settings shrink the exemption: gradual mode has none for unchecked modules, and a module excluded from the checker or full of `Any` has none either.
- A guarantee that rests on code not type-checking gets a type-level test, not runtime tests for the excluded values.

## Integration Tests

```python
# tests/integration/test_user_workflow.py
from collections.abc import AsyncIterator

import pytest

from shop.app import App, create_app
from tests.helpers import test_config


@pytest.fixture
async def app() -> AsyncIterator[App]:
    app = await create_app(test_config())
    yield app
    await app.close()


async def test_create_then_fetch_user(app: App) -> None:
    user_id = await app.create_user("test@example.com")
    user = await app.get_user(user_id)
    assert user.email.value == "test@example.com"
```

Real databases and brokers come from Testcontainers (`testcontainers`) or a compose file started by a session fixture, never from a developer's machine state. Files go to `tmp_path`; environment and attributes are changed with `monkeypatch`, which restores them.

## Async Tests

- `async def test_...` under the configured plugin; a coroutine that is never awaited is a `RuntimeWarning`, and `filterwarnings = ["error"]` turns it into a failure.
- Expected failure: `with pytest.raises(UserNotFoundError): await get_email(repo, user_id)`; a group raised by a `TaskGroup` is matched with `pytest.RaisesGroup`.
- Every wait has a deadline (`async with asyncio.timeout(...)`, `pytest-timeout`), so a hang fails instead of stalling CI.

Frozen time instead of real sleeps:

```python
import datetime as dt

import time_machine


@time_machine.travel(dt.datetime(2026, 1, 1, tzinfo=dt.UTC), tick=False)
def test_session_expires_after_30_minutes() -> None:
    session = create_session()
    with time_machine.travel(dt.datetime(2026, 1, 1, 0, 30, tzinfo=dt.UTC), tick=False):
        assert session.is_expired()
```

## Test Doubles — Fakes over Mocks

Inject dependencies through a `Protocol` and pass an in-memory fake. Reserve `unittest.mock.patch` for third-party boundaries that cannot be injected; never patch your own modules to reach a branch.

```python
class UserRepository(Protocol):
    async def find_user(self, user_id: UserId) -> User | None: ...


@dataclass
class InMemoryUserRepository:
    users: dict[UserId, User] = field(default_factory=dict[UserId, User])

    async def find_user(self, user_id: UserId) -> User | None:
        return self.users.get(user_id)


def make_user(user_id: str = "u-1", email: str = "test@example.com") -> User:
    return User(id=UserId(user_id), email=Email(email))


async def test_get_email_returns_the_stored_address() -> None:
    user = make_user()
    repo: UserRepository = InMemoryUserRepository({user.id: user})
    assert await get_email(repo, user.id) == user.email
```

- The annotation `repo: UserRepository` makes the checker verify that the fake still satisfies the protocol.
- Where a mock is unavoidable, bind it to the real interface: `create_autospec(Client, spec_set=True, instance=True)` or `patch(..., autospec=True)`. A bare `Mock()` accepts any attribute and any call, and is typed `Any`.
- Build test data with typed factories (`make_user(...)`); no `cast` and no `Any` to satisfy a parameter.

HTTP at the transport boundary with respx:

```python
import httpx
import respx


@respx.mock(assert_all_called=True)
async def test_fetches_user(respx_mock: respx.MockRouter) -> None:
    respx_mock.get("https://api.example.com/users/1").mock(
        return_value=httpx.Response(200, json={"id": "1", "email": "test@example.com"}),
    )
    async with httpx.AsyncClient() as client:
        response = await client.get("https://api.example.com/users/1")
    assert response.json()["email"] == "test@example.com"
```

An unmocked request raises, so an accidental real request is a failure.

## Property-Based Tests

```python
from hypothesis import given
from hypothesis import strategies as st


@given(st.integers(), st.integers())
def test_add_is_commutative(a: int, b: int) -> None:
    assert add(a, b) == add(b, a)


@given(st.text())
def test_email_raises_only_its_own_error(raw: str) -> None:
    with contextlib.suppress(InvalidEmailError):
        Email(raw)
```

A failing run prints the shrunk counterexample and stores it in `.hypothesis/`; pin it as an `@example(...)` on the test, which is the regression test. With `CI` set, Hypothesis selects its `ci` profile (derandomized, no deadline).

## Type-Level Tests

For generic functions, overloads, `Protocol`s, and value objects of a library, in a module the type checker reads and pytest does not collect (`tests/typing/check_<module>.py`):

```python
from typing import assert_type

from shop.domain import Email, UserId
from shop.users import UserRepository, get_email


async def check_get_email(repo: UserRepository) -> None:
    assert_type(await get_email(repo, UserId("u-1")), Email)
    await get_email(repo, "u-1")  # pyright: ignore[reportArgumentType]
```

- `assert_type` fails the type check when the inferred type differs.
- A negative case is one call that must not type-check, with one suppression comment in the project checker's own syntax; the unused-suppression rule of the [Lint Baseline](init.md#lint-baseline) fails the check when the call starts to type-check. It is the one place a suppression needs no further reason.
- The directory is inside the checker's `include`; the type check from `toolchain.md` runs it.

## End-to-End Tests

- CLI: run the installed entry point in a subprocess (`subprocess.run([sys.executable, "-m", "<package>", ...], check=False, capture_output=True, text=True, timeout=30)`) and assert on exit code, stdout, and stderr; Click and Typer expose `CliRunner` for in-process runs.
- HTTP service: the framework's test client (`httpx.ASGITransport`, Starlette/FastAPI `TestClient`, Django's client) for in-process calls; a real server process and `httpx` for the deployment shape.
- Browser flows: `pytest-playwright` with role-based locators and web-first assertions; never `time.sleep`.
- Each test sets up its own state; no ordering between tests (`pytest-randomly` proves it).

## Benchmarks

```python
# tests/benchmarks/test_parse_bench.py
from pytest_benchmark.fixture import BenchmarkFixture


def test_parse_large_document(benchmark: BenchmarkFixture) -> None:
    result = benchmark(parse, LARGE_DOCUMENT)
    assert result.items
```

## DRY in Tests

- Shared setup → fixtures in `conftest.py`; shared HTTP routes → one fixture module
- One fake per protocol, one factory per domain type
- Repeated arrange code across files → a fixture, with the narrowest scope that works

## Redundancy Audit Commands

| Step | Command |
|------|---------|
| Enumerate the suite | `<run> pytest --collect-only -q` |
| Unit-test sweep scope | the touched module's `tests/test_<module>.py` plus tests that import it (`rg -l "from <package>.<module> import\|import <package>.<module>" tests`) |
| Coverage diff | `<run> pytest --cov=<package> --cov-branch --cov-report=json:coverage.json` twice, the second time with `--deselect <node id>` for the suspected test; compare `totals.percent_covered` and the file's `missing_lines` |
| Per-test timing | `<run> pytest --durations=20 --durations-min=0.1` |
| Slow-test quarantine | a registered marker (`@pytest.mark.slow`) deselected in the default run (`-m "not slow"`) and selected in the nightly job, not `skip` |

Python forms of the redundancy types: type-guaranteed tests feed `None`, a `cast`, or an off-`Literal` string to an internal function, or re-check a value object's invalid values in its consumers; placeholders are `def test_works(): pass`, `assert True`, a test without an assertion; stdlib tests assert `dict`, `json`, or `dataclasses` behaviour; mock self-tests assert `mock.return_value` came back; parametric duplicates collapse into `parametrize`. Oversized snapshots (a whole response where two fields matter) count as oversized fixtures.

Report example:

```
tests/test_parser.py
  L88 — `test_parse_returns_none_for_empty_input` [exact duplicate]
    Duplicate of `test_parse_returns_none_for_blank_string` (L74), same input "" and same assertion.
    Recommendation: drop; keep the blank-string test (clearer name).

  L120..L170 — `test_parse_int_1` … `test_parse_int_max` [parametric duplicate]
    Six tests differing only in input values.
    Recommendation: collapse into one `parametrize` table with ids.

tests/integration/test_user.py
  L40 — `test_create_then_fetch_user` [subset duplicate]
    Subset of `test_full_user_workflow` (L95), which asserts create→fetch→update→delete.
    Recommendation: drop.
```

## Mutation Testing

Run on the changed modules only; a mutation score shows whether the tests detect faults, which coverage does not. Needs `mutmut` 3 in the project environment. Run it only when `<run> mutmut --version` succeeds (`uv run --no-sync mutmut --version` with uv); otherwise report mutation testing as unavailable and never install packages or edit manifests.

```bash
<run> mutmut run "shop.users*" "shop.domain*"     # mutant-name globs: the changed modules, dotted
<run> mutmut results                               # surviving, untested, and timed-out mutants
<run> mutmut show <mutant-name>                    # the diff of one mutant
```

- Targets are globs over mutant names (`<package>.<module>.<function>__mutmut_<n>`); map each changed file to its dotted module path.
- Results are cached under `mutants/`, and a later run re-tests only functions whose source or covering tests changed.
- mutmut 3 mutates code inside functions only; its configuration is `[tool.mutmut]` (`source_paths`, `only_mutate`, `do_not_mutate`).
- Report each surviving mutant in changed code as a finding (file, line, the mutation, the assertion that is missing). Keep `mutants/` out of the commit.

## Anti-patterns

- `@pytest.mark.skip` / `xfail` without a linked issue; `xfail` that is not strict
- A test without an assertion, or with `assert True`
- Real `time.sleep` or wall-clock reads instead of frozen time and deadlines
- `patch` of the project's own modules instead of injecting a fake; a bare `Mock()` without a spec
- Real network calls in unit or integration tests
- A call-count assertion (`assert_called_once`) as the only assertion when an outcome can be checked
- `cast`, `Any`, or a suppression comment to build test data instead of typed factories
- Runtime tests that push a value the parameter type excludes into an internal function to see it raise
- One test per union member when the members share a branch
- `pytest.raises(Exception)` or a `match` that fits any message
- Whole-object snapshots updated without reading the diff
- Tests that depend on module-level state, on execution order, or on a fixture with a wider scope than it needs
- Unannotated test functions and fixtures: the checker then skips their bodies
- Copy-pasted setup across test files instead of `conftest.py` fixtures
