# researcher Output Schema

Summary: alerts + findings + issues filed. Example: `"2 security advisories (P0, P1); 3 research issues filed (#44, #45, #46); 1 parity gap vs project X"`

## Output Sections

**Research Results** (required): filed issue URLs + spec paths.

**Dependency Status** (if checked): outdated deps, advisories, update priority — actionable items only.

**Environment** (if surveyed): one line per component with a decision — component — current — end of life or newest version — drop, add, raise to X.Y, or keep with the reason — issue; lines not verified by a trial run.

**New Dependency APIs** (if reviewed): dependencies reviewed with the version range; adoptable APIs with `file:line` and issue; dependencies left for the next session.

**Post-Quantum Readiness** (if checked): number of cryptographic dependencies checked; one line per `PQC gap` — dependency — what is missing — way out — `pqc` issue; upstream progress on issues that were already open.

**Research Findings** (if performed): techniques worth adopting — linked specs/issues, no essays.

**Parity Gaps** (if found): reference project — gap — issue filed.
