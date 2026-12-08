# Python — Security Audit Checklist

Language checklist for the `security-audit` protocol; section numbers match the protocol. Covers CPython applications, services, CLIs, and libraries, in typed and gradual mode. Read-only scope covers source files, `pyproject.toml`, lockfiles, and index configuration (`uv.toml`, `pip.conf`, `.pypirc`); syncing a scratch clone from the lockfile, type-checking, linting, and running the tests are allowed. Extra reference frameworks: the OWASP Cheat Sheet Series, the security considerations page of the standard library docs, the security guide of the project's framework (Django, FastAPI, Flask). `<run>` is the project's runner from `toolchain.md`; with uv pass `--no-sync` to `uv run` and `--frozen` to `uv tree` and `uv audit`. Exclude `.venv/`, build output, and vendored packages from every search.

## 1. Dependency Vulnerabilities

```bash
uv audit --frozen --no-dev                   # OSV advisories for runtime dependencies; drop --no-dev for the full tree
osv-scanner scan source -r .                 # OSV + GHSA across all lockfiles
uv tree --frozen --outdated --depth 1        # direct deps behind latest
uv tree --frozen --invert --package <pkg>    # who pulls a vulnerable transitive in
```

Other managers: `pip-audit` on the environment or `pip-audit -r requirements.txt` (see `toolchain.md`).

- **Matched advisories** — record the `PYSEC` or GHSA id (and CVE). Report hits in dev groups separately at lower severity; build and test tooling still runs on CI machines with secrets.
- **Yanked and withdrawn** — a locked version that is yanked on PyPI, or a project whose status is `archived` or `quarantined`.
- **Unmaintained** — no release and open security issues for years.
- **Vendored copies** — packages copied into the tree (`_vendor/`, `vendor/`, `third_party/`) are invisible to every scanner: identify the version and check its advisories by hand.
- **Pins that hold a vulnerable version** — `constraint-dependencies`, `override-dependencies`, an exact pin, or an upper cap that keeps the patched release out is itself a finding.
- **Interpreter** — an end-of-life Python in the Docker image, the CI matrix, or as the only tested version gets no security fixes, and neither do the libraries it bundles.
- **Licenses** — no built-in gate; check the project's license tool (`pip-licenses`, `osv-scanner --licenses`).

## 2. Unsafe and Escape-Hatch Code (`unsafe`)

```bash
rg -n --type py "\bAny\b|\bcast\(|# type: ignore|# pyright: ignore|# ty: ignore|# pyrefly: ignore|no_type_check"
rg -n --type py "\beval\(|\bexec\(|\bcompile\(|__import__\(|import_module\(|pickle\.|marshal\.|shelve\.|dill\.|yaml\.(load|unsafe_load)\(|ctypes|cffi|shell=True|os\.system\(|os\.popen\("
<run> ruff check --select S,PGH003,ANN401 --statistics --exit-zero
```

- **Undocumented bypass** — `Any`, `cast` on external data, checker suppressions, `# noqa: S...`, and `# nosec` without the reason comment from `toolchain.md`. A `cast` on `json.loads`, `response.json()`, a request body, or a database row is type confusion: downstream code trusts a shape nothing checked.
- **Unchecked modules on the request path** — a module that parses external input and sits outside the type check (excluded, overridden, or the whole project in gradual mode) has no static evidence at all; list the paths.
- **Dynamic evaluation** — `eval`, `exec`, `compile` on input; `importlib.import_module`, `__import__`, or `getattr(module, name)` with a name from input; `str.format` and `format_map` with a user-controlled format string (it reads attributes: `{0.__class__.__init__.__globals__}`). A restricted `__builtins__` is not a sandbox. `ast.literal_eval` evaluates literals only, but can exhaust memory or the stack on large input.
- **Deserialization that executes code** — `pickle`, `marshal`, `shelve`, `dill`, `jsonpickle`, `yaml.load` without `SafeLoader`, and loaders built on pickle (`joblib.load`, `numpy.load(allow_pickle=True)`, `torch.load(weights_only=False)`), including pickled payloads in caches and task queues.
- **Native code** — `ctypes`, `cffi`, and compiled extensions: buffers and lengths from input reaching native code; `ctypes` calls without `argtypes`.
- **HTML escape hatches** — `Markup`, `mark_safe`, `|safe`, `autoescape=False`; covered under §9 XSS.

## 3. Secrets and Sensitive Data

```bash
rg -n -i "api[_-]?key|secret|password|passwd|token|BEGIN (RSA|EC|OPENSSH) PRIVATE KEY" --type py
rg -n --hidden -i "secret_key|database_url|://[^/@ ]+:[^/@ ]+@" -g '*.{toml,cfg,ini,yml,yaml,json,txt,env}' -g '!.venv' -g '!.git'
```

- **Secrets in source and settings** — Django `SECRET_KEY`, Flask `secret_key`, connection strings with passwords, a default on a settings field (`api_key: str = "sk-..."`), a committed `.env`, index URLs with embedded credentials in `pyproject.toml`, `uv.toml`, `pip.conf`, or `requirements*.txt`.
- **Secrets in logs and errors** — logging a settings object, request headers (`Authorization`, `Cookie`), or a model whose secret is a plain `str` rather than `SecretStr`; exception messages that carry a DSN or a URL with a token; error reporters that capture local variables of every frame; debug pages.
- **Published packages** — list what ships (`tar tzf dist/*.tar.gz`, `unzip -l dist/*.whl`): `.env`, keys, or fixtures with credentials in the source distribution or wheel are leaks. Several build backends put every tracked file into the source distribution unless told otherwise.
- **Notebooks** — outputs stored in `.ipynb` files with tokens or personal data.
- **Lingering secrets** — `str` and `bytes` are immutable and cannot be zeroized; keep long-lived key material in key objects of `cryptography` or a `bytearray` cleared after use, as a hardening note. `SecretStr` only keeps the value out of `repr`.

## 4. Input Validation and Injection

```bash
rg -n --type py "(execute|executemany|raw|text|extra)\(\s*f[\"']"
rg -n --type py "subprocess\.|os\.system\(|os\.popen\(|shell=True"
<run> ruff check --select S608,S602,S604,S605,S701 --output-format concise --exit-zero
```

- **Boundary parsing** — request bodies, query parameters, headers, env vars, files, queue messages, and rows from other services used without a schema; a schema in lax mode that coerces (`"1"` to `1`); unknown fields accepted; a `TypedDict` with `cast` standing in for validation.
- **SQL injection** — f-strings, `%`, `.format`, or concatenation into `cursor.execute`, SQLAlchemy `text()`, Django `raw()`, `extra()`, and `RawSQL`; column or table names from input in `order_by` (identifiers cannot be parameters: allowlist them, or use `psycopg.sql.Identifier`). A query parameter typed `LiteralString` makes the checker reject built strings.
- **NoSQL injection** — request data passed into MongoDB filters lets `{"$ne": None}` or `$where` through; require primitive-typed validation before the filter.
- **Command injection** — `shell=True`, `os.system`, `os.popen` parse a shell string. Argument lists are safe from the shell, but still need `--` when an argument can begin with `-` (argument injection, e.g. `git`, `tar`, `curl`). On Windows, `.bat`/`.cmd` targets imply a shell.
- **Path traversal** — `os.path.join(base, name)` and `Path(base) / name` discard `base` when `name` is absolute; the guard is `resolve()` then `is_relative_to(base)`. Check file-serving helpers (`send_file`, `FileResponse`, static mounts), upload filenames, and imports of computed paths.
- **Template injection** — `jinja2.Template(user_input)`, `Environment.from_string`, or `render_template_string` with input is code execution on the server. A bare `jinja2.Environment()` has autoescape off.
- **Unsafe deserialization** — §2; bodies without a size cap: check the framework's limit (Django `DATA_UPLOAD_MAX_MEMORY_SIZE`; Flask `MAX_CONTENT_LENGTH`, unset by default; ASGI apps need one at the server or the proxy).
- **Numbers and sizes** — `range(n)`, `bytes(n)`, `"x" * n`, `10 ** n`, or a list repeat with `n` from input; `float()` and `json.loads` accept `nan` and `inf` unless told otherwise; ids parsed as `float`.
- **XML** — `xml.etree`, `xml.dom.minidom`, and `xml.sax` on untrusted input (entity expansion); `lxml` resolving entities or loading DTDs over the network. Use `defusedxml`, or `lxml` with `resolve_entities=False, no_network=True`.
- **ReDoS** — `re` backtracks and has no timeout: nested quantifiers (`(a+)+`, `(.*a){n}`) on input, and `re.compile(user_input)`. Linear-time alternative: `google-re2`; the `regex` package takes a `timeout`.

## 5. Cryptography

- **Weak algorithms** — `hashlib.md5`/`sha1` for passwords, signatures, or tokens (`usedforsecurity=False` marks a non-security use); ECB mode, `TripleDES`, `ARC4`; the abandoned `pycrypto`; `ssl.PROTOCOL_TLSv1*`. Lint evidence: ruff `S324`, `S304`, `S305`.
- **Vetted libraries** — `hashlib`, `hmac`, and `secrets`; `cryptography` (prefer `Fernet` and the AEAD classes over hand-built constructions on `hazmat` primitives); `argon2-cffi`; `jwcrypto`, `PyJWT`, or `joserfc` for JOSE.
- **Non-CSPRNG** — `random.*`, `uuid.uuid1`, or timestamps for tokens, ids, OTPs, nonces, salts, or password reset links are predictable (ruff `S311`). Require `secrets.token_urlsafe`, `secrets.token_bytes`, `secrets.randbelow`, or `os.urandom`.
- **Password KDF** — `argon2-cffi` (argon2id), `bcrypt` (72-byte input limit), `hashlib.scrypt`, or the framework's hasher. A plain `sha256` of a password is a finding.
- **Constant-time comparison** — `==` on HMACs, API keys, or tokens leaks timing. Require `hmac.compare_digest`.
- **IV/nonce** — `AESGCM(key).encrypt(nonce, ...)` with a constant or reused nonce; require `os.urandom(12)` per message. CBC without an authentication tag.
- **Post-quantum readiness** — run the commands from [toolchain.md](toolchain.md#post-quantum-cryptography) against the deployed interpreter, not only `requires-python`. Findings: an interpreter linked to OpenSSL below 3.5; `set_ecdh_curve`, a `set_groups` list without `X25519MLKEM768`, or a TLS 1.2 cap; RSA, EC, Ed25519, or X25519 keys generated or used for signatures and key agreement with no post-quantum counterpart beside them; JWTs signed with `RS*`, `PS*`, `ES*`, or `EdDSA` only; `python-jose`, `ecdsa`, `rsa`, or `PyNaCl` in the runtime tree; a server with its own TLS stack and no hybrid group (`granian`); `liboqs-python`, `kyber-py`, or `dilithium-py` doing secret-key operations in production. For internet-facing services, check the handshake at the public endpoint (CDN, proxy, load balancer), not at the Python process behind it.

## 6. Authentication and Authorization

- **JWT** — `jwt.decode(token, options={"verify_signature": False})` on an authentication path; an `algorithms` list taken from the token header or mixing symmetric and asymmetric algorithms (key confusion); missing `audience`/`issuer` checks; expiry verification switched off.
- **Authorization placement** — FastAPI routes without the auth dependency (declare it on the router or the app, not per route); Django views without a login or permission check, DRF `AllowAny` or empty `permission_classes`; object-level access (`get_object_or_404(Model, pk=pk)` with no owner filter); GraphQL field-level authorization, introspection, and depth limits in production.
- **Mass assignment** — `Model(**request_data)`, `Model.objects.create(**data)`, `setattr` loops over request keys, input models that accept unknown fields, DRF `fields = "__all__"`, one model reused for input and storage with privileged fields (`is_admin`, `role`).
- **Sessions and cookies** — a hardcoded or weak Flask or Django secret key (signed sessions can be forged), cookies without `Secure`, `HttpOnly`, and `SameSite`, no session rotation on login, a pickle-based session serializer.
- **Login flows** — distinct errors or timings for "no such user" and "wrong password"; reset tokens from `random`; custom password checks beside the framework's.

## 7. Crash and Resource-Exhaustion DoS (`panics`)

- **Unhandled exceptions outside the request boundary** — a framework turns a handler's exception into a 500, but one that escapes a background task, a thread, or a consumer loop is lost or ends the worker: `create_task` without supervision, a `while True` consumer with no boundary handler, thread targets, pool workers that die silently.
- **Crash on malformed input** — `KeyError`, `IndexError`, `TypeError`, `AttributeError`, `ValueError`, or `UnicodeDecodeError` on unvalidated input (`data["user"]["id"]`, `int(x)`, `raw.decode()`) in code without an error boundary; in a consumer, a poison message that crashes and is redelivered forever.
- **Event-loop blocking** — one synchronous or CPU-bound call inside `async def` stalls every request: `time.sleep`, `requests`, a synchronous driver, file I/O, password hashing, large `json.loads`, regex over unbounded input. Move it to `asyncio.to_thread` or a process pool; ruff `ASYNC` flags the calls.
- **Worker exhaustion** — each upstream call without a timeout pins a sync worker or a thread of the pool that runs synchronous handlers; slow clients against sync workers without a buffering proxy.
- **Unbounded recursion** — recursive walkers over nested input and `json.loads` on deeply nested documents raise `RecursionError`; require a depth cap. A raised `sys.setrecursionlimit` trades the exception for a crash of the interpreter.
- **Unbounded fan-out and buffering** — `gather` over an input-sized list, a request or upload body read without a cap, `fetchall()`, an `asyncio.Queue()` without `maxsize`, caches keyed by input without a bound.
- **Disabled interpreter limits** — `sys.set_int_max_str_digits(0)` or `PYTHONINTMAXSTRDIGITS=0` reopens quadratic integer parsing.
- **Cancellation** — handlers that keep working after the client disconnects; multi-step mutations without a transaction when a timeout fires mid-way; a swallowed `CancelledError` that blocks shutdown.

## 8. Supply-Chain Trust

```bash
rg -n "git\+|https?://|file:" -g 'pyproject.toml' -g 'requirements*.txt'
rg -n "extra-index-url|index-url|tool\.uv\.index|index-strategy|trusted-host" -g '*.{toml,txt,cfg,conf,ini}' -g '!.venv'
rg -n "no-build|no-binary|only-binary|exclude-newer|require-hashes" -g 'pyproject.toml' -g 'uv.toml' -g 'requirements*.txt'
```

- **Source builds** — a source distribution runs its build backend at install time with the developer's and CI's credentials; it is Python's install script. Check for a wheels-only policy (uv `no-build` with `no-build-package` exceptions, pip `--only-binary :all:`); every exception needs a reason. In `uv.lock`, a package with an `sdist` entry and no `wheels` builds on install.
- **Lockfile integrity** — every entry has a hash and a URL on the expected index over HTTPS; CI installs in locked mode (`uv sync --locked`, `poetry sync`, `pdm sync --clean`, `pipenv install --deploy`, `pip install --require-hashes`). An application without a committed lockfile is a finding. A lockfile diff that adds hosts, or changes a hash without a version change, is a finding until explained.
- **Git, URL, and path dependencies** — `git+https://...` or a `[tool.uv.sources]` git entry without a commit (`rev`), and direct URLs without a hash, re-resolve on every lock.
- **Typosquatting and invented names** — names one edit away from popular packages, a distribution name that only resembles the import name, and packages that are days old with few downloads: a name suggested from memory and never checked on PyPI may have been registered by an attacker.
- **Dependency confusion** — pip `--extra-index-url` and uv `index-strategy = "unsafe-best-match"` take the highest version across indexes, so a public package can shadow an internal name. Bind internal packages to their index (`[[tool.uv.index]]` with `explicit = true` plus `[tool.uv.sources]`), or use one proxy index.
- **Release-age gating** — uv `exclude-newer` (a duration or a date) delays adoption of freshly published versions.
- **Build requirements** — `[build-system].requires` resolves at build time, outside the lockfile: an unbounded entry runs whatever is newest in the release job.
- **Provenance** — the project's own releases should go out through Trusted Publishing (OIDC) with attestations rather than a long-lived API token in CI secrets.
- **Start-up hooks** — `*.pth` files in `site-packages`, `sitecustomize.py`, and `usercustomize.py` run code on every interpreter start; one in the repository, or added by a dependency, needs an explanation.
- **Behavioral signals** — Socket or GuardDog flag install-time code, network and filesystem access, obfuscation, and maintainer changes in dependency updates.

## 9. Network and Service Hardening

- **SSRF** — `requests`, `httpx`, `aiohttp`, or `urllib.request.urlopen` (which also opens `file:` URLs, ruff `S310`) with a URL, host, or port from input; webhooks, URL previews, image fetchers, PDF renderers. Validate the resolved address with `ipaddress` (`is_private`, `is_loopback`, `is_link_local`, `is_reserved`), not the hostname; turn redirects off and re-check each hop; pin the resolved address to defeat DNS rebinding.
- **TLS verification disabled** — `verify=False`, `ssl._create_unverified_context`, `ssl.CERT_NONE`, `check_hostname = False`, `urllib3.disable_warnings`, `ssl=False` in aiohttp, paramiko `AutoAddPolicy`. Lint evidence: ruff `S501`, `S323`, `S507`.
- **Limits** — body and multipart limits, server timeouts (gunicorn `--timeout`, `--limit-request-line`, `--limit-request-fields`; uvicorn `--timeout-keep-alive`, `--limit-concurrency`), rate limiting on login and expensive routes.
- **CORS and CSRF** — `CORSMiddleware(allow_origins=["*"], allow_credentials=True)` and `CORS_ALLOW_ALL_ORIGINS = True` with credentials serve any origin; an unanchored `allow_origin_regex` is bypassable. Cookie-authenticated mutations need `SameSite` plus a CSRF token or origin check; `@csrf_exempt` and a removed CSRF middleware are findings.
- **XSS** — Jinja2 with autoescape off or `|safe`, `Markup(...)`, Django `mark_safe` and `{% autoescape off %}`, HTML built with f-strings and returned as an HTML response, `href`/`src` bound to user URLs without a scheme allowlist, markdown renderers with raw HTML enabled. Sanitize with `nh3`.
- **Headers** — no `Content-Security-Policy`, HSTS, or `X-Content-Type-Options`; for Django, `manage.py check --deploy` lists the missing `SECURE_*` settings.
- **Open redirects and log injection** — `redirect(request.args["next"])` without a host check (Django `url_has_allowed_host_and_scheme`); log lines concatenated from input allow forged entries — use structured logging.
- **Insecure defaults** — binding `0.0.0.0` (ruff `S104`); `debug=True` and the Werkzeug debugger (ruff `S201`), Django `DEBUG = True` and `ALLOWED_HOSTS = ["*"]`; interactive API docs and the OpenAPI document exposed in production; tracebacks in error responses; proxy headers trusted from any address (`--forwarded-allow-ips="*"`), which makes the client IP and every rate limit keyed on it attacker-controlled.

## 10. Filesystem and Archives

- **TOCTOU** — `os.path.exists` or `os.access` followed by `open`; open first and handle the error, `os.open` with `O_NOFOLLOW` where supported, mode `"x"` for exclusive creation.
- **Temporary files** — `tempfile.mkstemp`, `NamedTemporaryFile`, `TemporaryDirectory`; never `tempfile.mktemp` (ruff `S306`) or hand-built names under `/tmp` (ruff `S108`).
- **Permission modes** — `os.open(path, flags, 0o600)` for secrets; flag `0o777`, broad `chmod` modes (ruff `S103`), and `os.umask(0)`.
- **Archive extraction** — `tarfile.extractall` without `filter="data"` (the default only from Python 3.14; ruff `S202`), `shutil.unpack_archive` on untrusted archives, members written by hand with `os.path.join(dest, member.name)`; symlink and hard-link entries need the same containment check.
- **Decompression bombs** — `zlib`, `bz2`, and `lzma` decompressors called without `max_length`; `gzip.decompress` and `zipfile` reads without total-size and entry-count caps; Pillow with `Image.MAX_IMAGE_PIXELS = None`; spreadsheet and dataframe readers on untrusted uploads.
- **Uploads** — client-supplied filenames and content types trusted as given; files stored under the static root or inside the package directory.

## 11. Verification Gates

- The type check is a required CI job in the strict baseline ([init.md](init.md#lint-baseline)), it covers every module that parses external input, and the unknown-type and `Any` rules are errors there.
- Ruff rule sets `S`, `BLE`, `ASYNC`, `B`, `DTZ`, `PGH`, and `RUF` selected, with `banned-api` entries for the unsafe APIs the project forbids (`pickle`, `yaml.load`, `os.system`).
- Tests run with warnings as errors (`filterwarnings = ["error"]`); at least one job runs under `-X dev`.
- `hypothesis` property tests for every parser of untrusted input and round-trip tests for encoders and decoders; a coverage-guided fuzzer (Atheris) where already set up.
- The dependency audit and a locked, wheels-only install in CI, with a release-age delay; secret scanning (gitleaks) on push.
- Classical-only crypto packages banned by `banned-api`, and a start-up or CI assertion that `ssl.OPENSSL_VERSION_INFO >= (3, 5)`.

## Triage Mapping

- Critical: a Critical advisory on the request path; a secret in source or in a published distribution; `pickle`, `eval`, `exec`, `yaml.load`, a template built from input, or a shell command reachable with input; SQL built from input.
- High: XSS through an escape hatch, mass assignment reaching a privileged field, JWT signature verification switched off, tokens from `random`, `verify=False` toward a production endpoint, an unexplained source build or direct-URL dependency, an internal package resolvable from the public index, TLS or key establishment on an interpreter or group list without post-quantum support.
- Medium: event-loop-blocking or worker-exhaustion DoS on the request path, ReDoS, missing body limits and timeouts, request-path modules outside the type check, classical-only signatures and tokens.

**False positives**: `Any` in the one typed wrapper around an untyped dependency, `random` for jitter, sampling, and tests, `md5`/`sha1` with `usedforsecurity=False` for cache keys and ETags, `subprocess` with a constant argument list in build scripts and CLIs that only run on the developer's machine, `mark_safe`/`Markup` on constant markup, `assert` in tests, a `0.0.0.0` bind inside a container image.

**Handoff scanner line**: `` `uv audit`: <N advisories (runtime / dev)> | `osv-scanner`: <N> | `ruff --select S`: <N> | type check: <strict / mode / none> | interpreter OpenSSL: <version> ``. References cite `PYSEC-YYYY-N` or `GHSA-xxxx-xxxx-xxxx` and the CVE.
