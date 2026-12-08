# Python — Debugging Rules

Applies to typed and gradual mode (in gradual mode run the type check on the files under suspicion: many runtime bugs here are type errors nobody asked the checker about). Sections assume CPython; attach tools need the same user as the target process, and root on macOS.

## Prevention Techniques — Python Forms

- **Typestate**: a phantom type parameter — `class Connection[S: (Open, Closed)]` with methods annotated on `self` (`def send(self: Connection[Open], data: bytes) -> None`); transitions return a new `Connection[Closed]`. The checker rejects `send` on a closed connection; nothing does at runtime.
- **Distinct types**: `UserId = NewType("UserId", int)` created only by a validating constructor; a frozen dataclass with one field when the value also needs behaviour or a runtime check.
- **Marker parameters**: `class Id[T]` with empty marker classes → `Id[User]` vs `Id[Order]`.
- **Tagged unions**: replace `bool` flags and raw string modes with a union of frozen dataclasses (or `Literal` values); `match` with `case _: assert_never(value)` so a new case fails the type check.
- **Smart constructors**: `parse_email(raw: str) -> Email` that raises a specific error; external data goes through the project's schema library at the boundary, in strict mode.
- **Required construction**: frozen dataclasses with `kw_only=True` and no defaults for required fields instead of objects assembled by attribute assignment; a half-built object cannot exist.
- **Ownership redesign**: replace module-level mutable state with one owner (an instance passed in, or a task that receives messages); `Final`, frozen dataclasses, `tuple`, and `Mapping` everywhere else.
- **Checks as prevention**: the unused-coroutine and exhaustive-`match` rules of the checker, the optional-access rules, ruff `RUF006` (dangling task), `ASYNC` (blocking calls in `async def`), `B006` (mutable default), `DTZ` (naive datetimes), and a `banned-api` entry turn whole bug classes into gate failures ([toolchain.md](toolchain.md#type-safety-policy)).

## Type Errors

Fix the first error in a file first; later ones are often cascades of an `Unknown` or `Any` it produced. Reproduce with the type-check command from `toolchain.md` through `<run>`, not only the editor: the language server may be another checker, another version, or outside the project environment. `reveal_type(expr)` in the source prints what the checker infers; remove it before the handoff.

| Meaning | pyright, basedpyright | mypy | ty | pyrefly | Fix direction |
|---------|-----------------------|------|----|---------|---------------|
| Argument or assignment of the wrong type | `reportArgumentType`, `reportAssignmentType` | `arg-type`, `assignment` | `invalid-argument-type`, `invalid-assignment` | `bad-argument-type`, `bad-assignment` | Fix the producer's type; never `cast` at the consumer |
| Wrong return type | `reportReturnType` | `return-value` | `invalid-explicit-return` | `bad-return` | The annotation is the contract: change the body, or the contract and every caller |
| Attribute does not exist | `reportAttributeAccessIssue` | `attr-defined` | `missing-attribute` | `missing-attribute` | Check the installed version of the dependency; narrow the union first |
| Access on a possibly `None` or other union member | `reportOptionalMemberAccess` | `union-attr` | `missing-union-attribute` | `missing-attribute` | Handle the missing case (`if x is None: ...`); never `assert x` to silence it |
| Import not resolved | `reportMissingImports` | `import-not-found` | `import-not-found` | `missing-import` | Environment problem — see Import and Environment Resolution |
| Import has no types | `reportMissingTypeStubs`, `reportMissingModuleSource` | `import-untyped` | — | — | Add the `types-*` package, or one typed wrapper module |
| Untyped value spreads | `reportUnknownMemberType`, `reportUnknownVariableType`, `reportAny` | `no-any-return`, `no-untyped-def` | — | `implicit-any-parameter`, `implicit-any-type-argument` | Annotate the source; parse `json.loads` output with a schema |
| Override breaks the base signature | `reportIncompatibleMethodOverride` | `override` | `incompatible-method-override` | `bad-override` | Keep parameters at least as wide and the return at least as narrow |
| Coroutine called without `await` | `reportUnusedCoroutine` | `unused-coroutine` | `unused-awaitable` | `unused-coroutine` | `await` it or hand it to a `TaskGroup`; a real bug, never a suppression |
| Variable may be unassigned | `reportPossiblyUnbound` | `possibly-undefined` | — | `unbound-name` | Assign on every path |

Checker diagnostics:

- `<run> pyright --verbose` (basedpyright too) — the config file found, the interpreter and search paths used, and how each import resolved.
- `<run> pyright --outputjson` — machine-readable diagnostics with rule names; `--stats` for time per file.
- `<run> mypy --show-error-context --show-traceback` — the enclosing function of each error, and a traceback when mypy itself crashes; `-v` prints the config and module search; `--no-incremental` rules out a stale `.mypy_cache`.
- `<run> ty check -v` — the resolved environment and settings; `--output-format concise` for one line per diagnostic.
- `<run> pyrefly dump-config` — the config, interpreter, and search path pyrefly actually uses.
- Disagreement between two checkers on one line is information: the gate is the configured one, and the other often points at an inference the first one gave up on.

## Runtime Debugging

- Read the traceback from the bottom: the last frame is where it raised, the frames above are how it got there. Follow the chain markers — "The above exception was the direct cause" (`__cause__`, from `raise ... from`) and "During handling of the above exception, another exception occurred" (`__context__`, usually a bug in an `except` block). An `ExceptionGroup` prints one sub-traceback per failed task.
- `python -X dev` enables development mode: `faulthandler`, `ResourceWarning` for unclosed files and sockets, asyncio debug mode, and extra runtime checks. `-W error` (or `PYTHONWARNINGS=error`) turns a warning into a traceback that shows where it came from.
- Hard crashes and hangs: `PYTHONFAULTHANDLER=1` (or `-X faulthandler`) prints the Python stack on a segfault; `faulthandler.dump_traceback_later(30)` dumps every thread when a deadline passes; `py-spy dump --pid <pid>` prints all stacks of a running process without changing it.
- Log with `logger.exception(...)` inside the handler so the traceback is kept; attach context with `exc.add_note(...)` (3.11+) instead of wrapping and losing the cause.
- Common crash sources: `AttributeError: 'NoneType' object has no attribute` behind an unvalidated `cast` or an unchecked `Optional`; `KeyError`/`TypeError` on `json.loads` output used without a schema; a mutable default argument shared across calls; closures in a loop that all see the last value; comparing naive and aware datetimes; `UnboundLocalError` after a conditional assignment; a local file that shadows a standard-library module; `is` used for value equality; iterating a generator twice.

Defensive patterns: parse at the boundary with a schema, `dict.get` with an explicit branch only where absence is legitimate, `datetime.now(tz=UTC)`, `None` as the default with the container built inside the function, `decimal.Decimal` for money.

## Interactive Debugging

A session without a terminal drives `pdb` in batch form: each `-c` is one command, and the output is the evidence.

```bash
<run> python -m pdb -c "b src/shop/orders.py:42" -c c -c "p order" -c "pp vars(order)" -c w -c q -m shop.cli sync
<run> python -m pdb -c c -m shop.cli sync      # run to the crash, then inspect post-mortem (add -c commands, end with -c q)
<run> pytest tests/test_orders.py::test_refund -x --pdb    # post-mortem at the failing assertion (interactive)
python -m pdb -p <pid>                           # attach to a running process (Python 3.14+)
```

- Conditional breakpoint: `b src/shop/orders.py:42, order.total < 0`. `w` prints the stack, `u`/`d` move between frames, `pp` pretty-prints, `ll` lists the whole function, `display expr` re-prints on every stop, `interact` opens a REPL in the frame.
- `breakpoint()` in the source is an ad-hoc breakpoint (`PYTHONBREAKPOINT=0` disables every one of them); it never reaches the handoff — ruff `T100` catches it.
- IDE attach: `<run> python -m debugpy --listen 5678 --wait-for-client -m <package>` when the project has debugpy.
- Debug the same interpreter and the installed package the bug was reported on; a debugger slows timing-dependent bugs out of existence, so confirm with logs.

## Async Debugging

- **`RuntimeWarning: coroutine '...' was never awaited`** — a call without `await`. `-X dev` (or `PYTHONASYNCIODEBUG=1`) adds the traceback of where the coroutine was created; `-W error` makes it fail. The checker's unused-coroutine rule finds the same bug before it runs.
- **`Task was destroyed but it is pending` / `Task exception was never retrieved`** — a task created with `asyncio.create_task` and dropped: nothing keeps it alive and nothing reads its exception. Hold it in a `TaskGroup` (3.11+) or a set with a done callback.
- **Hang / task never finishes** — `python -m asyncio ps <pid>` and `python -m asyncio pstree <pid>` (3.14+) list the running tasks and who awaits whom; below 3.14, `py-spy dump --pid <pid>` or a signal handler that logs `task.get_stack()` for `asyncio.all_tasks()`. Race the suspect with `asyncio.timeout(...)` to locate it; look for an `await` on a queue nobody fills, a lock never released, or a `gather` whose sibling failed.
- **Blocked event loop** — asyncio debug mode logs `Executing <Task ...> took 0.512 seconds` for every callback above `loop.slow_callback_duration`; a sampling profile shows the synchronous culprit ([performance.md](performance.md)).
- **Swallowed cancellation** — `except BaseException`, a bare `except:`, or `contextlib.suppress(BaseException)` that does not re-raise `CancelledError` makes `timeout` and `TaskGroup` hang or leak. `CancelledError` is not an `Exception`: `except Exception` is the widest handler that stays correct.
- **Wrong loop** — `RuntimeError: ... attached to a different loop` or `asyncio.run() cannot be called from a running event loop`: a client, lock, or queue created at import time or in another loop, or sync code re-entering asyncio. Create loop-bound objects inside the running loop; one `asyncio.run` per process.
- **Lost context** — carry request ids in a `contextvars.ContextVar`; it follows tasks and `asyncio.to_thread`, not threads you start yourself.
- **Process will not exit** — a non-daemon thread, an executor never shut down, a child process never joined, or an open client session. `threading.enumerate()` and `py-spy dump` name them; close resources with `async with` or in teardown.

## Structured Logging

Use the project's logger (`logging`, structlog, loguru): `logger = logging.getLogger(__name__)` per module, lazy arguments (`logger.info("order %s", order_id)`, ruff `G` and `LOG`), context through `extra=` or bound loggers, secrets kept out by a filter or `SecretStr`. Turn on a dependency's own logs for diagnosis (`logging.getLogger("httpx").setLevel(logging.DEBUG)`); never leave `print` or a lowered root level behind.

## Memory Debugging

- Snapshots: `tracemalloc.start(25)`, then `tracemalloc.take_snapshot()` three times — after warm-up, after the suspect operation repeated many times, after repeating it again; `later.compare_to(earlier, "traceback")` lists the allocation sites that only grow.
- `memray run -o out.bin -m <package> <args>` then `memray flamegraph --leaks out.bin` (run with `PYTHONMALLOC=malloc` for exact leak reports); `memray attach <pid>` for a live process; `--native` when a C extension is the suspect.
- Who holds it: `objgraph.show_growth()` names the growing types, `objgraph.show_backrefs(obj)` or `gc.get_referrers(obj)` the chain that keeps one alive.
- RSS grows while the Python heap does not: allocator fragmentation or a native leak, not Python objects; compare `tracemalloc.get_traced_memory()` with RSS before blaming Python code.
- Usual leaks: unbounded `dict` caches and `functools.cache` on user-keyed input, `lru_cache` on a method (keeps `self` alive), module-level registries and listener lists never pruned, stored exceptions and tracebacks (their frames keep every local alive), closures over large objects, logging handlers added per request. `weakref.WeakValueDictionary` and `WeakSet` for registries keyed by objects.
- Calling `gc.collect()` or restarting workers on a schedule confirms a pattern; it is never the fix.

## Import and Environment Resolution

| Error | Cause | Fix direction |
|-------|-------|---------------|
| `ModuleNotFoundError: No module named 'x'` | Wrong interpreter or environment, dependency not declared, or the project itself not installed (src layout) | Run through `<run>`; sync from the lockfile; declare the dependency with the manager |
| `ImportError: cannot import name 'X' from partially initialized module` | Import cycle | Move the shared type to a lower module; type-only imports under `if TYPE_CHECKING:`; a function-level import only as a stopgap with a comment |
| `ImportError: attempted relative import with no known parent package` | A module inside a package run as a script | `python -m package.module` |
| `AttributeError: module 'x' has no attribute 'y'`, or a standard module behaving oddly | A local file or directory shadows the module (`random.py`, `logging.py`, `types/`) | Rename it; `python -c "import x; print(x.__file__)"` shows which file won |
| Tests pass, the installed package fails | Flat layout imports the working tree; package data or `py.typed` missing from the wheel | src layout; test the built wheel; `check-wheel-contents` |
| `isinstance` fails on the "same" class, singletons duplicated | One module imported under two names (`__main__` and its package name, `src.pkg` and `pkg`) | One import root; run with `-m`; pytest `--import-mode=importlib` |
| `ImportError: ... symbol not found`, `incompatible architecture`, `GLIBC_x.y not found` | A binary wheel built for another platform, libc, or interpreter ABI | Reinstall with the manager for this interpreter; check the wheel tags |
| The checker reports an unresolved import that works at runtime | The checker runs outside the project environment | Run it through `<run>`; check its interpreter setting (`--verbose`, `dump-config`) |

Diagnosis: `<run> python -c "import sys; print(sys.executable); print(sys.path)"`; `<run> python -c "import <pkg>; print(<pkg>.__file__)"`; `<run> python -m site`; `uv pip show <pkg>` for the installed version and location; `uv tree --invert --package <pkg>` for who requires it; `python -v -c "import <pkg>"` traces every import step. A directory without `__init__.py` is a namespace package: it merges silently with any other directory of the same name on the path.

## CI-Only Failures

Usual environment differences: Python version (the matrix vs `.python-version` and `requires-python`), install mode (`uv sync --locked` failing on lockfile drift, a fresh resolution picking newer dependencies where no lockfile is committed), a platform with no wheel (a source build that needs a compiler), locale and encoding (`open()` without `encoding`, `PYTHONUTF8`), timezone (`TZ=UTC`), test order and parallelism exposing shared state (`pytest -p no:randomly` or the printed seed to reproduce, `-n 0` to rule out xdist), hash randomization changing `set` order (`PYTHONHASHSEED`), case-sensitive filesystems on Linux runners, `filterwarnings = error` meeting a new deprecation warning, and env vars or a `.env` file that exist only locally.

## Anti-patterns

- `Any`, `cast`, or a checker suppression added "to debug later"
- `print` and `breakpoint()` left in code instead of the project's logger
- A bare `except:` or `except Exception: pass` to make the error go away
- `warnings.simplefilter("ignore")` or a wider `filterwarnings` entry instead of fixing the warning
- Rerunning a flaky test (`pytest-rerunfailures`, a retry loop) instead of finding the race
- Raising timeouts, `sys.setrecursionlimit`, or worker memory limits instead of finding the hang, the recursion, or the leak
- Debugging on a different interpreter, a different lockfile state, or an editable install when the report is about the built package
