# Python Toolchain Profile

Covers CPython applications, services, CLIs, and libraries. Two modes, decided by the markers in `stack/SKILL.md`:

- **Typed mode** — the project configures a type checker. Its command is a gate of the same rank as the tests.
- **Gradual mode** — no type checker is configured. Code you write or touch is still fully annotated, and you type-check the files you touched (see Commands). The missing gate is a finding for the handoff, never a licence for untyped code; adding the configuration is its own task ([init.md](init.md#lint-baseline)).

PyO3 and maturin projects (`pyproject.toml` with the `maturin` build backend next to a `Cargo.toml`) are `rust,python`: the Rust sources follow the Rust profile, the Python package and its stubs follow this one.

## Project Facts

- **Manifest**: `pyproject.toml` (`[project]` metadata, `[build-system]`, tool tables); legacy `setup.py`/`setup.cfg`; applications without packaging use `requirements*.txt`.
- **Package manager and `<run>`**: the lockfile decides — `uv.lock` → uv (`<run>` is `uv run`), `poetry.lock` → Poetry (`poetry run`), `pdm.lock` → PDM (`pdm run`), `Pipfile.lock` → Pipenv (`pipenv run`), `[tool.hatch.envs]` → Hatch (`hatch run`); with `requirements*.txt` only, `<run>` is the virtual environment's `bin/` (`.venv/bin/pytest`). Use only that manager: never `pip install` into a managed project or into the system interpreter, never edit a lockfile by hand. `uv run` syncs the environment first; read-only roles pass `--no-sync`.
- **Workspaces**: `[tool.uv.workspace] members` with one `uv.lock` at the root; members depend on each other through `[tool.uv.sources] <name> = { workspace = true }`. Run a member with `uv run --package <name>`, everything with `--all-packages`.
- **Layout**: `src/<import_name>/` (tests run against the installed package) or a flat package directory; tests under `tests/`. A typed distribution ships `py.typed`.
- **Version policy**: `requires-python` is the floor. Never use syntax, a standard-library API, or a typing feature newer than it ([Typing Features by Version](#typing-features-by-version)). The checker's `pythonVersion`/`python_version` and ruff's `target-version` follow the floor. Raising `requires-python` of a published distribution is a breaking change.
- **Type checker**: the one the project configures — basedpyright (`[tool.basedpyright]`), pyright (`pyrightconfig.json`, `[tool.pyright]`), mypy (`mypy.ini`, `[tool.mypy]`), ty (`ty.toml`, `[tool.ty]`), or pyrefly (`pyrefly.toml`, `[tool.pyrefly]`). One checker is the gate; never loosen its configuration to make code pass ([Type Safety Policy](#type-safety-policy)).
- **Dependencies**: add with the project's manager (`uv add <pkg>`, `uv add --dev <pkg>`, `uv add --group <group> <pkg>`, `poetry add`, `pdm add`); runtime dependencies only for code that ships. Check the current version (context7 or PyPI) before adding one; prefer packages that ship `py.typed`, add the `types-*` stub package as a dev dependency when they do not.
- **Dependency APIs**: never call one from memory. Check the locked version (`uv pip show <pkg>`, the lockfile) and verify the signature through the language server (hover, go to definition) or in the installed source under the environment's `site-packages/<pkg>/`. When the type checker disagrees with your memory, the checker is right.

## Commands

Prefer the project's task runner (`justfile`, `Makefile`, `noxfile.py`, `tox.ini`, Hatch or PDM scripts, `[tool.poe.tasks]`); it encodes the CI setup. Defaults when none exists — run tools from the project environment through `<run>`, never from a global install or `uvx`, which does not see the project's packages:

| Purpose | Command |
|---------|---------|
| Install from the lockfile | `uv sync --locked` (`--all-packages` in a workspace); `poetry sync`; `pdm sync --clean`; `pipenv sync --dev`; `pip install --require-hashes -r requirements.txt` |
| Type check | `<run> basedpyright`, `<run> pyright`, `<run> mypy`, `<run> ty check`, or `<run> pyrefly check` — the configured checker, with no path arguments so its own `include` applies |
| Type check, gradual mode | the first installed of `basedpyright`, `pyright`, `ty check`, `pyrefly check`, with the files you touched as arguments; fix what your lines introduce, report the rest |
| Lint | `<run> ruff check` (flake8 or pylint when the repo configures those instead) |
| Format check / fix | `<run> ruff format --check` / `<run> ruff format` (black where configured) |
| Tests | `<run> pytest` (`python -m unittest` for unittest suites) |
| Doc tests | `<run> pytest --doctest-modules src` (when the repo configures doctests) |
| Build | `uv build`, `poetry build`, `pdm build`, `hatch build`, or `python -m build` |
| Dependency audit | `uv audit --locked` (uv 0.13+, experimental); `pip-audit` on the environment or `pip-audit -r requirements.txt`; `osv-scanner scan -L <lockfile>` |
| Outdated dependencies | `uv tree --outdated --depth 1`; `poetry show --outdated`; `pdm outdated`; `pip list --outdated` |
| Unused, missing, transitive dependencies | `<run> deptry .` (when configured) |
| Import contracts | `<run> lint-imports` (import-linter, when configured) |
| Package check | `twine check dist/*`, `check-wheel-contents dist/*.whl` |
| Public API breakage | `griffe check <package> -a <last-release-tag>` (when available); `<run> pyright --verifytypes <package> --ignoreexternal` for type completeness |

**Quick check set** (while editing): `<run> ruff check <files>`, the type check, and `<run> pytest <test files or directory of the touched package>`, narrowed with `-k <name>` while one test is in focus.

**Full check suite** (once, on the final code before handoff; must match CI): format check, lint, type check, tests, doc tests when configured, build when the distribution is published. When the CI workflow runs other commands, extras, or env vars, use those exactly.

## Documentation Conventions

- Every public module, class, function, and method gets a docstring that explains *what* and *why*, in the project's convention (Google, NumPy, or reST; ruff `D` rules with `[tool.ruff.lint.pydocstyle] convention`).
- Types live in the annotations, never repeated in the docstring.
- `Raises:` lists the exceptions callers handle; non-trivial public APIs include a doctest example (`>>>`).
- Module overview: the module docstring; the package overview in `__init__.py`.
- `Protocol` and abstract-class docs state the contract: what implementors guarantee, what callers may assume.
- Doc gate: `sphinx-build -W -n` or `mkdocs build --strict` when the repo builds docs; otherwise the doc tests and the `D` rules the repo selects.

## Markers and Comment Syntax

- Line comments: `# TODO(#123): ...`, `# TODO(review): ...`, `# ASSUMPTION: ...`.
- Type-system escape hatches (`Any`, `cast`, a checker suppression) carry a reason: see [Type Safety Policy](#type-safety-policy).
- Lint suppressions name the rule and the reason: `# noqa: S603  # <reason>` on the line; never a bare `# noqa`, never a file-level `# ruff: noqa`.
- Coverage and security exclusions carry a reason too: `# pragma: no cover  # <reason>`, `# nosec B603  # <reason>`.

## Type Safety Policy

The type-checker and ruff baseline lives in [init.md](init.md#lint-baseline). Coding rules that follow from it:

- **Annotations are mandatory**: every function you write or touch has annotated parameters and a return type. An unannotated function is `Any` in and out, which switches the checker off for all of its callers.
- **`Any` is contagious**: explicit `Any` only where a dependency forces it, at the narrowest scope, with a reason comment. An untyped dependency gets one typed wrapper module (or a stub package), so `Any` and `Unknown` stop at that boundary. A value of unknown shape is `object`, then narrowed.
- **`cast` is a claim, not a check**: nothing verifies `cast(T, value)`, and no tool flags `cast("User", json.loads(raw))`. A `cast` carries a comment naming the runtime check that makes it true; external data goes through a schema instead.
- **Suppression**: only the project checker's own rule-scoped comment, on the one line, with a reason — `# pyright: ignore[reportArgumentType]  # <reason>` (pyright, basedpyright), `# type: ignore[arg-type]  # <reason>` (mypy), `# ty: ignore[invalid-argument-type]  # <reason>`, `# pyrefly: ignore[bad-argument-type]  # <reason>`. Forbidden: a bare `# type: ignore`, a file-level directive that lowers checking (`# pyright: basic`, `# mypy: ignore-errors`, `# pyrefly: ignore-errors`), `@no_type_check`. Checkers ignore each other's comments, so a second checker's comment on the line is noise. A suppression you meet in code you change gets a rule and a reason, never a copy.
- **Unused suppressions fail**: the baseline turns on the unused-suppression rule of each checker and `RUF100` for `# noqa`; delete the comment when it is reported.
- **Runtime boundary**: annotations are not enforced at runtime. Each trust boundary parses external data into typed values with the project's schema library, strict and with unknown fields rejected; inside the boundary, values are not re-validated.
- **Configuration only gets stricter**: never lower the mode, switch a rule off, widen `exclude`, or add a per-module override to make code pass. Legacy code that cannot pass yet sits in the checker's baseline file (`basedpyright --writebaseline`) or a per-module override with a linked issue; new modules never join it.
- **Stubs**: `types-*` packages as dev dependencies, declared like any other; never `mypy --install-types` and never a global `ignore_missing_imports`.
- **API bans**: when a bug class is "called API X where Y was required" (naive `datetime.utcnow`, `os.system`, an unsafe deserializer), the structural fix is a ruff `banned-api` entry (`TID251`) under `[tool.ruff.lint.flake8-tidy-imports.banned-api]` with `msg = "<why> (#issue); use <replacement>"`.

## Typing Features by Version

Use a row only when `requires-python` is at or above it. A typing name from a later row comes from `typing_extensions` when that is a declared dependency; syntax has no backport.

| Floor | Adds |
|-------|------|
| 3.10 | `X \| Y` unions, `match`, `ParamSpec`, `TypeAlias`, `TypeGuard`, dataclass `slots=True` and `kw_only=True` |
| 3.11 | `Self`, `LiteralString`, `Never`, `assert_never`, `assert_type`, `reveal_type`, `Required`/`NotRequired`, `TypeVarTuple`, `dataclass_transform`, `StrEnum`, `ExceptionGroup` and `except*`, `asyncio.TaskGroup`, `asyncio.timeout`, `tomllib` |
| 3.12 | Type parameter syntax (`class Box[T]`, `def first[T](...)`, `type Alias = ...`), `@override`, `Unpack[TypedDict]` for `**kwargs`, `itertools.batched` |
| 3.13 | Type parameter defaults, `TypeIs`, `ReadOnly`, `warnings.deprecated`, `copy.replace` |
| 3.14 | Deferred evaluation of annotations (forward references without quotes or `from __future__ import annotations`), `annotationlib`, template strings, the free-threaded build as a supported target |
| 3.15 | Closed `TypedDict` (`closed=True`, `extra_items=`), `TypeForm`, `@disjoint_base`, the `sentinel` builtin, `frozendict`, `lazy import`, the `profiling` package |

Python 3.10 reached end of life in October 2026; 3.11 is the oldest supported release. Below 3.14, a module that already has `from __future__ import annotations` keeps it.

## Language Server

Python form of the language-server rule in `stack/SKILL.md`. `.py` and `.pyi` files go through `scripts/python-lsp.sh`.

- **Server**: the checker the project configures, so the diagnostics match the gate: `[tool.basedpyright]` → `basedpyright-langserver`; `pyrightconfig.json` or `[tool.pyright]` → `pyright-langserver`; `ty.toml` or `[tool.ty]` → `ty server`; `pyrefly.toml` or `[tool.pyrefly]` → `pyrefly lsp`. Otherwise the first installed of basedpyright, pyright, ty, pyrefly. `DEV_AGENTS_PYTHON_LSP=<name>` overrides the choice; a fallback to another server is reported on stderr.
- **mypy projects**: mypy has no language server, so the server above is advisory there and can disagree with the gate; `<run> mypy` decides.
- **Environment**: the launcher puts the project's `.venv` (or `venv`) first on `PATH` and sets `VIRTUAL_ENV`: imports resolve against the project's packages, and a checker pinned as a dev dependency wins over a global install. An environment kept elsewhere (Poetry's cache, Hatch environments) is not found; unresolved-import diagnostics for installed packages then mean a wrong interpreter, which `<run> python -c "import <pkg>"` confirms.
- **What to ask**: hover on an expression for its inferred type (`Any`, `Unknown`, or a partially unknown type is a hole the gate also reports); hover on a dependency call for the signature of the installed version; go to definition into `site-packages` or the stub before relying on an API; find references before changing a signature, a dataclass field, or a `Protocol` member; go to implementation on a `Protocol` or abstract method.
- **Limits**: the server analyses the files it has open, so a changed signature can break callers it never reports; ruff findings are not part of its diagnostics. The commands above stay the gate.

## Post-Quantum Cryptography

Python forms of the post-quantum rule in `stack/SKILL.md`. Versions are those of December 2026; check the current ones before you rely on them.

- **Runtime floor**: post-quantum algorithms come from the OpenSSL the interpreter links, 3.5 or newer; the Python version alone does not tell. python.org installers link it from 3.13.16 and 3.14.6 and in every 3.15 (3.12 stays on 3.0). uv-managed Pythons link 3.5 for every version. Docker `python:*` images on Debian 13 (the default and `-slim` tags) and Alpine 3.22+ have it, `-bookworm` tags do not. A distribution's Python follows the distribution (3.5 from Debian 13, Ubuntu 25.10, Fedora 43, RHEL 10.1).
- **TLS**: `ssl.create_default_context()` takes OpenSSL's group list; from 3.5 it prefers the hybrid `X25519MLKEM768`, for clients and servers, in TLS 1.3 only. `SSLContext.set_ecdh_curve(...)` replaces the whole list with one curve (on clients too), and a `set_groups(...)` list without `X25519MLKEM768` or a TLS 1.2 cap (`maximum_version`) turns the hybrid off. `set_ciphers` does not affect it.
- **Reading the result**: Python 3.15 adds `SSLContext.set_groups`, `SSLSocket.group()`, and `server_sigalg()`/`client_sigalg()`. Below 3.15 the standard library cannot report the negotiated group: use the handshake checks in `stack/SKILL.md`.
- **Libraries on the interpreter's `ssl`**: `requests`, `urllib3`, `httpx`, `aiohttp`, `websockets`, `uvicorn`, `gunicorn`, `hypercorn`, `redis`, `pymongo`, and `botocore` follow the linked OpenSSL.
- **Own TLS stacks**: `grpcio` >= 1.83.0 offers the hybrid by default; the `psycopg-binary`, `psycopg2-binary`, and `confluent-kafka` wheels bundle OpenSSL 3.5; `pyOpenSSL` uses the OpenSSL inside the `cryptography` wheel. `granian` (rustls with `ring`) and `awscrt` on macOS (TLS 1.2) have no post-quantum key exchange.
- **Primitives outside TLS**: `cryptography` >= 48 for ML-KEM-768/1024 and ML-DSA-44/65/87 (`hazmat.primitives.asymmetric.mlkem`, `mldsa`); ML-DSA certificates from 49, chain verification from 50. It has no SLH-DSA; `pycryptodome` >= 4.6 does, as new and unaudited code.
- **Tokens**: `jwcrypto` >= 1.5.9 signs with `ML-DSA-44`, `ML-DSA-65`, and `ML-DSA-87` on `cryptography` >= 48. `PyJWT`, `joserfc`, `Authlib`, and `python-jose` have classical algorithms only. `HS256` is symmetric and not a gap.
- **SSH**: `paramiko` >= 5.1.0 and `asyncssh` >= 2.24.0 negotiate `mlkem768x25519-sha256` when `cryptography` >= 48 is installed; host and user keys stay classical.
- **Classical-only packages**: `python-jose`, `ecdsa`, `rsa` (archived), `PyNaCl`. Not for production: `liboqs-python`, `kyber-py`, `dilithium-py`. The PyPI name `oqs` is an unrelated package.

```bash
<run> python -c "import ssl; print(ssl.OPENSSL_VERSION)"     # 3.5 or newer, in the interpreter that runs the service
rg -n --type py "set_ecdh_curve|set_groups|maximum_version|TLSv1_2|generate_private_key|Ed25519PrivateKey|X25519PrivateKey|RS256|ES256|PS256|EdDSA"
uv tree --invert --package <package>                         # for each classical-only package above (pipdeptree -r -p <package> without uv)
```

## Knowledge Skills

None. Verify newer language and typing features against `requires-python` and the table above, and dependency APIs against the installed version.
