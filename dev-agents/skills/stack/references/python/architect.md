# Python — Architect Rules

Python does not enforce annotations at runtime: every invariant needs a type-level encoding the checker verifies AND a single runtime construction point (a validating constructor or a schema) at the trust boundary. A design is complete only when it passes the strict type check from `toolchain.md`. Gradual mode: design the same way; the missing type-check gate is a design risk to state in the handoff.

## Type-Level Toolkit

| Invariant | Python construct |
|-----------|------------------|
| Distinct ids with no invariant of their own (`UserId` vs `OrderId`) | `NewType("UserId", str)`: free at runtime, incompatible for the checker; created only where the id enters the system |
| Domain value with an invariant (email, amount, non-empty name) | `@final` `@dataclass(frozen=True, slots=True)` validated in `__post_init__`: an invalid instance cannot exist |
| Closed set of alternatives | Union of `@final` frozen dataclasses under a `type` alias, matched with `match` and closed by `assert_never` |
| Closed set of plain values | `enum.Enum` / `StrEnum`, or `Literal["a", "b"]` when the values are wire strings |
| State-machine correctness | Typestate: one class per state; a transition takes the source state and returns the next one |
| Compile-time marker, zero cost | Generic class with a phantom parameter (`class Id[Entity]`) or one `NewType` per kind |
| Capability that any type may provide | `Protocol` (structural); `abc.ABC` only when the base carries shared behaviour |
| Extension point external code must not extend | `@final` classes and a closed union; `Final` for names that are never rebound |
| Type chosen by the caller | Generic parameter: `def first[T](items: Sequence[T]) -> T`, `class Box[T]` |
| Type determined by the implementor | Generic `Protocol` parameter fixed by each implementation (`class Handler[Out](Protocol)`) |
| Read-only view of data | `Sequence[T]`, `Mapping[K, V]`, `AbstractSet[T]` in parameters; `tuple[T, ...]` and `frozenset[T]` in fields |
| Narrowing predicate | `def is_x(value: object) -> TypeIs[X]` |
| String that reaches a SQL or shell sink | `LiteralString` parameter: a string built from input does not type-check |
| JSON-shaped wire data | A schema model at the boundary (pydantic, msgspec, attrs with cattrs); `TypedDict` only for shapes that stay dictionaries |

```python
from dataclasses import dataclass
from typing import Final, Literal, NewType, assert_never, final

UserId = NewType("UserId", str)

_MAX_EMAIL: Final = 254


class InvalidEmailError(ValueError):
    """The text is not an email address this system accepts."""


@final
@dataclass(frozen=True, slots=True)
class Email:
    """An address that passed validation; an invalid `Email` cannot exist."""

    value: str

    def __post_init__(self) -> None:
        if "@" not in self.value or len(self.value) > _MAX_EMAIL:
            raise InvalidEmailError(self.value)


@final
@dataclass(frozen=True, slots=True)
class Pending:
    kind: Literal["pending"] = "pending"


@final
@dataclass(frozen=True, slots=True)
class Paid:
    receipt: str
    kind: Literal["paid"] = "paid"


type PaymentState = Pending | Paid


def label(state: PaymentState) -> str:
    match state:
        case Pending():
            return "Awaiting payment"
        case Paid(receipt=receipt):
            return f"Paid ({receipt})"
        case _:
            assert_never(state)
```

A new member of `PaymentState` fails the type check at every `assert_never` until it is handled. `NewType` has no private constructor: the only `UserId(raw)` calls live in the boundary code that reads ids, and nowhere else. External data (`json.loads`, request bodies, environment variables, files, database rows) is `object` until the project's schema library parses it into a typed value; declare the shape once, as the schema. No `is_valid()` on a constructed value.

Typestate:

```python
@final
@dataclass(frozen=True, slots=True)
class Draft:
    to: Email
    body: str


@final
@dataclass(frozen=True, slots=True)
class Sent:
    to: Email
    message_id: str


async def send(email: Draft) -> Sent: ...
```

Failure model: an expected, recoverable outcome of a domain operation is part of its return type (`User | NotFound`, matched exhaustively), or a documented exception class when the project's convention is exceptions. Exceptions are invisible to the checker, so each public function lists the ones callers handle in its docstring. Pick one model per package.

## API Naming

- `snake_case` functions and variables, `PascalCase` classes and type aliases, `UPPER_SNAKE_CASE` module constants; exception classes end in `Error`.
- `to_x()` for conversions, `as_x()` for cheap views, `from_x()` classmethods as alternative constructors, `parse_x()` for text and bytes.
- Stored data is an attribute or a `@property`; no `get_name()`. A name that does I/O or heavy work is a verb (`load_x`, `fetch_x`), never a property.
- Predicates read as questions (`is_active`, `has_access`); narrowing predicates return `TypeIs[X]`.
- Options are keyword-only (`def export(report: Report, *, fmt: Format, overwrite: bool = False)`); a parameter whose name is not API is positional-only (`/`). No boolean positional parameters.
- Protocols are named for the capability (`SupportsClose`, `UserRepository`), without an `I` prefix.
- The public surface of a module is its `__all__`; everything else starts with `_`.

## Scale-Appropriate Layout

| Scale | Package strategy | Type complexity |
|-------|------------------|-----------------|
| MVP/Prototype | Single distribution, `src/` layout, a module per domain | `NewType` ids, frozen dataclasses, tagged unions |
| Small | Single distribution, subpackages with `__all__`, optional extras | + Schemas at every boundary, `Protocol` ports |
| Medium | 2–5 distributions in a uv workspace | + Typestate for critical paths, import contracts between packages |
| Large | Workspace monorepo, library-first, `py.typed` in every distribution, public-API checks in CI | Full type-driven design |

**MVP / Prototype** (single distribution):
```
my-project/
├── pyproject.toml
├── uv.lock
├── src/my_project/{__init__.py, py.typed, domain/, services/}
└── tests/
```

**Medium / Large** (workspace):
```
my-project/
├── pyproject.toml           # [tool.uv.workspace] members, shared tool configuration
├── uv.lock                  # one lockfile for the whole workspace
├── packages/{core, cli, server}/   # each: pyproject.toml + src/<import_name>/
├── .local/handoff/
└── docs/
```

## Workspace Conventions

Defaults — follow the project's existing convention when one exists:

1. **One manager, one lockfile**, one `requires-python` floor for the workspace.
2. **Internal dependencies** are listed in `dependencies` and resolved through `[tool.uv.sources]` (`core = { workspace = true }`); never a relative path import or a `sys.path` edit.
3. **Shared tool configuration** (type checker, ruff, pytest) lives in the root `pyproject.toml`; a member never lowers the strictness it inherits.
4. **Dependency direction**: `core` imports nothing internal; applications import libraries, never the reverse. No import cycles between packages or modules; enforce with the import contracts the repo configures (`import-linter`).
5. **Optional capabilities are additive**: an extra in `[project.optional-dependencies]` or a separate distribution, never a flag that removes API.
6. **`src/` layout**: tests run against the installed package, so a missing file in the wheel fails in the test suite.

The strict type-check and lint configuration is the [Lint Baseline](init.md#lint-baseline): design against it, not against a looser setting.

## Public API Surface

- The public API is what `__all__` of each public module names. The package `__init__.py` re-exports the deliberate surface; internal modules start with `_` (`_internal/`, `_parser.py`).
- A typed distribution ships a `py.typed` marker file (PEP 561); without it consumers' checkers treat every import from the package as untyped.
- Annotate every public signature in full, return types included; an inferred return type leaks implementation types into the API.
- Annotations are API: narrowing a parameter type, widening a return type, adding a required parameter, or adding a member to a returned union is a breaking change.
- Public signatures never expose a dependency's types unless that dependency is a declared runtime dependency with a compatible version range.
- Deprecate with `@warnings.deprecated("...")` (Python 3.13+, `typing_extensions.deprecated` below): the checker reports each use.
- Decide what a library does not ship: an application's settings, logging configuration, or a module-level client.

## Runtime Targets

- `requires-python` is the version floor; raising it is a breaking change for a published distribution. Syntax and typing features come from the floor ([Typing Features by Version](toolchain.md#typing-features-by-version)), with `typing_extensions` for the gap.
- Decide the interpreters: CPython versions in the CI matrix, the free-threaded build when the package claims it, PyPy only when tested.
- Free-threaded builds run threads in parallel: shared mutable state that relied on the GIL needs a lock or a single owner, and a C extension must declare support.
- Decide the platforms (Linux, macOS, Windows): paths go through `pathlib`, text I/O names its `encoding`, and process spawning avoids the shell.
- A library never configures logging, reads environment variables at import time, or starts threads and event loops on import.

## Async Concurrency Patterns

| Pattern | Use Case | Primitive |
|---------|----------|-----------|
| All succeed or the rest are cancelled | Batch writes, fan-out with a shared fate | `asyncio.TaskGroup` |
| Independent operations, collect every outcome | Parallel API calls | `asyncio.gather(..., return_exceptions=True)` over a bounded batch |
| First result wins | Fastest replica | `asyncio.wait(..., return_when=FIRST_COMPLETED)`, then cancel the rest |
| Timeout + operation | Network call | `async with asyncio.timeout(seconds)` |
| Bounded concurrency over a collection | Rate-limited processing | `asyncio.Semaphore` around each task in a `TaskGroup` |
| Stream with backpressure | Pipelines | Bounded `asyncio.Queue(maxsize=N)` between producer and consumer; async generators |
| Blocking I/O in async code | Legacy client, file access | `asyncio.to_thread` |
| CPU-bound work | Hashing, parsing, image work | `ProcessPoolExecutor` through `loop.run_in_executor`, or an interpreter pool; never on the event loop |

Cancellation: `asyncio.CancelledError` is a `BaseException` and must propagate; cleanup goes in `finally` or an async context manager. Every long-running async API has a deadline. Graceful shutdown: handle `SIGTERM`, stop accepting work, let the task group drain, close pools and clients. Projects on `anyio` or `trio` use their task groups and cancel scopes instead.

## Checklist Additions

- [ ] `requires-python` floor and the CI interpreter matrix decided
- [ ] Type checker and its strict configuration decided; no module exempt from it
- [ ] Trust boundaries identified, each with one schema
- [ ] Failure model (typed result or documented exceptions) chosen per package
- [ ] `__all__` designed for each public module; `py.typed` shipped
- [ ] Package and module import graph acyclic; contracts mirror it
- [ ] Linked OpenSSL and crypto packages give post-quantum key establishment and signatures where the design uses them ([toolchain.md](toolchain.md#post-quantum-cryptography))

## Tools

Beyond `toolchain.md` (type check, lint, unused dependencies, public API checks):

```bash
<run> pyright --stats                      # type-check time per file
<run> pyright --verifytypes <package> --ignoreexternal   # share of the public API with complete types
<run> lint-imports                         # import contracts (import-linter), when configured
uv tree --depth 1                          # direct dependencies and their versions
uv tree --invert --package <name>          # why a dependency is present
```

## Anti-Patterns

- Bare `str`/`int` for ids and unit-bearing values instead of `NewType` or a value object
- `dict[str, Any]` or a `TypedDict` passed through the domain where a dataclass fits
- Optional-field bags (`status: str | None`, `error: str | None`, `data: T | None`) where a tagged union encodes the valid combinations
- `Any`, `object` with `cast`, or `**kwargs: Any` in a public signature
- Class hierarchies where a union of dataclasses plus functions would do; mixins that share state
- Mutable dataclasses and public mutable attributes on domain values
- Boolean or string "mode" parameters where an `Enum` or a `Literal` union documents intent
- Module-level singletons created at import (clients, connections, settings)
- A `utils`/`common` package that every package imports
- Import cycles hidden behind function-level imports or `if TYPE_CHECKING:` blocks
- Runtime type dispatch with `isinstance` ladders over an open hierarchy instead of a closed union and `match`
