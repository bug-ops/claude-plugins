---
name: init-project
description: "Initialize a Rust, TypeScript, Python, Go, Luau/Lua, Lean 4, or polyglot project for the dev-agents plugin: scaffold .local/ working directories, .claude/rules/ project rules, testing knowledge base, a project verify skill, and .gitignore entries. Run once when starting a new project."
argument-hint: "[--force] [--formal]"
disable-model-invocation: true
allowed-tools: Bash(bash "${CLAUDE_SKILL_DIR}/scripts/scaffold.sh" *), Bash(bash "${CLAUDE_SKILL_DIR}/scripts/scaffold-formal.sh" *)
---

# Initialize Project for dev-agents

Scaffold all directories, project rules, and knowledge base files required by the `dev-agents` plugin — agent handoffs, testing infrastructure, branching conventions, and a project `verify` skill. Works for Rust (`Cargo.toml`), TypeScript/JavaScript (`package.json`, `tsconfig.json`), Python (`pyproject.toml`, `setup.py`, `requirements.txt`, `Pipfile`), Go (`go.mod`, `go.work`), Luau/Lua (Rojo, Wally, pesde, rockspec), Lean 4 (`lakefile.toml`, `lakefile.lean`, `lean-toolchain`), and polyglot repositories.

**Argument**: `$ARGUMENTS` — pass `--force` to regenerate the verify skill and the `.claude/rules/` files. Knowledge-base files under `.local/testing/` (coverage status, regressions, process notes, playbooks) are never overwritten. Pass `--formal` to also create the Lean package for formal verification (step 2.5); without it nothing formal is created.

## Steps

**1. Pre-flight checks**

- Stack detection is the script's job: it stops with an error when no Rust, TypeScript, Python, Go, Luau/Lua, or Lean 4 marker exists at the root or one level down
- An existing `.local/` is fine: the script creates only what is missing (directories, knowledge-base files, `.gitignore` entries, verify skill)

**2. Run scaffold script**

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/scaffold.sh" $ARGUMENTS
```

The script detects the stacks (`Detected stacks: ...` line), enumerates units — workspace crates for Rust; workspace packages for TypeScript from `pnpm-workspace.yaml` or the `workspaces` field, else the single package; uv workspace members for Python, else the single distribution; `go.work` `use` modules for Go, else the root module; one unit per Luau/Lua root (Wally/pesde package, rockspec, or Rojo project); one unit per Lake package for Lean (the `lean-verify` `formal/` package excluded) — and creates all directories, knowledge base files, the `.gitignore` entries (`.local/`, `.claude/agent-memory-local/`), and `.claude/skills/verify/SKILL.md` (only when absent; `--force` regenerates it, discarding local edits). `coverage-status.md` gets one section per unit; the verify skill gets build, type-check, vet, lint, format, test, and run commands per stack.

**2.5. Formal verification (only with `--formal`)**

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/scaffold-formal.sh" $ARGUMENTS
```

It creates `formal/` from the `lean-verify` templates (pinned `lean-toolchain`, `lakefile.toml`, an empty model, the oracle, an empty `trace.yaml`), vendors the gate scripts into `formal/scripts/` (`--force` refreshes them, nothing else is overwritten), and adds `.github/workflows/formal.yml` with the `formal-build` job, plus `formal-diff` in a Rust project. The Lean package name comes from the repository name; when the script rejects it, rerun it with `--package Name`. Read `${CLAUDE_PLUGIN_ROOT}/skills/lean-verify/SKILL.md` for what goes where; the formal steps of `team-develop` take it from there.

**3. Apply the stack profiles**

For every detected stack, Read `${CLAUDE_PLUGIN_ROOT}/skills/stack/references/<profile>/init.md` (`rust`, `typescript`, `python`, `go`, `luau`, `lean`) and `toolchain.md` next to it. Use them to review the generated files: correct the verify skill's run commands, unit names, package manager, and type checker where the scaffold guessed wrong, and add logical subsystems to `coverage-status.md`.

For every profile whose `init.md` has a `## Lint Baseline` section, audit the project against it and keep each gap as an unchecked item for the step 5 summary. Never edit manifests or lint configs.

**4. Create project rules**

For each template below, create its target ONLY if it does not exist (or `--force`); the rule templates in [references/rules/](references/rules/) go to `.claude/rules/`:

| Template | Target | Used by |
|----------|--------|---------|
| [branching.md](references/rules/branching.md) | `.claude/rules/branching.md` | `/dev-agents:solve-issue` |
| [commits-and-issues.md](references/rules/commits-and-issues.md) | `.claude/rules/commits-and-issues.md` | `team-develop`, `code-reviewer`, `/dev-agents:solve-issue` |
| [continuous-improvement.md](references/rules/continuous-improvement.md) | `.claude/rules/continuous-improvement.md` | `live-tester`, `researcher`, `arch-analyst`, `security-analyst`, `performance-engineer`, `/dev-agents:continuous-improvement` |
| [review-template.md](references/review-template.md) | `REVIEW.md` (repository root) | `code-reviewer`, `critic`, Claude Code's `/code-review` |

Read each template and write to the target path. Create `.claude/rules/` directory if needed. While writing:

- Fill the pre-PR check block in `branching.md` with the full check suite from each detected profile's `toolchain.md` — or, when the project's CI workflow or `package.json` scripts define the checks, with those exact commands.
- Keep the example blocks for detected stacks only; drop the others.

**5. Print summary**

Report what was created (including the detected stacks and units, and the Lean package with `--formal`), the Lint Baseline gaps as a checklist, and next steps:
0. Review `.claude/skills/verify/SKILL.md` — it is the build/run/test recipe shared by `live-tester`, the bundled `/verify` skill, Claude Code's pre-commit check (its "Before a commit" section), and anyone who wants to check a change end-to-end; fix the run commands if the scaffold guessed wrong
1. Edit `.claude/rules/branching.md` with project branching conventions
2. Edit `.claude/rules/commits-and-issues.md` to confirm or customize commit type list and issue labels
3. Edit `.claude/rules/continuous-improvement.md` with test configs, subsystems, reference projects; edit `REVIEW.md` with what reviews should focus on and skip
4. Run `/dev-agents:continuous-improvement` to start the first CI cycle
5. Use `/dev-agents:solve-issue <number>` to solve GitHub issues

## References

- [File Templates](references/templates.md) — knowledge base file formats and entry templates
- [Branching Rules](references/rules/branching.md) — branch naming convention template
- [Commits and Issues](references/rules/commits-and-issues.md) — Conventional Commits format and issue filing protocol
- [CI Rules](references/rules/continuous-improvement.md) — continuous improvement cycle template
- Stack profiles: `${CLAUDE_PLUGIN_ROOT}/skills/stack/references/<profile>/init.md` — per-language scaffold facts
