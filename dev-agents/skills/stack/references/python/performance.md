# Python — Performance Rules

Applies to services, CLIs, libraries, and data jobs on CPython. Profile the code as it runs in production: the same interpreter version and build (free-threaded or not), the installed package, no debugger, no coverage tracer, no `-X dev`. Measure before changing anything; a type annotation never makes CPython faster.

## Profiling Tools

```bash
python -m profiling.sampling run --flamegraph -o profile.html -m <package> <args>   # Python 3.15+: low-overhead sampler
python -m profiling.sampling attach --live <pid>                                     # running process, top-like view
python -m profiling.sampling run --async-aware --mode wall script.py                 # task-based stacks for asyncio code
python -m cProfile -o out.prof -m <package> <args>                                   # deterministic tracer, high overhead
python -c "import pstats; pstats.Stats('out.prof').sort_stats('cumulative').print_stats(25)"
py-spy record -o profile.svg -- python -m <package> <args>                           # sampler for any supported version
py-spy top --pid <pid>          # live view;  py-spy dump --pid <pid>  prints every thread's stack
pyinstrument -r html -o profile.html -m <package> <args>                             # wall-clock call tree, async aware
```

Below Python 3.15 the standard library has no sampling profiler: use py-spy or pyinstrument. `cProfile` distorts code with many small calls; trust it for call counts, a sampler for time. Attaching to another process needs root on macOS and usually `ptrace` permission on Linux. Drive servers with a load generator while profiling (`oha -z 30s -c 50 http://localhost:8000/path`, or `locust`).

**Memory profiling**:

```bash
memray run -o out.bin -m <package> <args> && memray flamegraph out.bin    # allocations by call stack (Linux, macOS)
memray run --native -o out.bin script.py                                  # include C extension frames
python -X tracemalloc=25 script.py                                        # standard library; snapshots compared in code
scalene run script.py && scalene view                                     # CPU, memory, and copy volume per line
```

Leak hunting: take `tracemalloc.take_snapshot()` at a baseline, after load, and after more load; `later.compare_to(earlier, "lineno")` lists the lines whose allocations only grow. `objgraph.show_growth()` names the growing types.

## Measuring in Code

```python
import time

start = time.perf_counter()
handle_batch(items)
elapsed_ms = (time.perf_counter() - start) * 1000
```

`time.perf_counter()` for durations, `time.process_time()` for CPU time, never `time.time()`. An asyncio service measures loop stalls: with `loop.set_debug(True)` (or `PYTHONASYNCIODEBUG=1`) every callback slower than `loop.slow_callback_duration` (100 ms by default) is logged. In production export the lag of a periodic task instead.

## Benchmarking

Use the harness the repo already has; otherwise pytest-benchmark inside a pytest project, pyperf for standalone micro-benchmarks.

```python
# tests/benchmarks/test_parse_bench.py — run with `<run> pytest tests/benchmarks --benchmark-only`
from pytest_benchmark.fixture import BenchmarkFixture


def test_parse_fast(benchmark: BenchmarkFixture) -> None:
    result = benchmark(parse_fast, DOCUMENT)
    assert result.items
```

```bash
python -m pyperf timeit -s "from shop.parse import parse_fast, DOCUMENT" "parse_fast(DOCUMENT)"
<run> pytest tests/benchmarks --benchmark-only --benchmark-autosave      # save a baseline
<run> pytest tests/benchmarks --benchmark-only --benchmark-compare       # compare with the last saved run
hyperfine --warmup 3 'python -m <package> <args>'                        # CLI end-to-end, start-up included
```

Rules: benchmark the installed package on the production interpreter; assert on the result so the work is real; keep inputs realistic in size and shape; no coverage, no `-X dev`, no debugger; compare against a saved baseline, never against memory.

## CPython Execution Model

- **Attribute and global lookups** cost in hot loops: bind a method or global to a local before the loop only where the profile shows it.
- **Built-ins and comprehensions** run in C: `sum`, `min`, `any`, `str.join`, `dict`/`set` operations, and comprehensions beat an explicit loop with `append`.
- **Right container**: membership in a `set` or `dict`, not a `list`; `collections.deque` for queues (`list.pop(0)` is O(n)); `bisect` on sorted data; `heapq` for top-N.
- **`__slots__`** (`@dataclass(slots=True)`) removes the per-instance `__dict__`: less memory and faster attribute access for objects created in bulk.
- **Numeric work** belongs in NumPy or another vectorized library, or behind a compiled extension; a Python loop over numbers is the slow path.
- **The GIL**: threads do not run Python bytecode in parallel on the default build. I/O-bound work scales with threads or asyncio; CPU-bound work needs processes, an interpreter pool, or the free-threaded build, where every C extension in the tree must declare support.
- **The JIT** (experimental since 3.13) changes nothing you should design around; measure on the interpreter you deploy.

## Machine-Code Analysis

Applies to the native part of the program: a Cython, C, or Rust extension, or the NumPy kernels it calls. Read that code with the tools of its language (for a Rust extension, the `rust` profile); `python -X perf` with `perf record` (Linux) attributes native and Python frames together. For pure Python, `dis.dis(f, adaptive=True)` after a warm-up shows whether the hot loop runs specialized instructions (`BINARY_OP_ADD_INT`). Past that, vectorize with NumPy or move the loop into an extension.

## Start-up and Import Time

```bash
python -X importtime -m <package> --help 2> import.log     # cumulative import cost per module; `tuna import.log` renders it
```

- A CLI pays its whole import graph on every run: import heavy modules inside the command that needs them, or with `lazy import` (Python 3.15+).
- No work at import: no network, no file scans, no client construction at module level.
- Type-only imports go under `if TYPE_CHECKING:` (ruff `TC` rules) so they cost nothing at runtime.

## Type-Check and Lint Speed

```bash
<run> pyright --stats           # time per phase and per file (basedpyright too)
```

- ruff, ty, and pyrefly are native and fast by default; pyright and basedpyright accept `--threads`, mypy `--num-workers N` and its incremental cache (`.mypy_cache`; cache it in CI).
- Slow spots are huge unions, deeply nested generic protocols, and untyped dependencies analysed from source: prefer stub packages and explicit return annotations on public functions.
- Keep `include`/`exclude` tight: a checker that walks `.venv`, build output, or generated code wastes most of its time there. Never widen `exclude` over source to save time.

## Production Build

- Install wheels, not sources, and compile bytecode at build time (`uv sync --compile-bytecode`, `python -m compileall`) so the first request does not pay for it.
- Run without `-X dev`, `PYTHONASYNCIODEBUG`, or `PYTHONTRACEMALLOC`. `-O` strips `assert` statements: no logic may depend on them.
- Servers: one worker process per core for CPU-bound WSGI/ASGI work (`gunicorn -w`, `uvicorn --workers`), `uvloop` as the event loop where the project uses it.
- Containers: a slim base image with the same OpenSSL and libc as CI; pin the interpreter patch version.

## Memory Optimization

- Iterate lazily: generators and `itertools` instead of materializing lists; read files and HTTP bodies in chunks or streams.
- No string concatenation in loops (`s += part` can be O(n²)); collect parts and `"".join` them, or write to `io.StringIO`.
- No `copy.deepcopy` in hot paths; immutable values (frozen dataclasses, tuples) are shared instead of copied.
- Bulk objects use `slots=True`; large numeric data uses `array`, `bytes`/`memoryview`, or NumPy instead of lists of objects.
- Bound every cache: `functools.lru_cache(maxsize=N)`, never `maxsize=None` or `functools.cache` on user-keyed input; `weakref.WeakValueDictionary` for registries.
- `lru_cache` on a method keeps `self` alive for the life of the cache.

## Concurrency Tuning

CPU-bound work leaves the event loop: `await asyncio.to_thread(fn, ...)` for blocking I/O and C code that releases the GIL, `loop.run_in_executor(ProcessPoolExecutor(), fn, ...)` or `concurrent.futures.InterpreterPoolExecutor` (3.14+) for Python-level CPU work. Synchronous clients (`requests`, a blocking database driver), `time.sleep`, file I/O, and large `json.loads` block the loop.

| Primitive | Use case | Order preserved |
|-----------|----------|-----------------|
| `Semaphore` around each task of a `TaskGroup` | Map a collection with bounded concurrency | Yes (results read from the task list) |
| `asyncio.gather(*batch, return_exceptions=True)` over fixed-size batches (`itertools.batched`) | One failure must not abort the rest | Yes |
| `asyncio.as_completed(tasks)` | Handle results as they arrive | No |
| Bounded `asyncio.Queue(maxsize=N)` with worker tasks | Streaming pipelines with backpressure | No |
| `ThreadPoolExecutor(max_workers=N).map` | Blocking I/O in synchronous code | Yes |

Per-operation timeout: `async with asyncio.timeout(5): ...` and the client's own timeout (`httpx.Timeout`). Batch deadline: one outer `asyncio.timeout` around the task group. Connection pools are sized for the concurrency limit, not left at the default.

## Anti-Patterns

- Profiling or benchmarking under a debugger, coverage, `-X dev`, or a different interpreter build than production
- Optimizing without a profile; micro-optimizing a function that is not on the hot path
- Unbounded `gather` over user-sized input
- Blocking calls inside `async def`
- Threads for CPU-bound Python code on the default build
- `list` membership tests and `list.pop(0)` in loops
- String concatenation and `deepcopy` in hot loops
- Unbounded `lru_cache`/`dict` caches and module-level registries that only grow
- Heavy imports and I/O at module import time
- Loosening the type check or widening `exclude` to make the checker faster without measuring first
- Missing timeouts on network calls

## Tools Quick Reference

```bash
python -m profiling.sampling run / attach   # Sampling profiler (3.15+)
py-spy record / top / dump                  # Sampling profiler, any version
pyinstrument                                # Wall-clock call tree
python -m cProfile                          # Call counts
memray / tracemalloc / scalene              # Memory
python -X importtime                        # Import cost
pytest-benchmark / pyperf                   # Microbenchmarks
hyperfine                                   # CLI end-to-end timing
oha / locust                                # HTTP load
pyright --stats                             # Type-check cost
```
