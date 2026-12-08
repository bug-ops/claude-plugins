# Python — Developer Rules

## Code Quality Requirements

**Every public function**: clear single responsibility, annotated parameters and return type, docstring, at least one test.

**Types first**:
- Annotate every function you write or touch: each parameter and the return type (`-> None` included), plus class attributes and module constants whose type a literal does not make obvious. No bare generics: `list[str]`, `dict[str, int]`, never `list` or `dict`.
- Model domain values with `NewType` ids or `@final` frozen dataclasses validated in `__post_init__` (see `architect.md`), not bare `str`/`int`.
- Model alternatives as a union of frozen dataclasses, an `Enum`, or a `Literal` union; `match` exhaustively and end with `case _: assert_never(value)`.
- Immutable by default: `@dataclass(frozen=True, slots=True)`, `tuple` and `frozenset` fields, `Sequence`/`Mapping` parameters; mutate only where needed.
- `object` at trust boundaries (`json.loads`, request bodies, environment variables, files, database rows), narrowed by the schema library the project already uses (pydantic, msgspec, attrs with cattrs) or a `TypeIs` guard. Never `Any`; never `cast` to assert an unvalidated shape.
- `X | None` is handled with an `is None` branch. `assert x is not None` narrows only a documented internal invariant: assertions disappear under `python -O`.
- Dependencies you inject are `Protocol`s; an overriding method carries `@override` (Python 3.12+, `typing_extensions` below).
- `TypedDict` only for data that stays a dictionary; `dict[str, Any]` never crosses a function boundary.

**Error handling**:
- Raise specific exception classes derived from the package's base error; never bare `Exception`, never a string code.
- Preserve causes: `raise ConfigError(msg) from exc`. `from None` only to hide a deliberate implementation detail.
- Catch the narrowest class. No bare `except:`; `except Exception` only at a process or request boundary that logs the traceback or re-raises.
- `asyncio.CancelledError`, `KeyboardInterrupt`, and `SystemExit` are `BaseException`: catch them only to clean up, then re-raise.
- Resources go through `with` / `async with`; other cleanup goes in `finally`.
- Expected outcomes are part of the return type (`User | None`, a result union) or documented exception classes, following the package's failure model.

**Async rules**:
- Never block the event loop: no `time.sleep`, `requests`, synchronous file or database I/O, or CPU-heavy work inside `async def`; use the async client, `asyncio.to_thread`, or an executor.
- Every coroutine is awaited and every task has an owner: `asyncio.TaskGroup` for structured concurrency. A bare `asyncio.create_task` result is kept in a collection until it finishes, because the event loop holds tasks by weak reference.
- Bound concurrency for collections: a `Semaphore` around each task of a `TaskGroup`, not `gather(*[...])` over user-sized input.
- `gather(..., return_exceptions=True)` when one failure must not abort the rest; plain `gather` leaves the siblings running after the first exception.
- Every network and I/O call has a deadline (`async with asyncio.timeout(seconds)`, the client's timeout options).

## DRY Extraction Targets

- Same logic in 2+ places → shared function or module
- Same exception class in 2+ modules → the package's `errors` module
- Same test setup repeated → a fixture in `conftest.py` or a factory under `tests/`
- Same validation/parsing pattern → one schema or value-object constructor

## Incremental Verification

The language server reports type diagnostics after each edit ([toolchain.md](toolchain.md#language-server)): fix them before the next edit. After each function, class, or module run the type check from `toolchain.md` (in gradual mode: on the files you touched) and the affected test file with `<run> pytest <file> -q` (or the configured runner).

## Never Weaken Checks — Python Forms

- Do not `@pytest.mark.skip`, `xfail`, delete, or loosen a failing test
- Do not add `# type: ignore`, `# pyright: ignore`, `# noqa`, `Any`, or `cast` to silence an error
- Do not loosen the type-checker configuration (mode, a rule's level, `exclude`, per-module overrides such as `ignore_errors` or `disallow_untyped_defs = false`) or the ruff configuration (`ignore`, `per-file-ignores`)
- Do not swallow errors with `except: pass` or `contextlib.suppress(Exception)`
- Do not lower a coverage threshold or update snapshots to make a failing test pass without confirming the new output is correct

## Dependencies Added

In the handoff list name, version, dependency kind (`dependencies` / an extra in `optional-dependencies` / a dependency group), whether it ships types (`py.typed`) or needs a stub package, and reason. Use the project's package manager; the lockfile change goes in the same commit.

A package or standard-library API that provides cryptography (TLS, key exchange, signatures, encryption, tokens) is added or bumped only with the checks in [toolchain.md](toolchain.md#post-quantum-cryptography) passing. A gap you cannot close goes into the handoff as a `PQC gap` with a `security` Follow-up.

## Anti-patterns

- `Any`, `cast`, and `# type: ignore` without a comment proving the shape
- An unannotated `def`; bare `list`/`dict`; `dict[str, Any]` passed between functions
- Mutable default arguments (`def f(items=[])`) and shared module-level state
- `from module import *`; a function-level import that hides an import cycle
- `isinstance` ladders where a closed union and `match` would be checked for exhaustiveness
- Optional booleans as mode switches where an `Enum` or `Literal` union documents intent
- A coroutine called without `await`; `asyncio.create_task` whose result is dropped
- Unbounded `gather` over user-sized input
- `assert` validating external input
- `print` left in library or production code instead of the project's logger
- Naive `datetime.now()` / `datetime.utcnow()`; `open()` without `encoding`
- New code on a classical-only crypto package (`python-jose`, `ecdsa`, `rsa`, `PyNaCl`), or a `set_ecdh_curve` / `set_groups` call that drops the hybrid group
