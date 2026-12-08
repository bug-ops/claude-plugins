# Python — Security & Maintenance Rules

Applies to typed and gradual mode alike; in gradual mode every type-system item below also needs the type check on the files in scope.

## Dependency Security

### Advisory audit

Run the dependency audit from `toolchain.md` for the project's manager. `uv audit --locked` reads `uv.lock` and queries OSV; scope it to what ships when triaging with `--no-dev`. `pip-audit` reads an environment, a requirements file (`-r`), or a `pylock.toml` (`--locked .`), not `uv.lock` or `poetry.lock`: export first (`uv export --frozen --format pylock.toml -o pylock.toml`). `osv-scanner scan source -r .` cross-checks every lockfile in the repo (`uv.lock`, `poetry.lock`, `pdm.lock`, `Pipfile.lock`, `requirements.txt`) against OSV, including GHSA.

### Install policy

A source distribution runs its build backend, arbitrary code, on every install; wheels do not. Install from the lockfile with hashes, prefer wheels, and delay brand-new releases.

```toml
# pyproject.toml (uv)
[tool.uv]
exclude-newer = "7 days"      # skip releases younger than a week, the window in which most hijacked versions are caught
no-build = true                # wheels only for dependencies; first-party packages are still built
```

`no-build-package = ["<name>"]` narrows the ban when one dependency ships no wheel. With pip: `pip install --require-hashes --only-binary :all: -r requirements.txt`. Install in CI with the locked mode (`uv sync --locked`, `poetry sync`, `pdm sync --clean`, `pipenv install --deploy`) so the lockfile cannot drift.

### License and source policy

No manager ships a license gate; enforce an allowlist in CI with `pip-licenses --allow-only "<licenses>"` or `osv-scanner --licenses`. Private packages come from a named index that only they may use (`[[tool.uv.index]]` with `explicit = true` plus a `[tool.uv.sources]` entry); uv's default `index-strategy = "first-index"` stops at the first index that has a name. pip's `--extra-index-url` picks the highest version across all indexes, which is the dependency-confusion vector: use one index or a proxy that pins the scope.

### Outdated dependencies

```bash
uv tree --outdated --depth 1          # direct dependencies with a newer release
uv lock --upgrade-package <name>      # move one package; review its changelog first
```

Apply updates with the project's manager, never by hand-editing the lockfile; commit the lockfile.

## Unsafe Code Management

Escape hatches in this profile: `Any`, `cast`, and checker suppressions on unvalidated data; `eval`, `exec`, and `compile` on text; `pickle`, `marshal`, `shelve`, and `dill` (loading is code execution); `yaml.load` without `SafeLoader`; `ctypes`, `cffi`, and C extensions; `subprocess` with `shell=True`; `importlib.import_module` and `__import__` of computed names; `markupsafe.Markup` and Django's `mark_safe`. Each one carries the reason comment from `toolchain.md` and sits behind a narrow, typed wrapper.

```python
def load_plugin(name: PluginName) -> Plugin:
    """The only dynamic import; `PluginName` is created from the registry of allowed names."""
    module = importlib.import_module(f"shop.plugins.{name}")
    return Plugin.from_module(module)
```

**Measure the footprint:** `<run> ruff check --select S,ANN401,PGH003 --statistics` counts the security rules, explicit `Any`, and blanket suppressions; `rg -n --type py "cast\(|: Any\b|# type: ignore|# pyright: ignore|\beval\(|\bexec\(|pickle\.|shell=True"` finds the rest.

## Input Validation

```python
from typing import Annotated, ClassVar

from pydantic import BaseModel, ConfigDict, Field, SecretStr


class UserInput(BaseModel):
    model_config: ClassVar[ConfigDict] = ConfigDict(strict=True, frozen=True, extra="forbid")

    email: Annotated[str, Field(max_length=254, pattern=r"^[^@\s]+@[^@\s]+$")]
    password: Annotated[SecretStr, Field(min_length=8, max_length=128)]


def parse_user_input(body: bytes) -> UserInput:
    return UserInput.model_validate_json(body)
```

`strict=True` stops silent coercion (`"1"` to `1`), `extra="forbid"` rejects unknown fields (mass assignment), and `SecretStr` keeps the value out of `repr` and logs. msgspec `Struct`s or attrs with cattrs are equivalent; use the one the project has. Cap request bodies at the server or framework layer.

## SQL Injection Prevention

```python
# ❌ DANGEROUS
cursor.execute(f"SELECT * FROM users WHERE id = '{user_id}'")
session.execute(text(f"SELECT * FROM users WHERE id = '{user_id}'"))

# ✅ SAFE: parameterized query
cursor.execute("SELECT * FROM users WHERE id = %s", (user_id,))
session.execute(text("SELECT * FROM users WHERE id = :id"), {"id": user_id})
```

The type checker can enforce it: a query parameter annotated `LiteralString` (as in psycopg 3 and the typeshed stubs for `sqlite3`) rejects any string built from input.

```python
class Cursor(Protocol):
    def execute(self, sql: LiteralString, parameters: Sequence[object] = ..., /) -> object: ...
```

## Command Injection Prevention

```python
# ❌ DANGEROUS: the shell parses the string
subprocess.run(f"convert {file} out.png", shell=True)

# ✅ SAFE: no shell, discrete arguments, end of options marked, failure and hang handled
subprocess.run(["/usr/bin/convert", "--", str(file), "out.png"], check=True, timeout=30)
```

## Path Traversal Prevention

```python
from pathlib import Path

BASE_DIR = Path("/var/data")


def read_safe(filename: str) -> str:
    resolved = (BASE_DIR / Path(filename).name).resolve(strict=True)
    if not resolved.is_relative_to(BASE_DIR):
        msg = "path traversal attempt"
        raise PermissionError(msg)
    return resolved.read_text(encoding="utf-8")
```

Archives: `tarfile.extractall(path, filter="data")` (the default only from Python 3.14); `zipfile` members are checked the same way as paths before writing.

## Secrets Management

```python
# ❌ NEVER
API_KEY = "sk-1234567890abcdef"

# ✅ Validated once at startup, never at import time
from typing import ClassVar

from pydantic import SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config: ClassVar[SettingsConfigDict] = SettingsConfigDict(env_prefix="APP_", frozen=True)

    api_key: SecretStr


def load_settings() -> Settings:
    return Settings.model_validate({})
```

Secrets are `SecretStr` (or `SecretBytes`) and unwrapped with `get_secret_value()` at the single call that needs them. Never log a settings object, a request with its headers, or an exception that carries them; never commit `.env`. Tokens and ids come from `secrets` (`secrets.token_urlsafe`), never `random`; compare them with `hmac.compare_digest`.

## Password Hashing

```python
from argon2 import PasswordHasher
from argon2.exceptions import VerifyMismatchError

_hasher = PasswordHasher()  # argon2id


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(stored_hash: str, password: str) -> bool:
    try:
        return _hasher.verify(stored_hash, password)
    except VerifyMismatchError:
        return False
```

Without a native dependency, `hashlib.scrypt` with a random 16-byte salt is acceptable. `bcrypt` accepts 72 bytes at most (5.0+ raises on longer input, older versions truncate silently).

## Post-Quantum Cryptography

Runtime floors, libraries, and check commands: [toolchain.md](toolchain.md#post-quantum-cryptography). Closing a `PQC gap`, in order of preference:

1. Run on an interpreter that links OpenSSL 3.5 or newer (a current patch release, a uv-managed Python, or a Debian 13 / Alpine 3.22+ image) and remove every `set_ecdh_curve` call, `set_groups` list without `X25519MLKEM768`, and TLS 1.2 cap.
2. Move signing, verification, and key establishment to `cryptography` >= 48 (ML-KEM, ML-DSA) and tokens to `jwcrypto` with an `ML-DSA` algorithm; replace classical-only packages and servers whose TLS stack has no hybrid group.
3. When the library, the protocol, or the peer has no post-quantum path yet, keep the code working, keep the risk issue open with the upstream tracking link, and say so in the handoff.

Raising `requires-python` or a dependency floor is a breaking change for a published distribution: state it in the handoff.

## Error Handling Security

```python
# ❌ BAD: leaks which part failed
user = users.find(name)
if user is None:
    raise HTTPError(404, "user not found")
if not verify_password(user.password_hash, password):
    raise HTTPError(401, "wrong password")

# ✅ GOOD: one generic failure, the same work on both paths, details logged server-side
user = users.find(name)
ok = verify_password(user.password_hash if user else DUMMY_HASH, password)
if user is None or not ok:
    log.warning("login failed for %s", name)
    raise AuthenticationError
```

Production settings return no tracebacks (`DEBUG = False`, `debug=False`); the Werkzeug and Django debug pages execute code or expose settings.

## Checklist Additions

- [ ] Dependency audit clean for runtime dependencies; installs come from the lockfile with hashes
- [ ] Source builds of dependencies disabled or allowlisted; a release-age delay configured
- [ ] No secret in source, in `repr`, in logs, or in a committed `.env`
- [ ] Every escape hatch (`Any`, unvalidated `cast`, `eval`, `pickle`, `shell=True`, `yaml.load`) documented and wrapped
- [ ] The strict type check covers every module that parses external data
- [ ] Passwords hashed with argon2id (or scrypt); tokens from `secrets`, compared in constant time
- [ ] Interpreter links OpenSSL 3.5 or newer, no call drops the hybrid group, no classical-only crypto package in the runtime tree, and every remaining `PQC gap` has an open risk issue
- [ ] Ruff security rules on (`S`, `BLE`, `ASYNC`), with `banned-api` entries for the unsafe APIs the project forbids

## Tools

```bash
uv audit --locked                      # Advisories from OSV (see toolchain.md for other managers)
osv-scanner scan source -r .           # OSV / GHSA cross-check of every lockfile
<run> ruff check --select S            # Security rules (flake8-bandit)
<run> bandit -r src                    # Remaining bandit checks, when the repo configures it
uv tree --outdated --depth 1
```
