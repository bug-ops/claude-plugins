# Commit Messages and Issue Guidelines

This file is read by `team-develop`, `code-reviewer`, and `/dev-agents:solve-issue`.
Customize sections below for this project.

## Commit Message Format

Follow the [Conventional Commits 1.0.0 specification](https://www.conventionalcommits.org/en/v1.0.0/#specification).

### Structure

```
<type>[optional scope]: <description>

[optional body]

[optional footer(s)]
```

### Rules

- Imperative, present-tense description, no trailing period: `feat(auth): add token refresh`.
- Scope is optional, a noun in parentheses.
- `!` after the type/scope or a `BREAKING CHANGE:` footer marks a breaking change (MAJOR); `feat` is MINOR, `fix` is PATCH, other types imply no bump.

### Allowed Types

| Type | Semver | Use for |
|------|--------|---------|
| `feat` | MINOR | New feature visible to the user |
| `fix` | PATCH | Bug fix visible to the user |
| `docs` | — | Documentation only |
| `style` | — | Formatting, whitespace — no logic change |
| `refactor` | — | Code restructure without behavior change |
| `test` | — | Adding or correcting tests |
| `build` | — | Build system, dependency updates |
| `ci` | — | CI/CD pipeline changes |
| `perf` | — | Performance improvement |
| `chore` | — | Housekeeping (version bumps, lock files) |
| `release` | — | Release preparation commits |

### Example

```
refactor(api)!: ship ESM only

BREAKING CHANGE: the CommonJS entry point is removed, use import instead of require
```

### Anti-patterns

- Do not use past tense: ~~"added support"~~ → `feat: add support`
- Do not use vague types: ~~`update: ...`~~ — pick a specific type from the table
- Do not mention AI tools, co-authors, or generation in commit messages
- Do not use emoji in commit messages

## Issue Guidelines

### Severity Labels

| Severity | Label | Description | Action |
|----------|-------|-------------|--------|
| Critical | P0 | Broken core functionality, data loss, security | File immediately, dedicate fix session |
| High | P1 | Degraded UX, incorrect non-destructive behavior | File and prioritize for next PR |
| Medium | P2 | Suboptimal behavior, minor inconsistency | File with `bug` or `enhancement` |
| Low | P3 | Cosmetic, edge case unlikely in practice | Backlog |
| Nice-to-have | P4 | Research ideas, future enhancements | File with `research` label |

### Filing Protocol

1. **Reproduce** — confirm the issue is consistent, not a one-off fluke
2. **Check duplicates** before filing:
   ```bash
   gh issue list --state open --limit 100 --json number,title,labels
   ```
3. **File** via `gh issue create` with:
   - Title: short imperative description of the problem (not the fix)
   - Body: use the template below
   - Type: the issue type (`--type Bug`, `Feature`, or `Task`), where the repository has types
   - Labels: priority label (P0–P4) + category (`bug`, `enhancement`, `research`)
4. **Link** related issues with real relations (`--blocked-by`, `--blocking`, `--parent`), not text mentions

GitHub mechanics — issue types, relations, statuses, duplicate search, closing — follow the `dev-agents:github-issues` skill.

### Issue Title Conventions

- Describe the problem, not the fix: `parser crashes on empty input` not `fix parser crash`
- Use lowercase, no trailing period
- Be specific: mention the component or context if helpful

### Issue Body Template

```markdown
## Description
[What happened and why it matters]

## Reproduction Steps
1. [Step one]
2. [Step two]
3. Observe: [...]

## Expected Behavior
[What should happen]

## Actual Behavior
[What actually happened]

## Environment
- Version: [project version or commit]
- Toolchain / runtime: [e.g. rustc 1.90, Node.js 22.x, Python 3.13, Go 1.27, Lean 4.37.1, package manager version]
- Features / config: [feature flags, build mode, relevant config]

## Logs / Evidence
[Relevant excerpts]
```

### Triage Rules

- Issues labeled `wontfix` or `duplicate` are skipped in future cycles
- When a previously filed issue is no longer reproducible, add a comment with verification result
- After a fix lands, re-run the original scenario and update the issue
