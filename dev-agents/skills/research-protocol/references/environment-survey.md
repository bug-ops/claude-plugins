# Environment Survey

Language versions, runtimes, toolchains, and tooling age like dependencies do, but no lockfile command reports it. The survey answers three questions for every detected profile: which versions the project supports have reached end of life and should be dropped, which new versions it should start to support, and what raising the version floor would unlock in the code.

The profile's `researcher.md` section **Environment Survey** names the places where versions are declared, the official sources, the floor policy of the ecosystem, and what a higher floor unlocks. This file has the procedure.

## Version Support Policy

Take the policy from the first source that states one: the **Version Support Policy** section of `.claude/rules/continuous-improvement.md`, then `README`, `CONTRIBUTING`, or `SECURITY.md`. When none does, use the profile's default and say in the issue that it is a default. A project that deliberately supports an old version (a distribution's interpreter, a customer's runtime) is not a finding; its end-of-life date still goes into the playbook.

## Procedure

### 1. Inventory

List every component with the version the project declares and every place that declares it:

- **Language and runtime** — the manifest floor, version files, toolchain pins
- **CI** — version matrix, setup steps, runner images
- **Shipped environment** — `Dockerfile` and compose base images, devcontainer, deployment configuration
- **Tooling** — package manager, compiler or type checker, linter, formatter, test runner, build tool, tool managers

```bash
rg -n --hidden -g '!.git' '\b(node|python|go|bun|deno|pnpm|uv)(-version)?:|toolchain:|runs-on:|container:|image:' .github/workflows
rg -n --hidden -g '!.git' -g '*Dockerfile*' -g '*Containerfile*' '^(FROM|ARG .*VERSION)'
ls -d mise.toml .mise.toml .tool-versions .devcontainer 2>/dev/null
```

Places that disagree are a finding of their own: a floor that no CI job tests, a deployed runtime that CI does not cover, a linter target above or below the floor.

### 2. Status

For each component, read from the official source, never from memory: the newest stable release, the supported release lines, the end-of-life date of every line the project uses, and the next planned release. `https://endoflife.date/api/v1/products/<name>/` covers most runtimes, package managers, and base images (`nodejs`, `python`, `go`, `bun`, `deno`, `pnpm`, `lua`, `debian`, `ubuntu`, `alpine-linux`) and serves as a cross-check; it can lag a release by days, so the official source wins.

Classify each line: **supported**, **ending** (end of life within 6 months), **end of life**, or **new** (a stable line the project does not cover yet). Betas, release candidates, and lines that never reach LTS are not `new`; note them in the playbook with the expected release date.

### 3. Drop

For every end-of-life line: where it is declared, since when it gets no fixes, and what can go with it — CI legs, compatibility branches, polyfills and backport packages, conditional dependencies. Dropping a line that a published package supports is a floor raise: step 5 applies to it.

### 4. Add

For every new line:

1. Check that the key dependencies support it: their declared version range, prebuilt binaries, and changelogs. Each one that does not is a blocker — name it and link its upstream issue.
2. Read the release's migration notes and search the code for what it removes or changes.
3. Try it when a run costs little: build and test a scratch clone (`git clone . "$(mktemp -d)"`) with the new version, through the profile's per-command mechanism or the official Docker image. Never install or switch the machine's own toolchains, and never run it in the project's checkout. A project without tests gets a smoke test: import or start it and call one function. Record the result, or `not verified` with the reason.

A version that the declared range already admits but CI does not test gets the same trial. When the project fails there, users are already affected: that is a bug, not a new line to add.

### 5. Raise the floor

Evaluate a raise in every full survey, also when nothing is end of life. Recommend a concrete target version, or `keep` with the reason. Raise only for a named gain:

- **APIs and language features unlocked** — for each one, the code it replaces with `file:line`. A feature without a call site in this project is not an argument
- **Dependencies** — packages that the standard library or runtime replaces at the new floor, and updates that the current floor blocks
- **Build and runtime** — faster builds, smaller artifacts, security defaults, post-quantum support

Set against it the cost: a raise is a breaking change for a published package (follow the project's semver policy), and it cuts off consumers and platforms that still ship the old version. Choose the lowest floor that delivers the gain, not the newest release, and stay within the version support policy: when it covers every line that is not end of life, the target is at most the oldest such line. Name a gain that needs a higher floor as deferred, with the date the policy allows it.

## Priority

| Finding | Priority |
|---------|----------|
| Install, import, or tests fail on a stable version that the declared range admits | P1, label `bug`; P0 when users get that version by default |
| Shipped or deployed runtime, release toolchain, or base image past end of life | P1 |
| The same, ending within 6 months | P2 |
| End-of-life line still in the declared range or the CI matrix | P2 |
| Floor raise that unblocks a security fix or an update of a key dependency | P2 |
| Declared floor or deployed version not tested in CI; places that disagree | P2 |
| New stable or LTS line not covered | P3; P2 when users already get it by default |
| Floor raise with a named gain in the code | P3 |
| Tool behind by a major version, or its line past end of life | P3 |

A profile trigger that names another priority wins. A recommendation to `keep` files nothing.

## Filing

- One issue per component and decision; the drop of an end-of-life line and the floor raise it causes are one issue. Several tools of one toolchain that are only behind go into one issue.
- Labels: priority, `enhancement` (`bug` for a failure on an admitted version), and `environment`. Search first (`gh issue list --label environment --state open --limit 100`); update an open issue with a comment when a date, version, or blocker changed.
- An issue that waits for a dependency gets a real `blocked-by` relation when that dependency's update has an issue in this repository, otherwise a link to the upstream issue.
- No specification is needed. A failure on an admitted version uses the bug template; every other body carries the sections below, without `What it unlocks` when the change unlocks nothing in the code (a runner image, an action):

```markdown
## Current state
| Place | Declares |
|-------|----------|

## Support status
<release line, status, end-of-life date, source link>

## Proposal
<drop / add / raise to X.Y / keep in step>

## What it unlocks
| API or feature | Since | Replaces (file:line) |
|----------------|-------|----------------------|

## Cost and blockers
<breaking change or not, consumers affected, dependencies that do not support it, result of the trial run or `not verified`>

## Files to change
<every place from the inventory, so that none is missed>
```

## Boundaries with the Other Roles

- `arch-analyst` reports modern APIs that the **current** floor already allows. Whether to raise the floor, and the list of what that unlocks, belongs here.
- `security-analyst` reports advisories. An end-of-life runtime or toolchain is filed here, once; mention known advisories it leaves unfixed.
- A cryptographic library or runtime without post-quantum support stays a `pqc` issue; link it when the same version change fixes both.

## Playbook

Maintain `.local/testing/playbooks/environment.md`; create it on the first survey:

```markdown
# Environment

Policy: <the version support policy and where it is stated>

| Component | Declared in | Current | Newest stable | End of life | Last checked | Decision |
|-----------|-------------|---------|---------------|-------------|--------------|----------|
```

`Decision` is the issue link or `keep: <reason>`. A missing file means a full survey.

## Unchanged HEAD

Compare the playbook with the official sources only: lines that reached or came within 6 months of end of life since `Last checked`, and new stable releases. Repeat steps 3 to 5 for what changed and for `keep` decisions whose reason no longer holds.
