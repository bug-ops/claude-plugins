# Lean — Security & Maintenance Rules

Lean code has two security surfaces. **Soundness**: in a proof development or a verified program, the guarantee a project sells is that its theorems hold — an axiom, a `native_decide`, an `implemented_by` that makes the compiled code differ from what the proofs see, or an unchecked `.olean` breaks that guarantee as surely as a memory bug breaks a server. **Runtime**: a `lean_exe` reads files, arguments, and network input like any program. Under both sits the build: Lake runs `lakefile.lean` code, Mathlib's `cache` executable, and FFI build steps on the developer's machine and in CI.

## Dependency Security

### Advisory audit

There is no advisory database for Lean packages: Reservoir publishes metadata (`createdAt`, `updatedAt`, `stars`, license, source repository, and the toolchain of each tag), not advisories, and OSV has no Lean ecosystem. Compensate:

- Review the source of every new dependency and every bump: a `lake-manifest.json` diff names the old and new `rev` of each package; `git -C .lake/packages/<name> log --oneline <old>..<new>` and `git -C .lake/packages/<name> diff <old>..<new>` show what changed. Read the dependency's `lakefile.lean` and any `extern_lib` or `script` it defines first — that code runs on your machine.
- Prefer packages from the `leanprover` and `leanprover-community` organizations and from known maintainers with public repositories; pin `rev` to a tag that matches the toolchain or to a commit, never a branch, and commit `lake-manifest.json`.
- Check a package on Reservoir before adding it (`curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>`; 404 means unknown) and compare `sources[].repoUrl` with the repository you expect. The dependency guard hook warns when a hand-edited lakefile names a Reservoir package that does not exist.
- Watch the upstream repositories of critical dependencies (Mathlib, Batteries, Aesop, anything with FFI) for soundness and security fixes; a fix in Lean itself ships in a toolchain release ([researcher.md](researcher.md)).
- FFI dependencies (`extern_lib`, `moreLinkArgs` with `-l...`) pull in C libraries whose advisories live outside any Lean channel: list them and check them as native dependencies (the distribution's advisories, OSV for the C project).

### Build-time code and prebuilt artifacts

- **`lakefile.lean` is code**: Lake elaborates and runs it whenever it loads the workspace — `lake build`, `lake update`, and the language server's start — with the user's permissions, and dependencies' `lakefile.lean` files run too. Prefer `lakefile.toml` for the project itself (declarative, no code); a `lakefile.lean` needs a reason (custom targets, scripts, `extern_lib`). Lake scripts (`lake run`) and `extern_lib` build steps are arbitrary commands.
- **Prebuilt `.olean` files are trusted on import**: Lean loads an imported module's environment without re-checking its proofs. The Mathlib cache (`lake exe cache get`, from `cache.mathlib.org`), `lake cache get`, and a dependency with `preferReleaseBuild` (a GitHub release archive fetched with `curl`) all deliver artifacts somebody else built. When the theorems are the product, replay the environment through the kernel after a build from downloaded artifacts: `lake env leanchecker`, or `lake check` (builds from source inside a bubblewrap sandbox and replays; Linux only).
- **Toolchain**: elan downloads the release named in `lean-toolchain` from `releases.lean-lang.org`. Pin an exact release, never `stable` or `nightly`. `lake update` moves the root `lean-toolchain` when an updated dependency needs a newer one (unless `--keep-toolchain`): review that change like any other.

### License and source policy

Lake has no license gate. Reservoir reports each package's `license` (SPDX) and each version's `licenseFiles`; check them against the project's allowlist when adding a dependency. A `[[require]]` with `git` pointing at a fork, or a `path` dependency, changes what ships: each one carries a comment with the reason and an issue to remove it.

### Outdated dependencies

```bash
git -C .lake/packages/<name> ls-remote --tags origin | tail -5      # upstream tags; compare with `rev` in lake-manifest.json
curl -s https://reservoir.lean-lang.org/api/v1/packages/<scope>/<name>/versions | jq -r '.data[] | "\(.tag) \(.toolchain)"' | head
lake update <name> && git diff lake-manifest.json lean-toolchain      # move one package; review every rev change before committing
```

A dependency's newer tag usually targets a newer toolchain: taking it moves `lean-toolchain` too, a breaking change for consumers ([toolchain.md](toolchain.md#project-facts)). In Mathlib mode run `lake exe cache get` after the update.

## Unsafe Code Management

Escape hatches in this profile, by surface:

- **Soundness**: `axiom`, `sorry`/`admit`, `native_decide`, `implemented_by`, `@[extern]`, `set_option debug.skipKernelTC`. Each one adds an axiom the kernel trusts or makes the compiled code differ from the definition the proofs talk about: a verified function with `implemented_by` runs code nobody proved.
- **Memory and type safety at runtime**: `unsafe` definitions with `unsafeCast`, `ptrAddrUnsafe`, `unsafeIO`, `unsafeBaseIO`; `@[extern]` C functions (reference counting and object layout are the C side's responsibility); `IO.Process` with a shell.
- **Integrity**: `panic!`, `xs[i]!`, `get!`, and the other `!` accessors print a message and continue with `default` in compiled code — the program keeps running on a wrong value ([Type Safety Policy](toolchain.md#type-safety-policy)). Run executables that guard data with `LEAN_ABORT_ON_PANIC=1` so a panic stops them.

Each one carries the comment from [toolchain.md](toolchain.md#markers-and-comment-syntax), sits in one module whose purpose it is, and — for `implemented_by` and `@[extern]` — comes with a test that compares the fast path with the reference definition. In a formal package, `lean-verify`'s exception lists decide what is allowed.

**Measure the footprint:**

```bash
rg -n --glob '*.lean' -g '!.lake' '^\s*(private |protected )?axiom |\bsorry\b|\badmit\b|native_decide|implemented_by|@\[extern|debug\.skipKernelTC|\bunsafe\b|unsafeCast|ptrAddrUnsafe|unsafeIO|unsafeBaseIO' .
rg -n --glob '*.lean' -g '!.lake' 'panic!|\]!|\.get!|head!|getLast!|toNat!' .
rg -n 'extern_lib|moreLinkArgs|moreLeancArgs|preferReleaseBuild|script ' lakefile.lean lakefile.toml 2>/dev/null
```

Then audit axioms on the compiled environment, which also sees what imports bring in:

```lean
-- .local/axioms.lean, run with `lake lean .local/axioms.lean`
import Foo
#print axioms Foo.mainTheorem   -- expected: propext, Classical.choice, Quot.sound at most
```

## Input Validation

```lean
/-- Wire form of a signup request, as the JSON arrives. -/
structure SignupRequest where
  email : String
  password : String
  deriving Lean.FromJson

/-- A validated signup. -/
structure Signup where
  email : Email
  password : Password

/-- Ways a signup request can be rejected. -/
inductive SignupError where
  | tooLarge | badJson (msg : String) | badEmail | badPassword

/-- Parses and validates a request body of at most `maxBytes`. -/
def Signup.parse (body : String) (maxBytes : Nat := 65536) : Except SignupError Signup := do
  if body.utf8ByteSize > maxBytes then throw .tooLarge
  let json ← (Lean.Json.parse body).mapError .badJson
  let req : SignupRequest ← (Lean.FromJson.fromJson? json).mapError .badJson
  let some email := Email.parse? req.email | throw .badEmail
  let some password := Password.parse? req.password | throw .badPassword   -- length 8..128
  return { email, password }
```

The size check comes before parsing, the wire structure is decoded once, and the checked constructors produce types that cannot hold an invalid value ([Type Safety Policy](toolchain.md#type-safety-policy)). Derived `FromJson` ignores fields it does not know; when that matters (mass assignment into a structure with privileged fields), decode into a wire structure that has none of them and reject unknown keys of the object. Recursive parsers over input (nested JSON, expression grammars) carry a depth limit: deep non-tail recursion ends the process with `Stack overflow detected. Aborting.`

## Command Injection Prevention

```lean
-- DANGEROUS: the shell parses the string
let _ ← IO.Process.output { cmd := "sh", args := #["-c", s!"convert {file} out.png"] }

-- SAFE: no shell, discrete arguments, end of options marked, a fixed environment
let out ← IO.Process.output {
  cmd := "/usr/bin/convert", args := #["--", file.toString, "out.png"],
  inheritEnv := false, env := #[("PATH", some "/usr/bin")] }
if out.exitCode != 0 then throw (.convertFailed out.stderr)
```

`IO.Process.spawn` and `IO.Process.output` never invoke a shell; argument injection (`file` starting with `-`) still needs `--`. `inheritEnv` defaults to `true`, so a child sees every secret in the parent's environment: pass `inheritEnv := false` and the variables it needs. A non-zero `exitCode` is not an exception — check it.

## Path Traversal Prevention

```lean
/-- Resolves `name` under `root`, an absolute canonical directory, or returns `none`. -/
def resolveUnder (root : System.FilePath) (name : String) : IO (Option System.FilePath) := do
  let rel : System.FilePath := name
  if rel.isAbsolute || rel.components.any (· == "..") then return none
  let p ← IO.FS.realPath (root / rel)          -- follows symlinks; throws when the file is missing
  return if root.components.isPrefixOf p.components then some p else none
```

`System.FilePath.normalize` does not remove `..` (`data/../../etc/passwd` stays as it is), and `root / "/etc/passwd"` is `/etc/passwd`: an absolute right side replaces the base. Reject absolute names and `..` components, then compare the `IO.FS.realPath` of the result with the root, itself canonicalized with `IO.FS.realPath` once at startup (on macOS `/tmp` resolves to `/private/tmp`), so a symlink in the tree cannot lead out of it. The check and the open are separate calls — a race when others can write to the tree; keep untrusted uploads in a directory only the program writes. Temporary files come from `IO.FS.createTempFile` or `IO.FS.withTempFile`, never a fixed name.

## Deserialization and Resource Limits

- **Size before parse**: cap every input from outside before parsing — `IO.FS.Handle.read` with a byte count; `IO.FS.readFile` and `readToEnd` read everything, so use them only on files the program itself owns.
- **Depth**: recursive descent over nested input (`Lean.Json.parse` on hostile input, hand-written `Std.Internal.Parsec` grammars) needs a depth limit; a stack overflow aborts the process.
- **Allocation from input**: `Array.replicate n`, `List.replicate n`, or `String.pushn` with `n` from input; a length prefix trusted before allocation. `Nat` never overflows, so a huge value allocates instead of wrapping.
- **`Std.Http` server**: `Std.Http.Config` defaults cap the body (`maxBodySize` 64 MiB), headers (`maxHeaders` 50, `maxHeaderBytes` 64 KiB), URI length (`maxUriLength` 8 KiB), connections (`maxConnections` 1024), and time (`headerTimeout` 5 s, `writeTimeout` 30 s, `keepAliveTimeout` 12 s). Lower `maxBodySize` to what the routes need; never raise a limit to make a test pass. The server speaks plain HTTP: TLS comes from a proxy in front of it ([toolchain.md](toolchain.md#post-quantum-cryptography)).

## Network Hardening

- Put a TLS-terminating reverse proxy in front of a `Std.Http` service; bind the Lean process to `127.0.0.1` or a private interface, never `0.0.0.0` on a public host.
- Outbound requests to URLs from input (through a C binding, or `curl` spawned with `IO.Process`) need an address check after DNS resolution and a scheme allowlist; a hostname check before the request is bypassed by DNS rebinding and redirects. A spawned `curl` gets `--proto =https --max-redirs 0 --max-time <s>` and `--` before the URL.

## Secrets Management

```lean
-- NEVER: a secret in source, a `def` default, or `#eval` output kept in a file
def apiKey := "sk-1234567890abcdef"

-- Loaded once at startup, kept out of `Repr`, `ToString`, and `ToJson`
structure Secret where
  private mk ::
  private value : String

instance : Repr Secret := ⟨fun _ _ => "[REDACTED]"⟩
instance : ToString Secret := ⟨fun _ => "[REDACTED]"⟩

def Secret.fromEnv (name : String) : IO Secret := do
  let some v ← IO.getEnv name | throw (IO.userError s!"{name} not set")
  if v.isEmpty then throw (IO.userError s!"{name} is empty")
  return ⟨v⟩
```

`deriving Repr` and `deriving ToJson` print every field: never derive them on a structure that holds a secret, and never log a configuration structure. Keep secrets out of `lakefile.lean`, `lake run` scripts, and `-K` options that CI logs. `IO.getRandomBytes` is documented as not guaranteed to be cryptographically secure, and `IO.rand` is a seeded pseudorandom generator: tokens, salts, nonces, and session ids come from the operating system's CSPRNG through a vetted C binding (`getrandom`, `arc4random_buf`, OpenSSL `RAND_bytes`) and are compared in constant time.

## Password Hashing

Lean has no password-hashing library. Bind a vetted implementation through `@[extern]` (libsodium `crypto_pwhash` with Argon2id, or OpenSSL's Argon2id) or delegate authentication to a service under another profile. Store the parameters with the hash; never hash passwords with a plain SHA-256, and never implement Argon2 or bcrypt in Lean for production use.

## Post-Quantum Cryptography

Core facts, FFI rules, and check commands: [toolchain.md](toolchain.md#post-quantum-cryptography). Closing a `PQC gap`, in order of preference:

1. Keep cryptography out of Lean: terminate TLS in a proxy or sidecar that negotiates `X25519MLKEM768` (OpenSSL 3.5+ or another post-quantum TLS stack) and prove it with the handshake checks in `stack/SKILL.md`.
2. When Lean must call cryptography itself, bind OpenSSL 3.5+ (or another library with ML-KEM, ML-DSA, SLH-DSA) through `@[extern]`, with no group list that drops the hybrid, and test the binding against the library's known-answer vectors.
3. When the library, the protocol, or the peer has no post-quantum path yet, keep the code working, keep the risk issue open with the upstream tracking link, and say so in the handoff.

Raising `lean-toolchain` to get a fix is a breaking change for a library's consumers: state it in the handoff.

## Error Handling Security

- Domain errors are an inductive type; `main` maps them to a short message and an exit code. Never print a `Repr` of internal state, a configuration structure, or an error carrying a path or credential to an untrusted client.
- An uncaught `IO` error prints `uncaught exception: <msg>` and exits non-zero — acceptable for a CLI, not for a server, where each request catches its errors (`try ... catch`), returns a generic response, and logs the detail.
- A `panic!` reachable from input is a denial-of-service or integrity bug: it continues with `default`, or, with `LEAN_ABORT_ON_PANIC=1`, ends the process. Validate input so no `!` accessor and no `panic!` is reachable from it.

## Checklist Additions

- [ ] `lake-manifest.json` committed; every `rev` a tag or commit, no branch; each bump's upstream diff and lakefile reviewed
- [ ] No `lakefile.lean` without a reason; no unreviewed `extern_lib`, `script`, or `preferReleaseBuild` in the project or its dependencies
- [ ] Public theorems depend only on `propext`, `Classical.choice`, `Quot.sound`; no `axiom`, `sorry`, `native_decide`, or `debug.skipKernelTC` outside a documented exception list
- [ ] Every `implemented_by` and `@[extern]` has a test comparing it with the reference definition; every `unsafe` sits in one module with an invariant comment
- [ ] After a build from downloaded `.olean` files, the environment is replayed (`lake env leanchecker` or `lake check`) when the theorems are the product
- [ ] No `!` accessor or `panic!` reachable from input; executables that guard data run with `LEAN_ABORT_ON_PANIC=1`
- [ ] Input sized and depth-limited before parsing; `Std.Http.Config` limits match the routes
- [ ] `IO.Process` without a shell, with `--` before input arguments and `inheritEnv := false`; paths from input resolved under a canonical root
- [ ] No secret in source, lakefiles, derived `Repr`/`ToJson`, or logs; tokens from the OS CSPRNG through a vetted binding
- [ ] No public-key primitive written in Lean; FFI crypto bindings link OpenSSL 3.5+ with no group list that drops the hybrid; every remaining `PQC gap` has an open risk issue

## Tools

```bash
rg -n --glob '*.lean' -g '!.lake' 'axiom |sorry|native_decide|implemented_by|@\[extern|skipKernelTC|unsafe' .   # soundness and safety escape hatches
lake build --wfail                                  # `sorry` and linter warnings fail
lake env leanchecker                                # replay the built environment through the kernel
lake check --paranoid                               # sandboxed build and replay through every bundled checker (Linux + bubblewrap)
git diff <base> -- lake-manifest.json lakefile.toml lakefile.lean lean-toolchain   # dependency and toolchain moves to review
gitleaks detect --source .                          # secrets in the repository
```
