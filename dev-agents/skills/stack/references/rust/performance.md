# Rust — Performance Rules

## Profiling Tools

```bash
cargo install flamegraph
cargo flamegraph --profile profiling --bin your-app -- args   # CPU profiling, opens flamegraph.svg
cargo install samply && samply record ...                 # Cross-platform alternative
instruments -t "Time Profiler" target/profiling/your-app  # macOS-native
perf record -g target/profiling/your-app && perf report   # Linux-native
```

**Memory profiling**: `dhat` — `#[global_allocator] static ALLOC: dhat::Alloc = dhat::Alloc;` plus `let _profiler = dhat::Profiler::new_heap();` at the top of `main`.

## Benchmarking

```bash
cargo bench                    # Run criterion benches
```

In `benches/foo.rs`: `criterion_group!` + `criterion_main!`, use `c.bench_function("name", |b| b.iter(|| op(black_box(&data))))`. Always wrap inputs in `black_box` to defeat constant folding. `cargo bench` builds with the `bench` profile (optimized); never time a debug build.

## Build Speed

### sccache — 10x+ speedup for repeated builds

```bash
brew install sccache
# ~/.cargo/config.toml:
[build]
rustc-wrapper = "sccache"
# Verify hits: sccache --show-stats
```

### XProtect exclusion — 3–4x speedup on macOS

System Settings → Privacy & Security → Developer Tools → add Terminal.app (and your IDE if used). Without this every cargo build re-scans every artifact through XProtect.

### Dependency feature trimming

`tokio = { version = "1", features = ["full"] }` brings in everything. Replace with the minimum set the crate actually uses (`["rt", "net", "time"]` etc.). Use `cargo machete` to find unused dependencies and `cargo tree --duplicates` to spot version conflicts that cause double compilation.

```bash
cargo build --timings    # Visualize per-crate compile time
cargo bloat --release    # Find binary bloat
```

## Release Profile

```toml
[profile.release]
opt-level = 3
lto = "thin"          # "fat" for max perf, "thin" for build-speed compromise
codegen-units = 1     # Slower build, better optimization
strip = true          # Strip debug symbols from binary

[profile.profiling]
inherits = "release"
debug = true          # Symbols for flamegraph, perf, and samply
strip = false
```

Profile and debug optimized code with `--profile profiling`; the stripped `release` binary has no symbols to resolve.

## Memory Optimization

Pre-allocate with `Vec::with_capacity(known_size)`. Reuse buffers across loop iterations (`buffer.clear()` instead of allocating). Use `Cow<str>` when ownership depends on input. Prefer iterators with `collect::<Vec<_>>()` (uses `size_hint`) over manual `push` loops.

## Machine-Code Analysis

```bash
samply record target/profiling/app                    # samples per instruction: the hot function's assembly view
objdump --disassemble --demangle --no-show-raw-insn --disassemble-symbols='app::kernel' target/profiling/app   # LLVM objdump; GNU: -dC --disassemble='app::kernel'
cargo asm --lib 'app::kernel' --rust                  # cargo-show-asm: assembly with source; --mca adds llvm-mca
perf stat -e instructions,cycles,branch-misses,cache-misses target/profiling/app   # Linux; "CPU Counters" in Instruments on macOS
```

- Disassemble the linked binary: `--emit asm` shows a crate before cross-crate LTO. An inlined function has no symbol; read it inside its caller.
- `rustflags` in `~/.cargo/config.toml` override the project's profile (`codegen-units`, `target-cpu`) and skew measurements: check that file first.
- **Allocations**: assert the count in a test with `dhat::Profiler::builder().testing().build()` and `dhat::HeapStats::get().total_blocks`.
- **Float reductions do not vectorize by themselves.** Summing 4096 `f32` on an M3: 3392 ns with `iter().sum()` (76 instructions), 176 ns with 16 lanes over `as_chunks` (81 instructions). `algebraic_add` (1.98+) is the shorter form. Integer reductions and element-wise loops usually vectorize, also with indexing.
- **Target CPU**: the `x86-64` baseline is SSE2 without FMA, where `mul_add` is a libm call. For unknown hardware put the whole scan, not one element, behind `is_x86_feature_detected!` in a `#[target_feature(enable = "avx2,fma")]` function. `aarch64` always has NEON and FMA. `-C target-cpu` only for fixed hardware, never `native` in a build that ships.
- **Layout**: rustc orders the fields of a default-`repr` type itself. Split hot data out of wide records: one `f32` per 128-byte record read 26 times slower than a `Vec<f32>` (1 M elements).
- **False sharing**: `crossbeam_utils::CachePadded`; four threads on adjacent atomics ran 12 times slower than padded ones (the M3 cache line is 128 bytes).

## Concurrency Tuning

CPU-bound work runs through `tokio::task::spawn_blocking`; size the blocking pool to about the number of cores (`std::thread::available_parallelism()`); more threads than cores only add contention.

Stream combinator performance:

| Combinator | Use case | Order preserved |
|------------|----------|-----------------|
| `buffer_unordered(N)` | Fastest, when order doesn't matter | No |
| `buffered(N)` | When input order must be preserved | Yes |
| `for_each_concurrent(N, f)` | Side effects, no return | N/A |

Per-operation timeout: `tokio::time::timeout(Duration::from_secs(N), op)`.

## Anti-Patterns

- Cloning in hot loops
- Blocking calls in async context (`std::thread::sleep`, blocking I/O)
- Benchmarking without `--release`
- Not using sccache for repeated builds
- Unbounded `join_all` instead of `buffer_unordered(N)`
- Spawning tasks in a loop instead of using stream combinators
- Missing `tokio::time::timeout` on network operations

## Tools Quick Reference

```bash
cargo flamegraph --profile profiling   # CPU profiling
cargo bench                     # Criterion benches
cargo build --timings           # Build performance
sccache --show-stats            # Cache hit rate
cargo bloat --release           # Binary bloat
cargo tree --duplicates         # Duplicate deps
cargo machete                   # Unused deps
```
