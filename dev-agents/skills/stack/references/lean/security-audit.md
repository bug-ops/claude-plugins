# Lean — Security Audit Checklist

Language checklist for the `security-audit` protocol; section numbers match the protocol. Covers Lake packages: executables, libraries, and proof developments, in core mode, Mathlib mode, and a `lean-verify` formal package (whose gate script decides proof status — audit its inputs, never overrule it). Read-only scope covers `.lean` sources, `lakefile.toml`/`lakefile.lean`, `lake-manifest.json`, `lean-toolchain`, C sources of `extern_lib` targets, Dockerfiles, and CI workflows; `lake build`, `lake test`, `lake lint`, `lake env leanchecker`, and `lake lean` on a scratch file under `.local/` are allowed (they write only to `.lake/`). `lake update`, `lake exe cache get`, and `lake shake --fix` run in a scratch clone only. Extra reference frameworks: the OWASP Cheat Sheet Series, the Lean language reference (lean-lang.org/doc/reference), and the `lake check` and `lean-action` documentation. Exclude `.lake/` from every search unless the item names it; secure-coding rules are in [security.md](security.md).

## 1. Dependency Vulnerabilities

```bash
jq -r '.packages[] | "\(.name) \(.scope) \(.inputRev) \(.rev) \(.url)"' lake-manifest.json
cat lean-toolchain
curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name> | jq '{createdAt, updatedAt, license, repo: .sources[0].repoUrl}'
curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>/versions | jq -r '.data[0:5][] | "\(.tag) \(.toolchain) \(.date)"'
rg -n 'extern_lib|moreLinkArgs|-l[a-z]' lakefile.toml lakefile.lean .lake/packages/*/lakefile.* 2>/dev/null   # native libraries pulled in
```

No advisory database covers Lean packages, so this section is a manual review ([security.md](security.md) **Advisory audit**).

- **Toolchain** — a `lean-toolchain` far behind the current release misses soundness and runtime fixes; read the release notes between the pinned and the current release for kernel, compiler, and `Std` fixes. A floating `stable` or `nightly` pin is a finding of its own.
- **Unpinned or moving revisions** — an `inputRev` that is a branch (`main`, `master`) for a package the project does not develop alongside; a `rev` that no longer exists upstream (force-pushed history).
- **Stale and unmaintained** — a dependency whose Reservoir `updatedAt` and latest tag lag the toolchain by many releases; an archived repository; a fork used instead of the upstream package without a reason.
- **Native code** — C libraries linked through `extern_lib` or `moreLinkArgs` carry their own advisories: list each with its version (the distribution package or vendored source) and check it in OSV or the distribution's tracker.
- **Copied code** — Lean files copied from another project into the tree are invisible to any review of `lake-manifest.json`: identify the upstream and its revision.
- **Licenses** — no built-in gate; compare Reservoir's `license` for each package with the project's allowlist.

## 2. Unsafe and Escape-Hatch Code (`unsafe`)

```bash
rg -n --glob '*.lean' -g '!.lake' '^\s*(private |protected )?axiom |\bsorry\b|\badmit\b|native_decide|debug\.skipKernelTC' .
rg -n --glob '*.lean' -g '!.lake' 'implemented_by|@\[extern|\bunsafe\b|unsafeCast|ptrAddrUnsafe|unsafeIO|unsafeBaseIO|partial def' .
rg -n --glob '*.lean' -g '!.lake' 'autoImplicit|maxHeartbeats 0|linter\.[A-Za-z.]+ false|@\[nolint' .
lake build --wfail 2>&1 | grep -E "declaration uses 'sorry'|warning" | head
```

Then the axiom audit on the compiled environment: `#print axioms` for every public theorem in a scratch file run with `lake lean`, or `lake check` / lean-action `axiom-audit` where CI runs them.

- **Soundness escape hatches** — any `axiom` declaration; `sorry`/`admit` in delivered code; `native_decide` outside a documented exception list (each use adds an axiom that trusts the compiler); `set_option debug.skipKernelTC`. A public theorem whose `#print axioms` lists more than `propext`, `Classical.choice`, `Quot.sound` does not mean what it says.
- **Proved versus executed** — `implemented_by` and `@[extern]` replace the compiled code of a definition the proofs reason about: a verified function backed by either runs unverified code. Require a differential test against the reference definition; in a formal package, an entry in `lean-verify`'s `exceptions.implemented_by`.
- **Memory safety** — `unsafe` definitions with `unsafeCast` or `ptrAddrUnsafe`, and C code behind `@[extern]`: lengths and indices from input reaching C, borrowed versus owned object arguments mismatched (reference-count errors are use-after-free or leaks), C that keeps a Lean object without incrementing its reference count.
- **Weakened elaboration** — `autoImplicit` switched back on (`set_option autoImplicit true` or a lakefile without the baseline), so a typo in a theorem statement becomes a universally quantified variable ([Lakefile Baseline](init.md#lakefile-baseline)); `maxHeartbeats 0`; linters disabled file-wide or in `leanOptions`; `@[nolint]` without a reason.
- **Opaque functions** — `partial def` on logic the project claims to verify: nothing is proved about it, and a non-terminating input hangs the process.

## 3. Secrets and Sensitive Data

```bash
rg -n -i --glob '*.lean' -g '!.lake' 'api[_-]?key|secret|password|passwd|token|BEGIN (RSA|EC|OPENSSH) PRIVATE KEY' .
rg -n -i 'api[_-]?key|secret|token|://[^/@ ]+:[^/@ ]+@' lakefile.toml lakefile.lean .github/workflows 2>/dev/null
rg -n --glob '*.lean' -g '!.lake' 'deriving[^\n]*(Repr|ToJson)' . | rg -i 'config|secret|credential|token'
```

- **Secrets in source and configuration** — string constants, `def` defaults, `lakefile.lean` code or `-K` options carrying tokens, committed `.env` files, `#eval` output pasted into files.
- **Secrets in output** — a configuration or credential structure with derived `Repr`, `ToString`, or `ToJson` that reaches a log, an error message, or a response; an uncaught error whose message carries a path or a credential.
- **CI** — tokens for private Git dependencies in a workflow file or a `require` URL instead of the secret store; `lake upload` run with a token printed in logs.

## 4. Input Validation and Injection

```bash
rg -n --glob '*.lean' -g '!.lake' 'IO\.Process\.(spawn|output|run)|cmd := "(sh|bash|cmd|powershell)' .
rg -n --glob '*.lean' -g '!.lake' 'IO\.FS\.(readFile|writeFile|readBinFile|createDir|removeFile|removeDirAll|Handle\.mk)|System\.FilePath|/ "' .
rg -n --glob '*.lean' -g '!.lake' 'Json\.parse|fromJson\?|Parsec|readToEnd|getStdin' .
```

- **Boundary parsing** — arguments, files, environment variables, JSON, and network input passed into the domain as `String` or `Lean.Json` instead of parsed once into a typed structure with a checked constructor ([Type Safety Policy](toolchain.md#type-safety-policy)); derived `FromJson` silently ignoring unknown fields where they matter.
- **Command injection** — `IO.Process` with `cmd := "sh"` and `-c` built from input; arguments from input without `--`; a program name from input; `inheritEnv` left `true` for a child that does not need the parent's secrets.
- **Path traversal** — `root / name` with `name` from input and no check for absolute names and `..` components (`normalize` keeps `..`; an absolute right side replaces the base), no `IO.FS.realPath` comparison against the canonical root ([security.md](security.md)).
- **Size and depth** — `IO.FS.readFile` or `readToEnd` on input of unbounded size; recursive parsers without a depth limit (stack overflow aborts the process); allocation (`Array.replicate`, `List.replicate`) sized from input — `Nat` does not overflow, it allocates.
- **Panicking accessors on input** — `xs[i]!`, `get!`, `toNat!`, `head!` with input-derived indices or strings: they continue with `default`, so a malformed input yields a wrong result instead of an error.

## 5. Cryptography

```bash
rg -n --glob '*.lean' -g '!.lake' -i 'sha1|md5|rsa|ecdsa|ed25519|x25519|ecdh|aes|chacha|hmac|getRandomBytes|IO\.rand' .
rg -n '@\[extern' --glob '*.lean' -g '!.lake' .
rg -n 'moreLinkArgs|-lssl|-lcrypto|-lsodium|-lmbed' lakefile.toml lakefile.lean 2>/dev/null
```

- **Hand-written primitives** — a cipher, hash, MAC, signature, or key exchange implemented in Lean and executed at runtime; verified or not, it replaces a vetted constant-time implementation. A formalization that only states properties of an algorithm executes nothing and is not a finding.
- **Randomness** — `IO.rand` (a seeded pseudorandom generator) or `IO.getRandomBytes` (documented as not guaranteed cryptographically secure) for tokens, salts, nonces, or keys; require the OS CSPRNG through a vetted binding.
- **Comparison** — secrets compared with `==` (timing); require a constant-time comparison in the bound C library.
- **Bindings** — an `@[extern]` binding to a crypto library: which library and version, which algorithms it exposes, and whether the Lean side can pass a key, nonce, or length the C side does not check.
- **Post-quantum readiness** — run the commands from [toolchain.md](toolchain.md#post-quantum-cryptography). Findings: a binding to OpenSSL below 3.5 or to a library without ML-KEM/ML-DSA; a group or cipher list in a binding or its configuration that drops `X25519MLKEM768`; RSA, ECDSA, Ed25519, or X25519 used for signatures and key agreement with no post-quantum counterpart beside them; a public-key scheme written in Lean. For a `Std.Http` service, check the handshake at the proxy that terminates TLS for it.

## 6. Authentication and Authorization

Lean has no web framework conventions; audit what the project builds on `Std.Http` or through bindings:

- **Authorization placement** — a check inside each handler instead of one dispatch point, so a new route is unprotected by default; object-level access without an owner check.
- **Tokens and sessions** — tokens from a non-cryptographic generator (§5); tokens compared with `==`; no expiry; credentials passed in URLs.
- **Login flows** — distinct errors or timings for "no such user" and "wrong password"; no rate limit on login routes.
- **Typed authority** — a capability modelled as a `Bool` field or a `String` role instead of a type the handler must receive (a structure only the authentication module can construct, with a `private mk`).

## 7. Crash and Resource-Exhaustion DoS (`panics`)

```bash
rg -n --glob '*.lean' -g '!.lake' 'panic!|\]!|\.get!|head!|getLast!|toNat!|unreachable!' .
rg -n --glob '*.lean' -g '!.lake' 'partial def|IO\.asTask|Task\.spawn' .
rg -n --glob '*.lean' -g '!.lake' 'Std\.Http|maxBodySize|maxConnections|headerTimeout' .
```

- **Panics continue** — `panic!` and the `!` accessors print a message and return `default` in compiled code: a handler reached with malformed input keeps going with a wrong value (an integrity bug), or, under `LEAN_ABORT_ON_PANIC=1`, the whole process stops (a DoS). Either way the input must be rejected before it reaches one.
- **Stack overflow** — non-tail recursion over input-sized structures (`deep (n+1) = deep n + 1` style, recursive JSON walkers) ends with `Stack overflow detected. Aborting.`; require a depth cap or an iterative form.
- **Non-termination** — `partial def` loops whose exit depends on input; well-founded recursion with a measure that input can make huge.
- **Server limits** — a `Std.Http` server with `Std.Http.Config` limits raised above what the routes need (defaults: `maxBodySize` 64 MiB, `maxConnections` 1024, `headerTimeout` 5 s), or exposed without a proxy in front.
- **Unbounded work** — a task per input item (`IO.asTask` in a loop over user-sized input); caches keyed by input without eviction; `Nat` arithmetic on input that grows without bound (big-number multiplication and exponentiation are not constant time or memory).

## 8. Supply-Chain Trust

```bash
git log --oneline -5 -- lakefile.toml lakefile.lean lake-manifest.json lean-toolchain
rg -n 'script |extern_lib|preferReleaseBuild|releaseRepo|buildArchive|LAKE_PKG_URL_MAP|RESERVOIR_API' lakefile.lean lakefile.toml .github/workflows 2>/dev/null
rg -n 'cache get|lake update|curl .*\| *(sh|bash)|elan-init' .github/workflows Dockerfile* 2>/dev/null
lake env leanchecker                      # replay the built environment through the kernel
```

- **Configuration code** — `lakefile.lean` (project and dependencies) runs at configuration time with the user's permissions; Lake scripts and `extern_lib` build steps run arbitrary commands. A `lakefile.lean` with network access, file writes outside `.lake/`, or `IO.Process` calls is a finding to justify.
- **Prebuilt artifacts** — imported `.olean` files are not re-checked on import. Artifacts from the Mathlib cache, `lake cache get`, or a dependency's `preferReleaseBuild` GitHub release come from another party's build: for a project whose theorems are its product, require a kernel replay (`lake env leanchecker`, `lake check`, or lean-action `leanchecker`/`lake-check`) on what CI builds.
- **Registry and URL redirection** — `RESERVOIR_API_URL`, `RESERVOIR_API_BASE_URL`, or `LAKE_PKG_URL_MAP` set in CI or scripts redirect where dependencies come from; each needs a reason.
- **Lookalike packages** — Reservoir resolves `scope/name`; a scope that differs from the expected organization, or a fork with little history, is a typosquatting risk. Compare `sources[].repoUrl` on Reservoir with the repository named in the README of the real package.
- **Revision pinning** — `inputRev` on a branch for an external package; a `lake update` in CI that is not followed by a diff check (CI must build the committed manifest, not a fresh resolution).
- **Toolchain** — `lean-toolchain` set to `stable` or `nightly`; actions pinned by tag or branch instead of commit SHA. elan itself is installed with `elan-init.sh` fetched from elan's `master` branch, by lean-action too: an accepted residual risk the exact `lean-toolchain` pin bounds; a workflow's own `curl … | sh` beside it is a finding.
- **Provenance** — release archives (`lake upload`) published without checksums or attestations; binaries built from a dirty tree.

## 9. Network and Service Hardening

- **Transport** — a `Std.Http` service (plain HTTP) exposed on a public interface without a TLS-terminating proxy; the proxy's TLS configuration and its post-quantum group (§5).
- **SSRF** — outbound requests (bindings, spawned `curl`) to URLs from input without a post-DNS address check, a scheme allowlist, and a redirect cap.
- **Limits** — `Std.Http.Config` values (body, headers, URI, connections, timeouts) appropriate to each route; keep-alive and connection limits behind the proxy.
- **Responses** — internal errors or `Repr` output returned to clients; missing `Content-Type` on JSON responses; HTML assembled from input without escaping.
- **Insecure defaults** — debug endpoints, verbose error output, or an admin route reachable from outside.

## 10. Filesystem and Archives

- **Containment** — file access with names from input checked against a canonical root (`IO.FS.realPath`), with absolute names and `..` rejected first; symlinks inside the tree that lead out.
- **TOCTOU** — `System.FilePath.pathExists` or `isDir` followed by an open or a removal; open first and handle the error.
- **Temporary files** — `IO.FS.createTempFile` / `IO.FS.withTempFile`, never a fixed or predictable name under `/tmp`.
- **Destructive operations** — `IO.FS.removeDirAll` or `removeFile` with a path built from input or configuration without a containment check.
- **Archives** — extraction through spawned `tar`/`unzip` with member names from input: require the tool's own containment flags and a size cap; `lake unpack` only on archives the project built.

## 11. Verification Gates

- `lake build --wfail` with the [Lakefile Baseline](init.md#lakefile-baseline) (`autoImplicit` off, `linter.missingDocs`) is a required CI step; `lake test` and `lake lint` run when configured.
- The axiom audit runs in CI: lean-action `axiom-audit: true` with the default allowlist `propext,Classical.choice,Quot.sound`, or `lake-check: true`/`paranoid` on Linux (bubblewrap), or a `#print axioms` check file; a formal package runs `formal/scripts/check-gate.sh` ([cicd.md](cicd.md)).
- Kernel replay of downloaded artifacts (`leanchecker: true` or `lake-check`) when the project depends on the Mathlib cache or release builds and its theorems are the product.
- Parsers of untrusted input have property tests (Plausible) and `#guard_msgs` cases for malformed input, including size and depth limits ([testing.md](testing.md)).
- Every `implemented_by` and `@[extern]` has a differential test against its reference definition.
- Secret scanning (gitleaks) on push; CI actions pinned by commit SHA; `lean-toolchain` pinned to an exact release.

## Triage Mapping

- Critical: an `axiom`, `sorry`, or `debug.skipKernelTC` behind a public theorem the project presents as proved; `implemented_by`/`@[extern]` on a verified function with no differential test, where the compiled behaviour differs; a secret in source, a lakefile, or CI configuration; command execution built from input through a shell; a `lakefile.lean` (own or dependency) that fetches and runs remote code.
- High: path traversal; `native_decide` behind a public theorem without a documented exception; `autoImplicit` on in a package whose statements are its product; memory-safety defects in `@[extern]` C code reachable with input; tokens from `IO.rand` or `IO.getRandomBytes`; a `Std.Http` service exposed without TLS; TLS or key establishment without post-quantum support; dependencies pinned to moving branches.
- Medium: panicking accessors reachable from input, unbounded recursion or allocation on input, missing kernel replay after downloaded artifacts, a stale toolchain, `partial def` on logic claimed as verified, classical-only signatures in bindings.

**False positives**: `sorry` in the `lean-verify` L1 proof stubs under `formal/<Pkg>/Proofs/` (the gate allows them at L1); `native_decide` listed in `exceptions.native_decide` of a formal package; `!` accessors in test libraries and `#eval` examples; `partial def main`-style outermost `IO` loops with the reason comment; `IO.rand` for test data or jitter; `unsafe` inside a toolchain or Mathlib module (report the dependency, not each line); `sha256` lemmas in a formalization that executes no hashing.

**Handoff scanner line**: `` axioms: <N public theorems audited / N beyond the standard three> | `lake build --wfail`: <pass / fail> | escape hatches: <N sorry / N native_decide / N implemented_by+extern / N unsafe> | kernel replay: <leanchecker / lake check / none> | toolchain: <v4.X.Y> ``. References cite the upstream issue or commit for Lean or package fixes, CVE ids for native libraries.
