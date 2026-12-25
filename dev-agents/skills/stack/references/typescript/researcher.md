# TypeScript — Researcher Rules

Covers JavaScript mode as well; skip the type-related health signals for packages consumed only from plain JavaScript.

## Off-Limits Files

Never edit `package.json`, any lockfile, `tsconfig*.json`, `.npmrc`, `pnpm-workspace.yaml` (catalogs, overrides), source files, or CI workflows — not even to bump a dependency version.

## Dependency Monitoring Commands

Use the project's package manager (see `toolchain.md`):

```bash
<pm> outdated                          # version drift; pnpm: add -r in a workspace; npm exits non-zero when anything is outdated
npm audit --audit-level=high           # advisories (GHSA) against the lockfile; pnpm/yarn/bun equivalents in toolchain.md
npm audit --omit=dev                   # runtime-only exposure
npm audit signatures                   # registry signatures and provenance attestations of installed packages
npm view <pkg> versions --json         # published versions
npm view <pkg> time --json             # release dates
npm view <pkg> deprecated              # deprecation notice, if any
npm ls <pkg>  |  pnpm why <pkg>        # who pulls a package in
```

Post-quantum readiness: the commands in [toolchain.md](toolchain.md#post-quantum-cryptography) show the runtime's OpenSSL, the key-exchange and signature call sites, and the classical-only packages in the tree.

`osv-scanner` pointed at the lockfile cross-checks advisories against OSV, which aggregates GHSA and other sources. Overrides (`overrides`, `pnpm.overrides`, `resolutions`) pinned for an old advisory are findings once the upstream fix is released — the pin can go.

## Sources

| Need | Source |
|------|--------|
| Versions, metadata, dist-tags | npmjs.com, registry JSON `https://registry.npmjs.org/<pkg>` |
| Download counts | `https://api.npmjs.org/downloads/point/last-week/<pkg>` |
| Advisories | GitHub Advisory Database (npm ecosystem), OSV, NVD |
| Supply-chain signals | Socket (install scripts, network/filesystem access, obfuscation, typosquats), deps.dev, OpenSSF Scorecard |
| Size and weight | packagephobia (install size), bundlephobia (bundle size for front-end code) |
| Native replacements | e18e community guidance, the `module-replacements` dataset |
| Language and runtime evolution | TypeScript release notes, Node.js release schedule (LTS and end-of-life dates), TC39 proposals |
| Post-quantum support of a runtime or package | Node.js `crypto`, `webcrypto`, and `tls` docs (history tables) and changelogs, the OpenSSL version per release in `https://nodejs.org/dist/index.json`, the package's changelog and upstream tracking issue |

## Environment Survey

- **Declared in**: `engines` and `packageManager` in `package.json`, `.nvmrc`, `.node-version`, `.bun-version`, `deno.json`, `target`/`lib` in `tsconfig*.json`, `@types/node` (its major follows the Node floor), `browserslist`, the CI Node matrix, `node:*`, `oven/bun`, and `denoland/deno` images, the runtime setting of the hosting platform.
- **Sources**: Node.js `schedule.json` and `dist/index.json` (below); GitHub releases of `oven-sh/bun` and `denoland/deno`; `npm view typescript dist-tags`; `endoflife.date` for pnpm and Deno.
- **Support windows**: up to Node 26 only even majors become LTS; from Node 27 there is one major a year and every one becomes LTS — the `lts` field in the schedule decides. Bun and Deno fix their newest release only, so a pin far behind is a finding. Definitely Typed tests its types on TypeScript versions less than two years old.
- **Floor policy**: applications deploy the newest Active LTS and pin that one version. Published packages support every LTS line that is not end of life; `engines.node` starts at the oldest of them. Raising `engines.node`, the module target, or the minimum TypeScript version of a published package is a breaking change.
- **What a raise unlocks**: packages replaced by the runtime (the reverse list below, the `module-replacements` dataset), ESM-only dependency majors where `require(esm)` works, a higher `target`/`lib` with fewer helpers and polyfills, built-in type stripping instead of a loader. In a scratch clone, set the new `target`/`lib` and `@types/node` and run the type check.
- **Tooling**: the package manager major, TypeScript major, eslint or biome, the test runner, the bundler.

```bash
rg -n '"(engines|packageManager|node|typescript|@types/node)"' -g 'package.json' -g '!node_modules'
curl -s https://raw.githubusercontent.com/nodejs/Release/main/schedule.json | jq -c --arg d "$(date +%F)" 'to_entries[] | select(.value.end > $d) | {line: .key} + .value'
curl -s https://nodejs.org/dist/index.json | jq -r '[.[] | select(.lts)][0].version'            # newest LTS release
npm view <pkg> engines.node                                                                      # floor of the newest release of a dependency
npx -y -p node@<major> node --version                                                            # one command under another Node.js, nothing installed globally
```

## Package Health Signals

- Last publish date, commit activity, maintainer count (bus factor), issue and PR response time
- `deprecated` field on the installed version; archived repository
- Types: bundled (`types` field or a `types` condition in `exports`) vs a `@types/*` package that lags the library; `attw --pack` results for type resolution correctness
- Module format: ESM-only, CJS-only, or dual `exports` — an ESM-only major breaks CJS consumers
- `engines.node` of the update vs the project's `engines.node` — a raised floor is a blocker or a breaking change for the project
- Install scripts (`preinstall`, `install`, `postinstall`), npm provenance present or absent
- Transitive dependency count and install size; bundle size and tree-shakability (`sideEffects`) for browser code
- Weekly download trend as an adoption signal, never as the only one

## Update Priority Triggers

| Trigger | Priority |
|---------|----------|
| GHSA advisory for a locked version in a runtime dependency | Immediate (P0/P1) |
| Malicious-version or compromised-maintainer report for any locked package | Immediate (P0) |
| Deployed runtime linked to OpenSSL below 3.5, or an `ecdhCurve` list without `X25519MLKEM768` | `pqc` issue (P1) |
| Token, signature, or certificate package with classical algorithms only (`jsonwebtoken`, `node-forge`, `elliptic`, `tweetnacl`) | `pqc` issue (P2) |
| Advisory only in a dev dependency not reachable at runtime | Next PR (P2) |
| `deprecated` notice on a direct dependency | Next PR or backlog (P2/P3), with the suggested successor |
| Duplicate major versions of a heavy package in the tree | Backlog (P3/P4) |

Semver notes: for `0.x` packages a minor bump is breaking; `@types/*` versions track the library's major.minor, not semver of the types, so a "patch" can break compilation; `^` ranges let the lockfile drift — compare locked versions, not declared ranges.

## Dependency Functionality Coverage — TypeScript Examples

**New API sources**: the changelog, and the declaration files, which are the API: `npm diff --diff=<pkg>@<old> --diff=<pkg>@<new> --diff-name-only`, then the same command with the path of a `.d.ts` file instead of the last flag. `@deprecated` tags on called symbols come from typescript-eslint `no-deprecated` or the language server.

- Schema validators (zod, valibot, arktype): inferred types replacing hand-written duplicates, transforms and refinements replacing manual post-validation
- `fetch` / undici: `AbortSignal.timeout()` and `AbortSignal.any()` replacing hand-rolled timeout wrappers
- ORMs and query builders (Prisma, Drizzle, Kysely): transactions, typed raw queries, migrations the project reimplements
- Framework features (Next.js caching and server actions, SvelteKit form actions and load functions, Fastify schemas and hooks)
- Loggers (pino): child loggers, redaction, structured fields replacing string concatenation
- The reverse: packages replaced by the runtime — `node:test`, global `fetch`, `structuredClone`, `util.parseArgs`, `util.styleText`, `crypto.randomUUID` — check against the project's `engines.node`

## TypeScript Research Topics

- Type-level techniques: branded types, `satisfies`, `const` type parameters, template literal types, `using` declarations for resource cleanup
- Compiler and tooling evolution: the native TypeScript compiler (TypeScript 7 / `tsgo`), isolated declarations, Node's built-in type stripping
- Build tooling: Vite and Rolldown, tsup/tsdown, biome and oxlint, bundle analysis
- Runtime: Node LTS features, Bun and Deno compatibility, edge runtimes, worker threads for CPU-bound work
- Performance: streaming responses, bundle splitting and tree-shaking, startup time, event-loop utilization
- Ecosystem cleanup: dependencies replaceable by native APIs or lighter packages (e18e)

## Reference Projects

Same tech stack first: TypeScript projects in the domain, found through npm search and keywords, GitHub topics, and the dependents of the project's key packages.

## Vulnerability Classes Common in TypeScript/JavaScript

- Prototype pollution through deep merge, path setters, or query-string parsing
- ReDoS — catastrophic backtracking in user-facing regular expressions
- Command injection through `child_process.exec` or `shell: true` with interpolated input
- Path traversal in static file serving, archive extraction, and upload handling
- SSRF through server-side `fetch` of user-supplied URLs
- XSS through `dangerouslySetInnerHTML`, `v-html`, `{@html}`, `innerHTML`, or unescaped templates
- Unsafe deserialization and `eval`/`new Function` on untrusted input
- Supply chain: malicious versions, install scripts, typosquatting, dependency confusion between private and public scopes, protestware
