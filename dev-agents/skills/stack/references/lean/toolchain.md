# Lean Toolchain Profile

Covers Lean 4 packages built with Lake: programs (`lean_exe` targets), libraries, and proof developments, single packages and packages with Lake dependencies. Lean is dependently typed and its kernel checks every proof, but a handful of escape hatches (`sorry`, `axiom`, `native_decide`, `partial`, `unsafe`, `implemented_by`/`@[extern]`, `!`-accessors that panic, `autoImplicit`) switch those guarantees off one declaration at a time. `lake build --wfail` with the options of the [Lakefile Baseline](init.md#lakefile-baseline) is the gate for code; the axiom audit ([Type Safety Policy](#type-safety-policy)) is the gate for proofs.

Three modes, decided by the markers in `stack/SKILL.md`:

- **Core mode** — no Mathlib among the dependencies: core Lean and `Std`, plus Batteries or Plausible when the lakefile requires them. Only core tactics exist (`omega`, `simp`, `decide`, `grind` when the release has it — `#check` before relying on one).
- **Mathlib mode** — Mathlib is a dependency (`[[require]]` or `require` of `mathlib`, or an entry in `lake-manifest.json`): Mathlib's tactics, naming conventions, and linters apply, and the build fetches Mathlib's cache first.
- **Formal package** — the lakefile sits next to a `trace.yaml` (the `formal/` package of the `lean-verify` skill): `lean-verify` governs — its gate, its pinned toolchain, its ban on Mathlib unless a requirement needs it. This profile supplies the Lean idioms and commands only.

A Lean package inside a Rust, TypeScript, Python, or Go repository is polyglot: the `.lean` sources follow this profile, the others their own.

## Project Facts

- **Manifest**: `lakefile.toml` (declarative) or `lakefile.lean` (Lean code that Lake runs when it loads the configuration — dependencies' lakefiles too). `lake-manifest.json` pins every dependency to a commit; it is written by `lake update` (and by the first build) and is committed. `lake translate-config` converts between the two formats.
- **Toolchain**: `lean-toolchain` pins one exact release (`leanprover/lean4:v4.37.1`); elan reads it and installs that release on first use. Commit it.
- **Layout**: a `lean_lib` `Foo` has its root module `Foo.lean` importing `Foo/*.lean`; a `lean_exe` has a root with `def main : IO Unit` (or `List String → IO UInt32`); tests are a separate `lean_lib` or `lean_exe` named as the test driver; build output goes to `.lake/` (ignored), dependencies to `.lake/packages/`.
- **Version policy (toolchain pin)**: a package builds against exactly one Lean release, and every package in a workspace builds with the root's `lean-toolchain`. Use only what the pinned release has; `#check` a declaration before relying on it from memory, and treat a tactic the parser rejects (`unexpected token`) as absent from this release (`#help tactic <name>` lists tactics where Batteries is imported). Bumping `lean-toolchain` is a breaking change for consumers: their toolchain must move with yours, so a library bumps it in its own release, never inside a feature task. Lean ships a minor release about monthly with release candidates before it; Mathlib, Batteries, and most of the ecosystem tag a release per toolchain (`v4.37.1`). A package with `fixedToolchain := true` (Mathlib) supports only the toolchain it is built with.
- **Dependencies**: a Reservoir package is `[[require]]` with `name`, `scope`, and `rev` or `version` (Lean: `require "scope" / "name" @ git "rev"`); a direct Git source adds `git` (Lean: `from git "<url>" @ "<rev>"`). Pin `rev` to a tag or commit matching the toolchain, never a moving branch for a released package. `lake update <name>` rewrites `lake-manifest.json`; commit both files together. Check the current version on Reservoir (`reservoir.lean-lang.org`) and the package's tags before adding one; prefer core and `Std`, then Batteries, then a package Mathlib already depends on.
- **Dependency APIs**: never call one from memory. The installed source is under `.lake/packages/<name>/`; `#check Foo.bar` and `#print Foo.bar` in a scratch file (with `lake lean`) show the signature at the pinned version, and the language server's hover and go to definition do the same. Lemma names change between releases: a remembered name is a hypothesis, `#check` is the fact; `exact?`, `apply?`, and `simp?` search the environment that is actually built.

## Commands

Prefer the project's scripts (`justfile`, `Makefile`, `lake run <script>` for `lakefile.lean` scripts, the CI workflow); they encode the CI setup. Defaults when none exist:

| Purpose | Command |
|---------|---------|
| Active toolchain | `elan show` (from the package directory; elan installs the pinned release when missing) |
| Mathlib cache | `lake exe cache get` (Mathlib mode: after every `lake update` and before the first build, or Mathlib rebuilds from source for hours) |
| Build (gate) | `lake build --wfail` (warnings fail: `declaration uses 'sorry'`, linter findings); a target: `lake build Foo.Bar`, `lake build <exe>` |
| One file | `lake lean <file>` (builds the file's imports, applies the package's `leanOptions`); `lake env lean <file>` skips both — never use it to judge a file, since `autoImplicit` is back on there |
| Tests | `lake test` (runs the configured test driver; `lake check-test` says whether one exists) |
| Lint | `lake lint` (the lint driver, plus builtin lints when the package sets `builtinLint`; `lake check-lint` says whether a driver exists); builtin only: `lake lint --builtin-only <Module>...` |
| Unused imports | `lake shake` (report), `lake shake --fix` (apply) — packages on the module system only (`module` headers), after a full `lake build` |
| Axiom audit | `#print axioms <decl>` for every public theorem (scratch file under `.local/`, run with `lake lean`); `lake check` builds, exports, and replays through the kernel and fails on a non-standard axiom (Linux with bubblewrap only) |
| Kernel replay | `lake env leanchecker [<Module>...]` (bundled with recent toolchains) |
| Run | `lake exe <name> [args]` |
| Profile | `lake samply <exe> [-- [samply-args] [-- exe-args]]` (runtime); `set_option profiler true in` (elaboration) — see `performance.md` |
| Update dependencies | `lake update [<name>...]` (rewrites `lake-manifest.json`; there is no dry run — inspect the diff) |
| Outdated dependencies | Compare each `rev` in `lake-manifest.json` with the upstream tags: `git ls-remote --tags <url>` |
| Dependency audit | N/A as a command: Lean packages have no advisory database. The audit is a review of `lake-manifest.json` diffs and of the code the build runs — procedure in `security.md` **Advisory audit** |
| Format | None: Lean has no standard formatter. Follow the surrounding style; Mathlib mode adds the `linter.style.*` linters |

**Quick check set** (while editing): `lake lean <file>` for the file in work, then `lake build <Module>` for the touched modules and those that import them.

**Full check suite** (once, on the final code before handoff; must match CI): `lake build --wfail`, `lake test` when a driver exists, `lake lint` when a driver or `builtinLint` exists, `lake shake` on a module-system package, and the axiom audit of the public theorems. In Mathlib mode run `lake exe cache get` first. When the CI workflow (usually `leanprover/lean-action`) passes other arguments or enables `lake-check`, `leanchecker`, or `axiom-audit`, run the same.

## Documentation Conventions

- Every public declaration gets a doc comment `/-- ... -/` that explains *what* and *why*; `linter.missingDocs` (on in the [Lakefile Baseline](init.md#lakefile-baseline)) reports a missing one, structure fields and constructors included.
- Each file opens with a module doc `/-! # Title ... -/` after the imports: what the file defines, the main results, and the notation it introduces.
- Doc comments use Markdown; name declarations in backticks (`` `List.length_append` ``) — doc-gen4 links them.
- A theorem's doc says what it means in words; a definition's doc states the invariant its proofs rely on. A non-trivial public function has an `example` or a `#guard_msgs` test next to it or in the test library, so the documented behaviour is checked.
- Typeclass docs state the contract: the laws an instance must satisfy (`LawfulBEq`, `LawfulMonad`), and whether instances are expected to be unique.
- Deprecation: `@[deprecated newName (since := "YYYY-MM-DD")]` on the old declaration, kept for at least one release before removal; the warning names the replacement.
- Doc gate: `lake build --wfail` with `linter.missingDocs = true`; the HTML API reference comes from doc-gen4 (the `leanprover-community/docgen-action` workflow, or the project's doc build).

## Markers and Comment Syntax

- Line comments: `-- TODO(#123): ...`, `-- TODO(review): ...`, `-- ASSUMPTION: ...`; block comments `/- ... -/`.
- A `partial def`, an `unsafe` declaration, `implemented_by`, `@[extern]`, and every `panic!` carry a comment on the line above stating why the escape hatch is needed and what keeps it correct.
- A raised resource limit names its reason on the line above: `-- big case split over 64 constructors` then `set_option maxHeartbeats 400000 in`.
- Linter suppressions are scoped to one declaration and carry a reason: `-- reason` then `set_option linter.unusedVariables false in`; Batteries and Mathlib environment linters: `@[nolint <linter>]` with a `-- reason` comment. See [Type Safety Policy](#type-safety-policy).

## Type Safety Policy

The lakefile options live in [init.md](init.md#lakefile-baseline). Coding rules that follow from them:

- **No `sorry` delivered**: `sorry` and `admit` never reach a commit outside an explicitly tracked proof stub (the `lean-verify` L1 stubs are the only sanctioned case). `lake build --wfail` fails on them; so does the axiom audit (`sorryAx`).
- **No new axioms**: never an `axiom` declaration in delivered code. An assumption becomes a hypothesis of the theorem or a field of a structure, where a reader sees it. Public theorems depend only on `propext`, `Classical.choice`, and `Quot.sound` (`#print axioms`).
- **Kernel, not compiler**: `native_decide` adds an axiom per use (`<decl>._native.native_decide.ax_…`) and trusts the compiler; use `decide`, `simp`, `omega`, or `bv_decide` (kernel-checked through `Std.Tactic.BVDecide`). A project that accepts `native_decide` lists the theorems that may use it; nobody adds one outside that list. `set_option debug.skipKernelTC` is forbidden.
- **No implicit binders by accident**: `autoImplicit` and `relaxedAutoImplicit` are off in the lakefile, so a typo is an error instead of a new universally quantified variable. Never turn them back on with `set_option ... in`.
- **Totality**: functions are total — structural recursion, or `termination_by` with a measure and `decreasing_by` when the goal is not automatic. `partial def` makes a function opaque (nothing can be proved about it) and needs an `Inhabited` result; it is allowed only for an outermost `IO` loop or server, with the comment from [Markers](#markers-and-comment-syntax). `decreasing_by sorry` is a `sorry`.
- **Invariants in types**: a value with an invariant is a structure with a proof field (`structure Port where val : UInt16; ne_zero : val ≠ 0`) or a subtype (`{n : Nat // 0 < n}`); indices are `Fin n` or carry a bound proof; a sized collection is `Vector α n`. Constructors that check the invariant return `Option` or `Except`; code behind them never re-checks.
- **No panicking accessors in domain code**: `xs[i]!`, `Option.get!`, `List.head!`, `String.toNat!`, and `panic!` print a message and continue with `default` in compiled code — the program goes on with a wrong value. Use `xs[i]` with a bound proof in scope, `xs[i]?`, pattern matching, or `getD` with a meaningful default. In proofs and specifications they make statements about `default`, which is rarely what the requirement says.
- **Errors are values**: failures are `Except ε α` (or `ExceptT ε IO α`) with `ε` an inductive error type, never `String`, in domain code; `IO.userError` only at the program edge. `throw` and `try ... catch` stay in `IO` and `ExceptT` code.
- **Runtime boundary**: external data (arguments, files, environment variables, JSON, network input) is parsed once into typed structures (`deriving Lean.FromJson` on a wire structure, then the checked constructor); a raw `Lean.Json` or `String` never travels into the domain.
- **`unsafe`, `implemented_by`, `@[extern]`**: not in domain code. They are allowed only in a module whose purpose they are (FFI bindings, a performance-critical primitive), with the invariant comment, a test that compares the fast path with the reference definition, and — in a formal package — an entry in the `lean-verify` exception list. `unsafeCast`, `ptrAddrUnsafe`, and `unsafeIO` are never used to get past the type checker.
- **Instances are lawful**: a `BEq` or `Hashable` instance used for lookups is consistent (`LawfulBEq`, `LawfulHashable`, or derived together); `deriving DecidableEq, Hashable, Repr` (no derived `BEq` next to `DecidableEq`: it replaces the lawful one) beats a hand-written instance. An instance that is not unique for its type is `local` or `scoped`.
- **Suppression**: core linters only with `set_option linter.<name> false in` on the declaration that triggers them, with a `-- reason` comment; environment linters only with `@[nolint <name>]` and a reason. Forbidden: `set_option linter.all false`, a file-level `set_option linter.<name> false` (without `in`), disabling a linter in the lakefile's `leanOptions`, and `lake lint --record-exceptions` (it edits sources to silence every finding). A suppression you meet in code you change gets a reason, never a copy.
- **Resource limits**: `set_option maxHeartbeats <n> in` or `maxRecDepth` raised only on the declaration that needs it, with the reason comment; never `0` (unlimited) and never file-wide. A proof that needs a large raise is a performance defect to report ([performance.md](performance.md)).
- **Configuration only gets stricter**: never remove an option from the lakefile baseline, weaken a lint driver's arguments, or drop `--wfail` to make code pass.

## Language Server

Lean form of the language-server rule in `stack/SKILL.md`. `.lean` files go through `scripts/lean-lsp.sh`.

- **Server**: `lake serve` of the pinned toolchain (elan picks it from `lean-toolchain`), started from the package directory: the project root when it has a lakefile, else the one directory one level down that has one (a `formal/` package). With several such directories the launcher starts from the root and says so on stderr; it reports a missing `lake` there as well.
- **Diagnostics**: elaboration errors, unsolved goals, `declaration uses 'sorry'`, and the package's linter warnings for the files it has open — the same checks as `lake build`, with the lakefile's `leanOptions`. Opening a file builds its imports first, which takes long on a cold Mathlib checkout until `lake exe cache get` has run.
- **What to ask**: hover for the type of a term, the elaborated form of notation, and the signature and docstring of a library declaration at the pinned version; go to definition into `.lake/packages/` or the toolchain sources before relying on a lemma; find references before renaming or changing the statement of a public theorem or the fields of a structure; document and workspace symbols to find a declaration by name.
- **Proof goals**: the `LSP` tool does not show the goal at a position. Read it from the error message of the failing tactic, or with `lean-beam` when the toolchain bundles it: start `lake env lean-beam --root . serve` in the background once, then `lake env lean-beam --root . goals before <file> <line> <column>` (0-based) prints hypotheses and target as JSON; it keeps state in `.beam/`, which the project ignores.
- **Limits**: diagnostics of a file reflect its imports as they were when it was opened — after you change an imported module, an importer is stale until it is reopened or `lake build` runs; a server started from the root of a repository with several Lean packages sees none of them. The commands above stay the gate.

## Post-Quantum Cryptography

Lean forms of the post-quantum rule in `stack/SKILL.md`. Versions are those of December 2026; check the current ones before you rely on them.

- **Core**: Lean and `Std` have no TLS and no public-key cryptography; `Std.Http` and `Std.Net` speak plain HTTP and TCP. A Lean service that needs TLS sits behind a proxy or sidecar, or binds a C library through `@[extern]`; the proxy or library is what to check, with the handshake checks in `stack/SKILL.md`.
- **FFI bindings**: a binding to OpenSSL needs OpenSSL 3.5+ for ML-KEM, ML-DSA, and SLH-DSA and for the `X25519MLKEM768` group; an explicit group or cipher list in the binding that drops it turns the hybrid off. A binding to a library without post-quantum support (an older OpenSSL, mbedTLS without it, libsodium for key exchange) is a `PQC gap`.
- **Hand-written primitives**: a public-key scheme implemented in Lean and executed at runtime is a `PQC gap` and breaks the "never implement primitives by hand" rule, verified or not. A formalization that only states and proves properties of an algorithm executes no cryptography and is not in scope.
- **Toolchain downloads**: elan, Lake (Reservoir, Git, the Mathlib cache), and `lake cache` fetch over the host's `curl` and `git`; their TLS follows the system libraries and is outside the project's code. Record it only when the project ships a script that downloads with its own client.

```bash
rg -n '@\[extern' --glob '*.lean' .                         # FFI bindings: which C library provides crypto or TLS
rg -n --glob '*.lean' -i 'tls|ssl|rsa|ecdsa|ed25519|x25519|ecdh|mlkem|mldsa' .
rg -n 'moreLinkArgs|moreLeancArgs|extern_lib|-lssl|-lcrypto' lakefile.toml lakefile.lean 2>/dev/null
```

## Knowledge Skills

None. Verify tactics, lemmas, and library APIs against the pinned toolchain with `#check`, `#help tactic` (Batteries), and the language server; in Mathlib mode the Mathlib docs for the pinned tag are the reference.
