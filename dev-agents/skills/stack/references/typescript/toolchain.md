# TypeScript Toolchain Profile

Covers TypeScript and plain JavaScript on Node.js, Bun, and the browser. JavaScript mode (no `tsconfig.json`, no `typescript` dependency): skip type-check-only steps, keep everything else; JSDoc types plus `// @ts-check` are the type-safety tool there.

## Project Facts

- **Manifest**: `package.json`. Compiler config: `tsconfig.json` (follow `extends` and `references`).
- **Package manager**: the `packageManager` field wins; otherwise the lockfile decides — `pnpm-lock.yaml` → pnpm, `yarn.lock` → yarn, `bun.lock`/`bun.lockb` → bun, `package-lock.json` → npm. Use only that manager; never mix lockfiles, never edit a lockfile by hand.
- **Workspaces**: `pnpm-workspace.yaml` or the `workspaces` field; task runners `turbo.json` / `nx.json`. Run commands from the package that owns the change, or through the runner's filter (`pnpm --filter <pkg>`, `turbo run <task> --filter=<pkg>`).
- **Runtime and framework**: `engines.node`, `.nvmrc`/`.node-version`, `bun`/`deno.json`; framework from dependencies (React/Next.js, Svelte/SvelteKit, Vue/Nuxt, Vite, Express/Fastify/Hono). Follow the framework's conventions over generic advice.
- **Version policy**: never use a language feature, `lib` API, or Node API newer than `engines.node`, `tsconfig` `target`/`lib`, and the installed `typescript` version allow. Raising `engines.node` or the minimum TypeScript version of a published package is a breaking change.
- **Module system**: `"type": "module"` in `package.json` and `module`/`moduleResolution` in `tsconfig` (`nodenext`, `bundler`) decide import syntax and whether relative imports need the `.js` extension. Match them.
- **Strictness**: `strict: true` is the baseline; `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`, `noImplicitOverride` when the project has them. Never loosen compiler options to make code compile.
- **Dependencies**: add with the project's manager (`pnpm add`, `pnpm add -D` for dev-only); runtime dependencies only for code that ships. Check the current version (context7 or the registry) before adding one; prefer packages with bundled types over `@types/*` when both exist.
- **Dependency APIs**: never call one from memory. Check the installed version (`node_modules/<pkg>/package.json`) and verify the signature in its `.d.ts` files or the docs for that version. When `tsc` disagrees with your memory, the compiler is right.

## Commands

Prefer the project's `package.json` scripts (`<pm> run typecheck`, `lint`, `test`, `build`); they encode the CI setup. Defaults when no script exists — run local binaries through `<pm> exec` / `npx`, never global installs:

| Purpose | Command |
|---------|---------|
| Type check | `tsc --noEmit` (`tsc -b` with project references; `vue-tsc --noEmit`, `svelte-check` for those frameworks) |
| Lint | `eslint .` or `biome check .` — whichever the repo configures |
| Format check / fix | `prettier --check .` / `prettier --write .`, or `biome format .` / `biome format --write .` |
| Unit tests | `vitest run`, `jest`, or `node --test` — whichever the repo configures |
| End-to-end tests | `playwright test` (when configured) |
| Build | `<pm> run build` |
| Dependency audit | `npm audit --audit-level=high`, `pnpm audit --audit-level high`, `yarn npm audit`, `bun audit` |
| Outdated dependencies | `<pm> outdated` |
| Unused files, exports, dependencies | `knip` |
| Package publish check | `publint`, `attw --pack` (`@arethetypeswrong/cli`), `npm pack --dry-run` |
| Public API report | `api-extractor run` (when configured) |

**Quick check set** (while editing): the type check (it has no reliable per-file form), the linter on the touched files (`eslint <files>`, `biome check <files>`), and the related tests: `vitest related --run <files>`, `jest --findRelatedTests <files>`, or the touched package's test script in a monorepo.

**Full check suite** (once, on the final code before handoff; must match CI): type check, lint, format check, unit tests, build when the package is built or published. When the CI workflow runs other scripts or env vars, use those exactly.

## Documentation Conventions

- Every exported symbol gets a TSDoc `/** ... */` comment that explains *what* and *why*.
- Use `@param`, `@returns`, `@throws` for non-obvious contracts; add `@example` for non-trivial public APIs.
- Module overview: a file-level `/** @packageDocumentation */` comment for package entry points.
- Interface and type docs state the contract: what implementors guarantee, what callers may assume.
- Doc gate: the TypeDoc or API Extractor build when the repo configures one; otherwise `tsc` must pass with the comments intact.

## Markers and Comment Syntax

- Line comments: `// TODO(#123): ...`, `// TODO(review): ...`, `// ASSUMPTION: ...`.
- Type-system escape hatches carry a reason: `// @ts-expect-error -- <reason>` (never `@ts-ignore`), `as` casts and `!` non-null assertions get a one-line comment on why the runtime shape is guaranteed.
- Lint suppressions name the rule and the reason: `// eslint-disable-next-line <rule> -- <reason>`; never file-wide disables.

## Language Server

TypeScript and JavaScript form of the language-server rule in `stack/SKILL.md`.

- **Server**: `typescript-language-server --stdio` from `PATH`, for `.ts`, `.tsx`, `.mts`, `.cts`, `.js`, `.jsx`, `.mjs`, and `.cjs` files. It uses the workspace's `typescript` package when one is installed, otherwise its own, so its diagnostics can come from another compiler version than the type-check command.
- **Diagnostics**: compiler errors under the nearest `tsconfig.json`; in JavaScript mode only where `checkJs` or `// @ts-check` is on. ESLint and Biome findings are not part of them.
- **What to ask**: hover for the inferred type of an expression, the instantiated type of a generic call, and the signature of a dependency export at its installed version (an inferred `any` is a hole the lint rules also report); go to definition into the package's `.d.ts` before relying on an API; find references before changing an exported signature, a type, or an interface member; go to implementation on an interface or abstract member.
- **Limits**: `.vue`, `.svelte`, and `.astro` files are not covered; a file outside every `tsconfig.json` `include` is checked with default options; with project references, stale declaration output of a dependency package gives stale types until it is rebuilt. The commands above stay the gate.

## Post-Quantum Cryptography

TypeScript and JavaScript forms of the post-quantum rule in `stack/SKILL.md`. Versions are those of December 2026; check the current ones before you rely on them.

- **Runtime floor**: post-quantum algorithms come from the OpenSSL the runtime links, 3.5 or newer. Node.js bundles it from 22.20.0 and 24.5.0; a build linked to an external OpenSSL follows that library.
- **TLS**: leave `ecdhCurve` at its default (`auto`), which takes the OpenSSL group list; from 3.5 that list prefers the hybrid `X25519MLKEM768`. An explicit `ecdhCurve` list without a post-quantum group turns the hybrid off.
- **`node:crypto`**: ML-DSA from 24.6.0, ML-KEM (`crypto.encapsulate`, `crypto.decapsulate`) from 24.7.0, SLH-DSA from 24.8.0. The Node 22 documentation lists none of them.
- **Web Crypto (`crypto.subtle`)**: ML-KEM and ML-DSA from Node 24.7.0, at stability "Active development"; no SLH-DSA.
- **Tokens**: `jose` >= 6.1.0 handles `ML-DSA-44`, `ML-DSA-65`, and `ML-DSA-87` where the runtime's Web Crypto has them. `jsonwebtoken` has no post-quantum algorithm.
- **Pure JavaScript**: `@noble/post-quantum` implements ML-KEM, ML-DSA, and SLH-DSA, but is not independently audited and does not claim constant-time execution. Prefer the runtime's implementation; using the pure-JS one for secret-key operations is a `PQC gap` to record.
- **Classical-only packages**: `node-forge`, `elliptic`, `tweetnacl`, `jsonwebtoken`.
- **Bun and Deno**: Bun 1.4 and Deno 2.8.2 add ML-KEM and ML-DSA to Web Crypto; neither documents its TLS key-exchange default, so prove it with the handshake checks in `stack/SKILL.md`.
- **Browsers**: current Chrome and Firefox, and Apple's OS 26 releases, offer `X25519MLKEM768` by default; when a handshake stays classical, the gap is on the server, CDN, or proxy.

```bash
node -p process.versions.openssl      # 3.5 or newer
rg -n "ecdhCurve|generateKeyPair|createECDH|createDiffieHellman|createSign|RS256|ES256|PS256|EdDSA" --glob '!node_modules'
<pm> why <package>                    # for each classical-only package above
```

## Knowledge Skills

None. Verify newer language and runtime features against `engines.node`, `target`/`lib`, and the installed `typescript` version instead.
