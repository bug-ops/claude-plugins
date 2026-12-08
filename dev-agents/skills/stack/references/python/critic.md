# Python — Critic Targets

Annotations are not enforced at runtime: every claim of the form "the type guarantees X" must trace back to a runtime check at the trust boundary, and to a type check that actually covers the module. Gradual mode: an unannotated function is `Any` in and out, the checker says nothing about its callers, so every type-level target below is a runtime target.

## Counterexample Targets

- **Unvalidated casts and `Any`** — `cast(T, json.loads(...))`, `response.json()` and `yaml.safe_load` results used directly, `os.environ[...]`, a `TypedDict` laid over unparsed data, a checker suppression: what payload violates `T`? Which code then trusts the wrong shape?
- **Static-only guarantees** — `NewType`, `Literal`, `Final`, `@final`, `ReadOnly`, `Protocol`, and `TypedDict` do nothing at runtime; `runtime_checkable` checks that members exist, not their signatures; a frozen dataclass still yields to `object.__setattr__`. Which untyped or unchecked caller breaks the invariant?
- **`None` paths** — `assert x is not None` (stripped under `-O`), `dict.get(...)` and `re.match(...)` results used directly, `next(it)` without a default, `min`/`max` of an empty sequence, `[0]` on an empty list.
- **Dropped coroutines and tasks** — a call without `await` never runs; a task from `asyncio.create_task` that nobody holds can be collected mid-flight and its exception is never read. Where does the failure go?
- **Truthiness** — `if value:` and `value or default` on `0`, `""`, `0.0`, an empty collection, or `Decimal(0)` that is a legitimate value.
- **Shared mutable state** — mutable default arguments, class-level mutable attributes, `[[0] * n] * m` aliasing, shallow copies sharing nested state, module-level state in a server with several worker processes (each has its own copy).
- **Numbers** — `float` for money; `round` rounds half to even; `//` and `%` floor toward negative infinity; `bool` is an `int` (`True == 1`, a `bool` passes `isinstance(x, int)`); `NaN != NaN` and breaks sorting; `int(text)` raises above 4300 digits; `Decimal(0.1)` built from a float.
- **Time** — naive vs aware datetimes (comparison raises, arithmetic silently shifts), `datetime.utcnow()`, DST gaps and folds, `time.time()` used for durations.
- **Text and files** — `open()` without `encoding` (locale-dependent below Python 3.15), `str.lower()` where `casefold()` is needed, unnormalized Unicode in keys and identifiers, `bytes` and `str` mixed at a boundary.
- **Iteration** — a generator consumed twice, a `dict` or `list` mutated while iterated, `zip` truncating silently without `strict=True`, closures in a loop sharing the loop variable, `set` order relied upon (it changes between runs).
- **Swallowed failures** — `except Exception: pass`, `return` inside `finally`, `contextlib.suppress` wider than one exception class, `CancelledError` caught and not re-raised, `assert` used for input validation.
- **Event-loop blocking** — synchronous I/O, `time.sleep`, CPU-heavy work, or a backtracking regex on user input (`re` has no timeout) inside `async def`: what input stalls every other request?
- **Races** — check-then-act across an `await`; threads sharing state without a lock (`+=` is not atomic, and the free-threaded build removes the accidental protection of the GIL); `fork` in a process that already has threads.
- **Exhaustiveness** — `match` or `isinstance` ladders with no `assert_never`: what happens when a new variant or `Enum` member arrives?

## Scalability Red Flags

- Unbounded `asyncio.gather` or `TaskGroup` over user-sized input (socket and file-descriptor exhaustion, rate limits)
- Module-level caches, `functools.cache`, `lru_cache(maxsize=None)`, or registries in long-lived servers without eviction or size bounds
- Hidden O(n²): `in` on a `list` inside a loop, `list.pop(0)` and `insert(0, ...)`, string `+=` in a loop, `sorted` inside a loop
- Whole files, HTTP bodies, or query results loaded at once (`read()`, `fetchall()`, `list(queryset)`); N+1 queries from ORM lazy loading
- `copy.deepcopy` on hot paths
- One CPU-heavy request holding the GIL or the event loop stalls every other request in that process; the default thread pool (`min(32, cpu + 4)`) as a hidden concurrency limit
- Memory per process multiplied by the worker count; import-time work repeated in every worker

## Completeness

- Errors are specific classes of the package's hierarchy with the cause preserved (`raise ... from`); the error contract is documented (`Raises:`) or typed as a result union.
- Async APIs stay cancellable and every network call has a timeout (`requests` has none by default); batch work has an overall deadline (`asyncio.timeout`).
- Resource cleanup: context managers (`with`, `async with`, `contextlib.ExitStack`) for files, connections, locks, and temporary directories; never `__del__`.
- Graceful shutdown: `SIGTERM` handling, draining in-flight work, closing pools, awaiting background tasks.
- Serialization: `datetime`, `Decimal`, `UUID`, `Enum`, `bytes`, `set`, and dataclasses do not round-trip through `json` by default — is the wire format defined? Pickled objects break when a class moves or is renamed.
- Consumers: every Python version in `requires-python` is in the CI matrix; platforms claimed (Windows paths, `spawn` vs `fork` start methods); sync and async callers; typed consumers (`py.typed` shipped, public API fully annotated, `__all__` defined).

## Dependency Risk

- Which packages have advisories (the dependency audit in `toolchain.md`), are yanked, archived, or have a single inactive maintainer?
- Which dependencies install from a source distribution (the build backend runs arbitrary code on install and may need a compiler), and which native extensions lack a wheel for a target platform or the next Python version?
- Does an upgrade raise `requires-python` above the project's floor?
- Types: does the package ship `py.typed`? Is a `types-*` stub package aligned with the runtime version? An untyped dependency leaks `Any` into every caller.
- One environment holds one version of each package: do two dependencies need incompatible ranges of a shared one? Does a library cap its dependencies (`<2`) and block its consumers' resolvers?
- Is the distribution name the one intended (typosquats, a name suggested from memory that nobody verified on PyPI, a private name also resolvable from the public index)?
- Which packages and runtime APIs provide cryptography, and does the deployed interpreter give them post-quantum support ([toolchain.md](toolchain.md#post-quantum-cryptography))?

Investigation commands (read-only):

```bash
uv tree --frozen --invert --package <pkg>    # who requires it (pipdeptree -r -p <pkg> without uv)
uv pip show <pkg>                            # installed version, location, requirements
uv tree --frozen --outdated --depth 1        # direct dependencies behind their latest release
curl -s https://pypi.org/pypi/<pkg>/json | jq '.info | {version, requires_python, yanked, yanked_reason}'
```

## Second-Order Effects

- Checker cost and inference: heavy overload sets, `ParamSpec` chains, and deep generic protocols slow the type check and the editor, and push consumers into `cast` or explicit type arguments.
- API evolution: annotations are API for typed consumers — adding a member to a returned union breaks their exhaustive `match`, a new `Protocol` member or abstract method breaks implementors, a parameter made keyword-only breaks callers, and the inferred return type of an unannotated public function leaks internals.
- Start-up: a heavy import added at module level slows every CLI run and every worker start.
- Resolver pressure: a new dependency or a tighter range constrains every consumer's environment; raising `requires-python` drops users.
- Validation cost: schema validation on a hot path, or the same data validated at every layer.
- Free-threaded build: a C extension that does not declare support re-enables the GIL for the whole process.
- Stored data: renamed classes or fields break pickled caches, queued task payloads, and migrations.

## Scope and Bloat Signals

- New names in `__all__`, new public modules, `[project.scripts]` entries, entry points, or extras the plan does not name — public surface is a compatibility commitment
- New dependencies, dependency groups, tool tables, or config files the plan does not call for; a package for what the standard library ships at the project's floor (`tomllib`, `zoneinfo`, `dataclasses`, `itertools.batched`, `functools.cache`, `argparse`, `pathlib`)
- An `ABC` or `Protocol` with one implementation, a generic parameter with one instantiation, a factory that only calls the constructor, a metaclass, descriptor, or decorator where a function would do, a class with `__init__` and one method
- Parameters every caller omits, `**kwargs` passed through "for flexibility", overloads nothing uses, settings nobody sets
- Runtime `isinstance` validation of values the types already constrain, inside the trust boundary
- Compatibility code for Python versions below `requires-python` (`sys.version_info` branches, `typing_extensions` imports of names the floor provides)

## Reproducers

A throwaway `test_*.py` in a new file under a scratch path (never an edit of an existing file), run with `uv run --no-sync pytest <file>` (or the project's runner), or a standalone script run with `uv run --no-sync python <file>`. For input-space claims, a `hypothesis` property test finds the minimal counterexample when the project has hypothesis. For a claim about types, a scratch file with `reveal_type(...)` run through the project's checker shows what it infers. Never commit the reproducer.
