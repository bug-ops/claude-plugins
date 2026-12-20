# Lean — Project Init Facts

Applied by the `init-project` skill after `scaffold.sh` runs. Use it to review what the script generated.

## What the Scaffold Detects

- **Marker**: `lakefile.toml`, `lakefile.lean`, or `lean-toolchain` at the root; otherwise a `lakefile.toml` or `lakefile.lean` one level down (`lean/`, `proofs/`). A directory that also holds `trace.yaml` is the `lean-verify` package and is skipped: `init-project --formal` owns it.
- **Units**: one per Lake package found that way. Names come from `name` in `lakefile.toml` or the `package` declaration of `lakefile.lean`, else the directory.
- **Mode**: Mathlib mode when the lakefile or `lake-manifest.json` names `mathlib`; the verify skill then fetches the Mathlib cache before building.
- **Executables**: the `[[lean_exe]]` names of `lakefile.toml` and the `lean_exe` declarations of `lakefile.lean` become run commands.
- **Not detected**: packages deeper than one level, Lake workspaces assembled from path dependencies, a `docbuild/` package for doc-gen4, scripts the build runs (`lake run`, `extern_lib` C builds) — fix them by hand.

## Verify Skill Review

- **Build**: `lake build --wfail` per unit, after `lake exe cache get` in Mathlib mode. Add the targets CI builds that are not default targets (`lake build Foo.Extra`).
- **Test**: `lake test` when `lake check-test` finds a driver; without one the scaffold says so, and a missing test library is a gap ([Lakefile Baseline](#lakefile-baseline)).
- **Lint**: `lake lint` when `lake check-lint` finds a driver or `builtinLint` is set; `lake shake` for unused imports when the package uses the module system (it refuses other packages). The step is part of the skill's "Before a commit" list, and Claude Code runs that skill before each commit, so the lint gate holds without an extra hook.
- **Axioms**: the public theorems the project cares about, each with `#print axioms` in a check file under `.local/` run with `lake lean`; or `lake check` on Linux with bubblewrap installed. A formal package uses `formal/scripts/check-gate.sh` instead.
- **Run**: one `lake exe <name>` per executable. Fix the list when:
  - the project is a proof library: there is nothing to run — verification is the build, the tests, and the axiom audit ([live-tester.md](live-tester.md));
  - the executable needs arguments, input files, or environment variables;
  - the executable is a server (`Std.Http`): start it on a test port and drive it with `curl`.
- **Env**: copy `.env.example` to `.env` with test values when the program reads one; never commit real secrets.

## Rule Templates

- `branching.md` pre-PR block: the commands of the CI workflow (usually `leanprover/lean-action` with its inputs); fall back to the full check suite from `toolchain.md` (`lake build --wfail`, `lake test`, `lake lint`, `lake shake` on a module-system package, the axiom audit), with `lake exe cache get` first in Mathlib mode.
- `continuous-improvement.md` Test Configuration: `lake build <exe>` then `.lake/build/bin/<exe>` with its arguments; `LEAN_ABORT_ON_PANIC=1` so a panic stops the run instead of continuing with a default value; the project's own verbosity flag for debug output.
- Interfaces and critical paths usually map to executables and their argument parsing, parsers of external input (`Std.Internal.Parsec`, JSON decoding), `IO` boundaries, FFI bindings (`@[extern]`), and the public theorems the project states as its guarantees.

## .gitignore

The scaffold adds `.local/` and `.claude/agent-memory-local/` only. Confirm the project also ignores `/.lake` (build output and dependency checkouts; `lake new` writes it), `.beam/` (state of `lean-beam`), and `.env` files other than `.env.example`. `lakefile.toml` or `lakefile.lean`, `lake-manifest.json`, and `lean-toolchain` are committed.

## Lakefile Baseline

The single option baseline of the Lean profile; `toolchain.md`, `architect.md`, `testing.md`, `arch-inspect.md`, and `security-audit.md` link here instead of restating it. `init-project` audits a project against it and reports gaps; it never edits manifests. The scaffolded `verify` skill builds with `--wfail`, and Claude Code runs that skill before each commit (2.1.286+), so the baseline gates commits without an extra hook.

```toml
# lakefile.toml — core mode
name = "foo"
version = "0.1.0"
defaultTargets = ["Foo", "foo"]
testDriver = "FooTest"
builtinLint = true

[leanOptions]
autoImplicit = false
relaxedAutoImplicit = false
linter.missingDocs = true

[[lean_lib]]
name = "Foo"

[[lean_lib]]
name = "FooTest"
globs = ["FooTest.+"]
leanOptions = { linter.missingDocs = false }

[[lean_exe]]
name = "foo"
root = "Main"
```

- **Implicit binders off**: `autoImplicit = false` and `relaxedAutoImplicit = false` turn an unknown identifier in a signature into an error instead of a fresh universally quantified variable — the bug class that silently changes what a theorem states.
- **Documentation**: `linter.missingDocs = true` reports every public declaration, field, and constructor without a doc comment; the test library turns it off for itself only.
- **Warnings fail**: every build runs as `lake build --wfail` (the verify skill, the pre-PR block, CI `build-args: "--wfail"`), so `declaration uses 'sorry'`, unused variables, and missing docs stop the change.
- **Tests**: a test library listed as `testDriver` holds `#guard_msgs` and `#guard` checks that fail its build; an executable driver (`[[lean_exe]]`) suits tests that need `IO` ([testing.md](testing.md)).
- **Lint**: `builtinLint = true` makes `lake lint` run the builtin linters; with Batteries as a dependency, `lintDriver = "batteries/runLinter"` adds the environment linters (`docBlame`, `simpNF`, `unusedArguments`, ...).
- **Mathlib mode**: keep what `lake new <name> math` writes — `relaxedAutoImplicit = false`, `weak.linter.mathlibStandardSet = true`, `maxSynthPendingDepth = 3` — and add `autoImplicit = false`, `linter.missingDocs = true`, and `lintDriver = "batteries/runLinter"`. Pin `mathlib` with `rev` set to the tag of the toolchain in `lean-toolchain`.
- **Module system**: a package that opts in (`module` headers; Mathlib requires it of its dependents' imports) gets private-by-default declarations — the strongest encapsulation Lean has ([architect.md](architect.md)).
- **Pinned toolchain**: `lean-toolchain` names an exact release, never `stable` or `nightly`, and CI installs that release (`leanprover/lean-action` reads the file).
- **Axiom audit**: CI runs the audit — `leanprover/lean-action` with `axiom-audit: true` (allowlist `propext,Classical.choice,Quot.sound`) or `lake-check: true` on Linux ([cicd.md](cicd.md)).
- **CI**: build with `--wfail`, test, and lint are required steps of the workflow, never `continue-on-error`.

Audit every item against the project and list each gap as an unchecked item.
