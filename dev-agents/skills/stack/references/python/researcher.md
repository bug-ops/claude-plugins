# Python — Researcher Rules

Covers gradual mode as well; the typing health signals apply to every dependency, since an untyped one leaks `Any` into typed code.

## Off-Limits Files

Never edit `pyproject.toml`, any lockfile, `requirements*.txt` or constraints files, `uv.toml`, `.python-version`, type-checker and lint configs, source files, or CI workflows — not even to bump a dependency version.

## Dependency Monitoring Commands

Use the project's package manager (see `toolchain.md`); with uv, pass `--frozen` so a read never rewrites the lockfile:

```bash
uv tree --frozen --outdated --depth 1        # direct dependencies behind their latest release (poetry show --outdated, pdm outdated)
uv audit --frozen                            # advisories from OSV for the locked versions (experimental in uv 0.13)
uv audit --frozen --no-dev                   # runtime-only exposure
osv-scanner scan source -r .                 # OSV / GHSA cross-check of every lockfile in the repo
uv tree --frozen --invert --package <pkg>    # who pulls a package in
uv pip show <pkg>                            # installed version and its requirements
curl -s https://pypi.org/pypi/<pkg>/json | jq '.info | {version, requires_python, yanked, yanked_reason}'
curl -s -H 'Accept: application/vnd.pypi.simple.v1+json' https://pypi.org/simple/<pkg>/ \
  | jq '{status: ."project-status".status, versions: .versions[-5:], last: .files[-1] | {filename, "upload-time", yanked}}'
```

Post-quantum readiness: the commands in [toolchain.md](toolchain.md#post-quantum-cryptography) show the interpreter's OpenSSL, the key-exchange and signature call sites, and the classical-only packages in the tree.

Pins made for an old advisory (`[tool.uv] constraint-dependencies` and `override-dependencies`, an upper cap in `[project].dependencies`) are findings once the upstream fix is released — the pin can go.

## Sources

| Need | Source |
|------|--------|
| Versions, metadata, yanked files, project status | pypi.org, JSON API `https://pypi.org/pypi/<pkg>/json`, Simple API `https://pypi.org/simple/<pkg>/` |
| Download counts | `https://pypistats.org/api/packages/<pkg>/recent` (rate-limited), ClickPy |
| Advisories | PyPA Advisory Database (`PYSEC-*`), GitHub Advisory Database (pip ecosystem), OSV, NVD |
| Supply-chain signals | Socket, deps.dev, OpenSSF Scorecard, PyPI attestations and Trusted Publisher marks on the release files |
| Wheel coverage | the file list of a release on PyPI: platform tags, Python versions, `abi3`, free-threaded (`cp3XXt`) wheels |
| Typing status | `py.typed` inside the wheel, the `Typing :: Typed` classifier, the `stubs/` directory of typeshed for `types-*` packages |
| Language and runtime evolution | "What's New in Python", PEPs, the release schedule and end-of-life dates in the Python Developer's Guide, the typing specification and its conformance results |
| Tooling evolution | release notes of uv, ruff, and the project's type checker |
| Post-quantum support of a runtime or package | `ssl` and `hashlib` docs (version-added notes), the OpenSSL version in the release notes of python.org installers and python-build-standalone, the `cryptography` changelog, the package's changelog and upstream tracking issue |

## Environment Survey

- **Declared in**: `requires-python` and the `Programming Language :: Python` classifiers in `pyproject.toml`, `.python-version`, `target-version` (ruff), `pythonVersion`/`python_version` (type checker), the CI matrix, `cibuildwheel` build selectors, `python:*` and `ghcr.io/astral-sh/uv` images, the runtime setting of the hosting platform.
- **Sources**: `https://peps.python.org/api/release-cycle.json` (status, first release, end of life per line), "What's New in Python", GitHub releases of `astral-sh/uv` and `astral-sh/ruff`.
- **Support windows**: one release a year, in October; two years of bug fixes, then security fixes only, until five years after the release. A `security` line gets no binary installers.
- **Floor policy**: published distributions support every line that is not end of life, and the floor moves up when a line ends in October. Some ecosystems drop lines earlier (scientific Python: about three years, SPEC 0), and their packages then block the old floor. Applications run one version: the newest one that all dependencies ship wheels for. Raising the floor of a published distribution is a breaking change by this plugin's rule, although installers fall back to the last compatible release.
- **What a raise unlocks**: [Typing Features by Version](toolchain.md#typing-features-by-version), the backport packages in the reverse list below, `sys.version_info` branches that become dead, and the code ruff would rewrite at the higher target (below).
- **New line**: wheels of the compiled dependencies for the new `cp3XX` tag decide when it can be added; the modules and deprecations removed in the release are in its "What's New".
- **Tooling**: uv, ruff, the type checker, pytest, the build backend, pre-commit hook revisions.

```bash
rg -n 'requires-python|target-version|python_?[vV]ersion|Programming Language :: Python ::' -g 'pyproject.toml' -g '*.cfg' -g '*.ini' -g 'pyrightconfig.json'
curl -s https://peps.python.org/api/release-cycle.json | jq -r 'to_entries[] | "\(.key) \(.value.status) \(.value.first_release) \(.value.end_of_life)"' | head -9
uvx ruff check --isolated --no-cache --select UP --target-version py3XX --statistics .            # compare the counts at the current and the higher floor
rg -n 'sys\.version_info|typing_extensions'                                                      # compatibility code
uv run --isolated --python 3.XX <test command>                                                   # trial run, in a scratch clone
```

A project without `[build-system]` is not installed by `uv run`: set `PYTHONPATH` to its source root for the trial.

## Package Health Signals

- Last release date, commit activity, maintainer count (bus factor), issue and PR response time
- Yanked versions; a `project-status` of `archived`, `deprecated`, or `quarantined`; an archived repository
- Types: `py.typed` shipped, a `types-*` stub package that lags the library, or no types at all; for a typed package, whether its public API is completely annotated (`pyright --verifytypes`)
- Distribution: wheels for every platform and Python version the project targets, or a source distribution only (a build at install time runs the build backend and may need a compiler)
- `requires-python` of the update vs the project's floor — a raised floor is a blocker or a breaking change for the project
- Upper caps on shared dependencies that will block the project's resolver
- Trusted Publishing and attestations present or absent
- Transitive dependency count and install size
- Download trend as an adoption signal, never as the only one

## Update Priority Triggers

| Trigger | Priority |
|---------|----------|
| Advisory (`PYSEC`, GHSA) for a locked version in a runtime dependency | Immediate (P0/P1) |
| Malicious-version, quarantine, or compromised-maintainer report for any locked package | Immediate (P0) |
| Deployed interpreter linked to OpenSSL below 3.5, or a `set_ecdh_curve`/`set_groups` call that drops `X25519MLKEM768` | `pqc` issue (P1) |
| Token, signature, or certificate package with classical algorithms only (`python-jose`, `ecdsa`, `rsa`, `PyNaCl`; `PyJWT`, `joserfc`, `Authlib` used with asymmetric algorithms) | `pqc` issue (P2) |
| Advisory only in a dev dependency not reachable at runtime | Next PR (P2) |
| Locked version yanked; direct dependency archived or deprecated | Next PR or backlog (P2/P3), with the suggested successor |
| Untyped direct dependency with a typed successor or a stub package available | Backlog (P3/P4) |

Version notes: versions follow PEP 440, and many packages use calendar versions or their own policy rather than semver — read the changelog, not the number. For `0.x` packages a minor bump is breaking. `types-*` versions track the library's version, with the last component a stub revision that can break the type check on its own. Pre-releases are skipped unless requested. Compare locked versions, not declared ranges.

## Dependency Functionality Coverage — Python Examples

**New API sources**: the changelog and the `versionadded`, `versionchanged`, and `deprecated` notes in the package's documentation. Calls the locked version already deprecates show up in a test run with `-W error::DeprecationWarning -W error::PendingDeprecationWarning` and as `reportDeprecated` in pyright and basedpyright.

- Schema libraries (pydantic, msgspec, attrs with cattrs): `TypeAdapter`, discriminated unions, strict mode, and `model_validate_json` replacing `json.loads` plus hand-written checks
- `httpx`: timeouts, limits, transports, and `MockTransport` replacing hand-rolled wrappers and patches
- ORMs and query builders (SQLAlchemy 2 with `Mapped[...]`, Django ORM): transactions, bulk operations, typed queries the project reimplements
- Framework features (FastAPI dependencies and lifespan, Django middleware and signals, Typer and Click option types)
- Loggers (`logging`, structlog): bound context and processors replacing string concatenation
- pytest: fixtures, `parametrize`, `tmp_path`, `monkeypatch`, and native subtests replacing custom helpers
- The reverse: packages replaced by the standard library — `tomllib` (tomli), `zoneinfo` (pytz), `importlib.metadata` and `importlib.resources` (pkg_resources), `asyncio.timeout` (async-timeout), `ExceptionGroup` (exceptiongroup), `itertools.batched`, `typing` names (typing_extensions), `compression.zstd` (zstandard) — check against `requires-python`

## Python Research Topics

- Type-level techniques: `Protocol`, `NewType`, `TypeIs`, `ReadOnly` and closed `TypedDict`, type parameter defaults, `@override`, `dataclass_transform`, `TypeForm`
- Type checkers and tooling: ty, pyrefly, basedpyright, pyright, and mypy against the typing specification's conformance suite; ruff rule sets; uv workspaces and `uv audit`
- Packaging: `pylock.toml` (PEP 751), dependency groups (PEP 735), Trusted Publishing and attestations (PEP 740), license expressions (PEP 639)
- Runtime: the free-threaded build, the JIT, subinterpreters (`InterpreterPoolExecutor`), `lazy import`
- Performance: the sampling profiler (`profiling.sampling`), async servers, native extensions (PyO3 with maturin, Cython), vectorization
- Ecosystem cleanup: dependencies replaceable by the standard library or lighter packages

## Reference Projects

Same tech stack first: Python projects in the domain, found through PyPI search and classifiers, GitHub topics, and the dependents of the project's key packages.

## Vulnerability Classes Common in Python

- Unsafe deserialization: `pickle`, `marshal`, `shelve`, `yaml.load`, and loaders built on pickle (`joblib.load`, `numpy.load(allow_pickle=True)`, `torch.load(weights_only=False)`) on untrusted data
- Code and template injection: `eval`/`exec`, `str.format` with a user-controlled format string, Jinja2 templates built from user input or rendered with autoescape off
- Command injection through `subprocess` with `shell=True`, `os.system`, or `os.popen`
- SQL injection through f-strings, `%` formatting, and raw-query escape hatches of an ORM
- Path traversal in `os.path.join` with an absolute component, archive extraction, upload handling, and file-serving helpers
- SSRF through server-side `requests`/`httpx` calls to user-supplied URLs, including followed redirects
- XML external entities and entity expansion in `xml.etree` and `lxml` parsers
- Denial of service through parsing: backtracking regular expressions (`re` has no timeout), deeply nested JSON, decompression bombs, multipart bodies
- Debug modes in production: the Werkzeug debugger, Django `DEBUG = True`
- Supply chain: malicious versions, build scripts of source distributions, typosquatting, names invented by a code assistant and registered by an attacker, dependency confusion between a private and the public index
