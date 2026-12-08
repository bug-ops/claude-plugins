# Python — Code Review Rules

## Checklist Additions

### Error Handling
- [ ] No bare `except:`, and no `except Exception` outside a process or request boundary that logs or re-raises?
- [ ] Causes preserved with `raise ... from exc`; exceptions are specific classes of the package's hierarchy?
- [ ] `CancelledError`, `KeyboardInterrupt`, and `SystemExit` re-raised after cleanup; resources released by `with` or `finally`?

### Type Safety
- [ ] Every new or touched function fully annotated, return type included; no bare `list`/`dict`?
- [ ] No `Any`, no `cast`, and no checker suppression without a comment proving the shape; each suppression rule-scoped and in the project checker's syntax?
- [ ] External data (`json.loads`, request bodies, env vars, files, database rows) parsed by a schema before use, in strict mode?
- [ ] Closed unions matched exhaustively with `assert_never`?
- [ ] No loosened type-checker or ruff configuration in the diff (mode, rule levels, `exclude`, per-module overrides, `per-file-ignores`)?
- [ ] The type check passes on the diff; in gradual mode, on the touched files?

### Safety & Security
- [ ] No `eval`, `exec`, `pickle`/`marshal`/`shelve` on untrusted data, no `yaml.load` without `SafeLoader`?
- [ ] SQL built with parameters or a query builder, never f-strings or `%` formatting?
- [ ] `subprocess` calls take an argument list without `shell=True`, with `check=True` and a `timeout`?
- [ ] Paths from input resolved and checked against a base directory; archives extracted with a filter?
- [ ] Templates rendered with autoescape on; no `Markup`/`mark_safe` on untrusted text?
- [ ] No `verify=False`, no secret in source, logs, or exception messages?
- [ ] Change touches TLS, key exchange, signatures, encryption, tokens, or a package that provides them: no classical-only package added, no `set_ecdh_curve`/`set_groups` call that drops the hybrid group, every remaining `PQC gap` reported ([toolchain.md](toolchain.md#post-quantum-cryptography))?

### Testing
- [ ] No `skip`, non-strict `xfail`, or `-k` filter left in tests or CI?
- [ ] Mocks bound to a spec; snapshot changes reviewed line by line?

### Formatting
- 🔵 NITPICK formatting findings are fixed by running the project's formatter (`ruff format`, or `black`).

## Modern Language Review

Flag 🟢 SUGGESTION where a feature allowed by `requires-python` replaces a workaround ([Typing Features by Version](toolchain.md#typing-features-by-version)): `X | None` instead of `Optional[X]`, built-in generics (`list[str]`) instead of `typing.List`, `collections.abc` protocols, `match` over `isinstance` ladders, `Self`, `assert_never`, `StrEnum`, `asyncio.TaskGroup` and `asyncio.timeout` instead of `gather` plus `wait_for`, type parameter syntax instead of `TypeVar`, `@override`, `TypeIs` instead of `TypeGuard`, `warnings.deprecated`, `itertools.batched`, `tomllib`, `pathlib`. Respect the version policy — never suggest a feature the declared floor does not support.

## Python-Specific Review Points

### Unvalidated Casts

```python
# 🔴 CRITICAL: the cast lies about the runtime shape, and no tool reports it
# ❌ BAD
user = cast("User", json.loads(payload))

# ✅ GOOD
user = User.model_validate_json(payload)
```

### Dropped Coroutines and Tasks

```python
# 🔴 CRITICAL: the first never runs, the second can be garbage-collected mid-flight
# ❌ BAD
save(item)
asyncio.create_task(notify(item))

# ✅ GOOD
async with asyncio.TaskGroup() as group:
    group.create_task(save(item))
    group.create_task(notify(item))
```

### Exhaustiveness

```python
# 🟡 IMPORTANT: a new variant silently falls through
# ❌ BAD
def label(state: PaymentState) -> str:
    if isinstance(state, Paid):
        return "Paid"
    return "Awaiting payment"

# ✅ GOOD
def label(state: PaymentState) -> str:
    match state:
        case Paid():
            return "Paid"
        case Pending():
            return "Awaiting payment"
        case _:
            assert_never(state)
```

### Swallowed Errors

```python
# 🟡 IMPORTANT: every failure, a cancelled task included, looks like "no result"
# ❌ BAD
try:
    return load(path)
except:
    return None

# ✅ GOOD
try:
    return load(path)
except FileNotFoundError:
    return None
```

### Comment Hygiene

```python
# 🟢 SUGGESTION: Redundant comment and a docstring that repeats the signature
# ❌ BAD
# Increment the retry counter by one.
retry_count += 1

def add(a: int, b: int) -> int:
    """Add two numbers.

    Args:
        a (int): The first number.
        b (int): The second number.
    """
    return a + b

# ✅ GOOD
retry_count += 1

def add(a: int, b: int) -> int:
    """Add two amounts in minor units, saturating at `MAX_AMOUNT`."""
    return min(a + b, MAX_AMOUNT)
```

## Tools

```bash
<run> basedpyright             # Type check (or the configured checker: pyright, mypy, ty check, pyrefly check)
<run> ruff check               # Lint
<run> ruff format --check      # Formatting
<run> deptry .                 # Unused, missing, and transitive dependencies (when configured)
<run> pyright --verifytypes <package> --ignoreexternal   # Public type completeness (libraries)
```

The language server answers review questions without a run: hover for an inferred type, find references for the callers of a changed signature ([toolchain.md](toolchain.md#language-server)).
