# Python — Architecture Inspection Rules

Language checklist for the `arch-inspect` protocol. Section numbers match the protocol's focus areas. Gradual mode: there is no type gate, so run the gradual-mode type check from `toolchain.md` over the whole source tree for evidence, and report "no type checker configured" as a `type-system` finding for libraries and services.

## Evidence Commands

Read-only still allows running the toolchain: type checks, linters, and analyzers give evidence without touching tracked files. Prefer the project's task runner; run tools through `<run>` (with uv: `uv run --no-sync`, and `--frozen` on `uv tree`). Run these before reading by hand:

| Evidence | Command |
|----------|---------|
| Effective checker configuration | `<run> pyright --verbose` (basedpyright too), `<run> mypy -v`, `<run> ty check -v`, `<run> pyrefly dump-config`; lint: `<run> ruff check --show-settings` |
| Type errors | toolchain.md **Type check** |
| Type completeness of the public API | toolchain.md **Public API breakage** (`pyright --verifytypes <package> --ignoreexternal`) |
| Lint findings, and what the baseline rule sets would add | toolchain.md **Lint**; `<run> ruff check --extend-select ANN,B,BLE,S,ASYNC,TC,PGH,FBT,TRY --statistics --exit-zero` |
| Unused, missing, transitive dependencies | toolchain.md **Unused, missing, transitive dependencies** (`deptry`) |
| Import contracts and cycles | `<run> lint-imports` with the repo's contracts; `<run> pylint --disable=all --enable=cyclic-import <package>` (when pylint is available) |
| Complexity | `<run> ruff check --select C901,PLR0911,PLR0912,PLR0913,PLR0915 --statistics --exit-zero` |
| Copy-paste duplication | `<run> pylint --disable=all --enable=duplicate-code <package>` (when available) |
| Dead code | `<run> ruff check --select F401,F841,ERA001 --statistics --exit-zero`; `<run> vulture <package>` (when available) |
| Published package shape | toolchain.md **Package check** |
| Public API diff against the last release | toolchain.md **Public API breakage** (`griffe check`) |

Without import-linter contracts, pylint with one check enabled is the zero-config option; do not create config files in the repository to run an audit.

## Every-Cycle Specifics

- **Modern APIs** — there is no knowledge skill; the source is the language and typing features allowed by the version policy ([Typing Features by Version](toolchain.md#typing-features-by-version)): `X | None`, built-in generics, `match` with `assert_never`, `Self`, `StrEnum`, `asyncio.TaskGroup` and `asyncio.timeout`, type parameter syntax, `@override`, `TypeIs`, `ReadOnly`, `warnings.deprecated`, `itertools.batched`, `tomllib`. Cite the API and file/line.
- **Version policy** — the floor is `requires-python`; the checker's `pythonVersion` and ruff's `target-version` follow it, and the CI matrix covers the floor and the newest release. A floor on an end-of-life Python is a finding; raising it for a published distribution is a breaking change.

## 1. Type Safety

- **`Any` and its leaks** — explicit `Any`, unannotated functions (implicit `Any` in and out), `json.loads`, `response.json()`, and `yaml.safe_load` results, untyped dependencies, bare `dict`/`list`/`Callable`, `**kwargs: Any`. Evidence: the checker's unknown-type and `Any` rules (`reportUnknown*`, `reportAny`, `reportExplicitAny`; mypy `no-any-return`, `no-untyped-def`, `--disallow-any-expr`), ruff `ANN401`, and the `--verifytypes` completeness score.
- **Unchecked code** — directories outside the checker's `include` or inside its `exclude`, per-module overrides (`ignore_errors`, `disallow_untyped_defs = false`), file-level directives (`# pyright: basic`, `# mypy: ignore-errors`), a baseline file that grows, tests left unchecked. Report each with its size; the checker says nothing about what it does not read.
- **Unvalidated casts** — `cast` on external data and checker suppressions. External data (HTTP bodies, env vars, files, queue messages, database rows) is parsed by a schema (pydantic, msgspec, attrs with cattrs, or the project's choice) into a typed value. Each remaining escape hatch carries a comment proving the shape; absence is P1.
- **Boolean blindness** — `render(True, False)` → keyword-only parameters with a `Literal` or `Enum`: `render(mode="preview", wrap="none")`. Lint evidence: ruff `FBT`.
- **Primitive-typed domains** — bare `str`/`int` ids. Use a distinct type created only by a validating constructor:

```python
UserId = NewType("UserId", str)

_USER_ID = re.compile(r"usr_[a-z0-9]{12}")


def parse_user_id(raw: str) -> UserId:
    if _USER_ID.fullmatch(raw) is None:
        raise InvalidIdError(raw)
    return UserId(raw)
```

- **Stringly-typed records** — `dict[str, Any]` or `dict[str, object]` passed between layers, string constants compared with `==` → frozen dataclasses inside the boundary, `TypedDict` only for the wire shape, `Literal` or `StrEnum` for closed sets.
- **Ambiguous absence** — `field: T | None = None` where "not provided" and "explicitly null" mean different things (partial updates) → a sentinel value or separate types; `None` returned for the same failure another path raises for.
- **Optional-field bags instead of unions** — a dataclass with `loading: bool`, `data: T | None`, `error: Exception | None` allows states that cannot exist. Model states as a union of frozen dataclasses and `match` exhaustively with `assert_never`.
- **Post-construction validation** — `is_valid()`/`validate()` on an already-built object → parse at the boundary; invariants in `__post_init__` or a classmethod factory; frozen models.
- **Publicly mutable fields** — mutable dataclasses and exposed `list`/`dict` attributes → `frozen=True, slots=True`, `tuple`/`frozenset` fields, `Sequence`/`Mapping` in public signatures, `Final` constants.
- **Typestate** — repeated `if not self._connected: raise` checks → one class per state with transition methods that return the next state.
- **Dynamic access** — `getattr`/`setattr` with computed names, module or class `__getattr__`, monkeypatching, `globals()` lookups, metaclasses: each one hides a call path from the checker. `hasattr` duck-typing → a `Protocol`.

## 2. Modularity

- **Package boundaries** — imports of another package's private modules or names (`pkg._internal`, `_name`; ruff `SLF001`). A workspace member importing a package it does not declare works only because the environment is shared (`deptry` reports it as a transitive dependency).
- **Dependency direction** — domain modules importing the web framework, the ORM, or an HTTP client. Enforce with import-linter contracts (`layers`, `forbidden`), tach, or ruff `banned-api`.
- **Overly broad exports** — a module without `__all__` exports every name it imports; `from x import *` (ruff `F403`); no underscore discipline. Nothing in Python is private by enforcement: the convention and `__all__` are the boundary, so their absence makes everything public.
- **Import cycles** — every reported cycle is a finding. At runtime it surfaces as `ImportError: cannot import name ... from partially initialized module`, depending on import order. Function-level imports and `if TYPE_CHECKING:` blocks that exist only to break a cycle mark where it is.
- **`__init__.py` hubs** — a package `__init__` that imports every submodule pulls heavy and side-effectful modules into every import, slows start-up, and creates cycles. The top-level `__init__` that re-exports the distribution's deliberate public API is fine.
- **Workspace manifests** — the same dependency under diverging constraints across members; members referenced by path instead of `{ workspace = true }`; runtime imports of packages that live only in a dependency group; a library with exact pins or upper caps in `[project].dependencies`; optional features not behind extras.
- **Cohesion** — a `utils`/`common`/`helpers` module that everything imports and that mixes unrelated helpers is a split candidate.
- **Layout** — a flat layout whose tests import the working tree instead of the installed package; `sys.path` manipulation in scripts and tests.

## 3. Testability

- **Import-time side effects** — `engine = create_engine(os.environ["DATABASE_URL"])`, `client = httpx.Client()`, or `settings = Settings()` at module scope connects or reads the environment on import and forces every test to patch the module. Export a factory and inject the instance.
- **Concrete I/O** — business logic calling `requests`, `open`, or an SDK client directly → accept a `Protocol` parameter; mock HTTP at the transport (respx, `httpx.MockTransport`) only for integration tests.
- **Ambient dependencies** — `datetime.now()`, `time.time()`, `random`, `uuid.uuid4()`, `os.environ` read inside logic → inject a clock, an id source, a settings object. time-machine is a fallback, not a design.
- **Patching as a design smell** — heavy `mock.patch("pkg.module.name")` of the project's own modules means dependencies are hidden imports instead of parameters, and every patch string breaks on a move.
- **Global mutable state** — module-level caches, singletons, class attributes, and `lru_cache` on functions that read configuration leak between tests: pytest runs the whole suite in one process.
- **Untyped tests** — tests excluded from the type check let fakes and fixtures drift from the protocols they stand in for.
- **Test code in published artifacts** — a `tests` package inside the wheel (`check-wheel-contents`), test helpers imported from `src`, fixtures with credentials in the source distribution.

## 4. Readability

- **Naming** — PEP 8: `snake_case` functions and variables, `PascalCase` classes, `UPPER_SNAKE_CASE` constants, a leading underscore for private names (ruff `N`). Booleans and predicates read as questions (`is_active`, `has_access`); narrowing predicates return `TypeIs[T]`.
- **Accessor names that lie** — `get_x()` that performs I/O or heavy work (should be `load_x()`/`fetch_x()`); a `@property` with I/O or side effects; `to_x()` that mutates; a function whose return type depends on a flag (split it, or declare overloads).
- **Long positional parameter lists** — more than three parameters, or several of the same type → keyword-only parameters (`*`) or one parameter object (ruff `PLR0913`).
- **Type-level complexity** — overload towers and nested generics that only the author can read; prefer simpler explicit types at public boundaries.
- **Magic** — metaclasses, descriptors, decorators that change a signature without `ParamSpec`, attributes created outside `__init__`: control flow a reader cannot follow and the checker cannot see.
- **Complexity evidence** — ruff `C901`, `PLR0911`, `PLR0912`, `PLR0915`. Nested comprehensions with conditions and chained conditional expressions count as complexity.
- **Comment quality** — docstrings that repeat the types of the annotations drift; keep the description, drop the type. Commented-out code (ruff `ERA001`).

## 5. DRY

- **Parallel type definitions** — a `TypedDict` or dataclass next to the schema model that validates the same shape → derive one from the other; client and server copies of the same DTO → a shared package or types generated from the OpenAPI document; ORM model, schema, and dataclass mapped by hand field by field.
- **Duplicated exception classes** — `NotFoundError` defined in several packages → one errors module.
- **Repeated validation** — the same regex or range check in several handlers → one `Annotated` type, validator, or `NewType` constructor.
- **Re-implemented utilities** — the same helper (retry, chunking, date parsing) written in several modules, or one the standard library ships at the project's floor.
- **Debt markers** — besides `TODO`/`FIXME`, clusters of `# type: ignore`, `# pyright: ignore`, `# noqa`, `Any`, and `cast` in one module mark sustained neglect.

## 6. Async Concurrency

- **Dropped coroutines and tasks** — a coroutine called without `await` never runs (the checker's unused-coroutine rule); a task from `asyncio.create_task` that nobody holds can be collected mid-flight (ruff `RUF006`). A background task whose exception nobody reads is a lost failure (P1).
- **Unbounded `gather`** — `asyncio.gather(*(fetch(i) for i in items))` over input-sized collections → a semaphore inside a `TaskGroup`, or fixed-size batches. `gather` leaves the siblings running after the first failure; `TaskGroup` cancels them.
- **Missing timeouts** — `requests` has no default timeout (ruff `S113`), and drivers, queues, and `asyncio` streams wait forever → the client's timeout plus `asyncio.timeout` around the operation.
- **Cancellation safety** — `except BaseException`, a bare `except:`, or a `suppress` that swallows `CancelledError`; cleanup that awaits without protection; multi-step mutations with no transaction when a timeout fires mid-way.
- **Missing backpressure** — `asyncio.Queue()` without `maxsize`, lists used as queues, `writer.write` without `await writer.drain()`, producers faster than consumers.
- **Blocking the event loop** — `time.sleep`, `requests`, a synchronous database driver, file I/O, `subprocess.run`, or CPU loops inside `async def` → an async client, `asyncio.to_thread`, or a process pool. Lint evidence: ruff `ASYNC`.
- **Check-then-act across `await`** — `if key not in cache: cache[key] = await load(key)` lets concurrent callers stampede; cache the task, or take a lock per key.
- **Sync and async bridges** — `asyncio.run` inside library code, a new event loop per call, `nest_asyncio`, loop methods called from another thread without `call_soon_threadsafe` or `run_coroutine_threadsafe`.
- **Threads** — shared mutable state without a lock; code that relies on the GIL for atomicity breaks on the free-threaded build; daemon threads killed mid-write.
- **Graceful shutdown** — no `SIGTERM` handling that stops accepting, drains in-flight work, and closes pools; tasks and executors not awaited on exit; `sys.exit()` or `os._exit()` called from library code.

## 7. Error-Handling Design

- **Broad and bare `except`** — `except:` and `except Exception` outside a process or request boundary that logs or re-raises. Lint evidence: ruff `E722`, `BLE001`, `S110`, `S112`.
- **Lost cause** — `raise NewError(...)` inside `except` without `from exc` (ruff `B904`); `raise NewError(str(exc))`, which stringifies it; `from None` that hides a cause a caller needs.
- **Generic exceptions** — `raise Exception(...)`, or `RuntimeError`/`ValueError` for domain failures (ruff `TRY002`) → a package hierarchy under one base class.
- **Library error model** — callers parsing `str(exc)` to decide what happened. Expose exception classes with typed attributes callers can match on.
- **Leaked dependency errors** — `httpx.HTTPError`, `sqlalchemy.exc.*`, or `pydantic.ValidationError` escaping a public API → wrap in the package's own exception with `from`.
- **Sentinel returns** — `None`, `-1`, `False`, or an empty container returned on failure next to exceptions for other failures of the same function.
- **Swallowed errors** — `except ...: pass`, `contextlib.suppress(Exception)`, `return` inside `finally` (ruff `B012`), an error logged and then code that assumes success.
- **Crashing on recoverable input** — `sys.exit()` from library code; `assert` used to validate input (stripped under `-O`).

## 8. API Stability

- **Semver of the public surface** — every name importable without a leading underscore from a published distribution is public API, annotations included. Breaking: removing or renaming a name or module, adding a required parameter, making a parameter keyword-only, narrowing a parameter type, widening a return type, changing the exceptions raised, raising `requires-python`.
- **Undefined surface** — no `__all__`, no underscore discipline, or a top-level `__init__` that re-exports implementation details: consumers decide what is public.
- **Closed unions and enums that will grow** — adding a member breaks consumers' exhaustive `match`. Document growable ones as open (consumers keep a default branch) or ship new members only in majors.
- **Protocols and ABCs open to implementation** — a new member breaks every implementor; add it with a default implementation, or as a new protocol.
- **Positional parameters** — public parameters that can be passed positionally freeze their names and order; `*` for options, `/` where the name is not part of the contract.
- **Dependency types in public signatures** — returning `httpx.Response` or ORM models pins that dependency; a type imported only under `TYPE_CHECKING` from a package that is not a runtime dependency is `Unknown` for consumers.
- **Typing as shipped** — a published distribution without `py.typed`; `--verifytypes` completeness below 100%; stubs out of step with the runtime; annotations that need a newer Python than `requires-python`.
- **Deprecation** — names removed without a release that marks them with `warnings.deprecated` (or the `typing_extensions` backport).
- **API report** — no `griffe check` against the last release in CI or the release process means surface changes go unreviewed; run it during the audit and report the diff.
- **Package shape** — `twine check` and `check-wheel-contents` findings: missing metadata or license, tests or stray top-level modules in the wheel, duplicate files.
- **Version policy** — `requires-python` absent or not covered by the CI matrix; an upper cap on Python in a library.

## 9. Observability

- **Spans** — HTTP handlers, outbound calls, and queries without OpenTelemetry spans (the `opentelemetry-instrumentation-*` packages plus manual spans for business operations). Libraries depend only on `opentelemetry-api`, never on the SDK.
- **Unstructured logging** — `print` in library or service code (ruff `T20`); f-string messages instead of lazy arguments and fields (ruff `G004`); calls on the root logger (ruff `LOG015`) instead of `logging.getLogger(__name__)`; a library that configures logging (`basicConfig`, handlers) instead of leaving it to the application. Request-scoped context through `contextvars` or bound loggers; secrets kept out by a filter.
- **Error logging** — `logger.error(str(exc))` drops the traceback and the cause; use `logger.exception(...)` or `exc_info=True` (ruff `TRY400`).
- **Swallowed errors and warnings** — empty handlers, `warnings.filterwarnings("ignore")` at process level.
- **Metrics** — no gauges for pool usage, queue depth, worker saturation, or event-loop lag in services.

## 10. Lint and Manifest Hygiene

- **Checker strictness** — compare the effective configuration with the baseline ([init.md](init.md#lint-baseline)): no checker at all, a mode below strict (`basic`, `standard`, mypy without `strict`), rules switched off, `exclude` covering source, per-module overrides, a global `ignore_missing_imports`, a `pythonVersion` that differs from `requires-python`, two checkers gating the same code with conflicting suppressions.
- **Checker outside the gate** — the type check missing from CI or allowed to fail; the checker unpinned or run from a global install, so results drift between machines.
- **Lint configuration** — ruff without an explicit `select`, missing baseline rule sets (`ANN`, `B`, `BLE`, `S`, `ASYNC`, `TC`, `PGH`, `RUF`), flake8, pylint, and ruff enabled with overlapping rules, `target-version` different from the floor, long `ignore` or `per-file-ignores` lists that cover source directories.
- **Blanket suppressions** — a bare `# type: ignore` or `# noqa`, a file-level `# ruff: noqa`, `@no_type_check`, and no unused-suppression rule (`RUF100`, `reportUnnecessaryTypeIgnoreComment`, `warn_unused_ignores`) to clean them up.
- **Unused and misdeclared dependencies** — `deptry` findings: missing (`DEP001`), unused (`DEP002`), transitive (`DEP003`), and dev dependencies imported at runtime (`DEP004`); `types-*` packages among the runtime dependencies.
- **Test and build matrix** — every Python version in `requires-python` is tested, a lowest-versions resolution job exists for libraries, and the built wheel is what the tests install.
- **Doc warnings** — `sphinx-build -W -n` or `mkdocs build --strict` warnings, ruff `D` findings where configured; count them.
- **Manifest basics** — no lockfile committed for an application, no `requires-python`, a legacy `setup.py` without `[build-system]`, dev tooling published as an extra instead of a dependency group, no license metadata on a published distribution.

## Filing

- Before/After blocks use ` ```python `.
- P1 patterns in this profile: unvalidated `cast`/`Any` on external data, dropped coroutines or tasks on request or job paths, a suppression hiding a real `None` gap, a module that parses external input left outside the type check, import-time singletons that hold mutable state or open connections, unions without exhaustive handling where a missed case corrupts data, a swallowed `CancelledError`.
- False positives: a boolean parameter with no alternative domain meaning; a `get_x` name required by a framework convention; a top-level `__init__.py` that is the package's documented public API; `Any` in the one typed wrapper around an untyped dependency; a `cast` whose comment names the runtime check; `TYPE_CHECKING` imports kept for import cost, not for a cycle.
