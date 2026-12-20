---
aliases:
  - [Feature short name or acronym]
tags:
  - sdd
  - spec
  - [domain-tag]
created: YYYY-MM-DD
status: draft
related:
  - "[[constitution]]"
---

# Feature: [Name]

> [!info] Metadata
> **Author**: [name]
> **Branch**: [branch-name]

## 1. Overview

### Problem Statement
[What problem does this solve? Why does it matter?]

### Goal
[One sentence: what will be true when this is done?]

### Out of Scope
[Explicitly list what this feature does NOT include]

## 2. User Stories

### US-001: [Title]
AS A [role]
I WANT [capability]
SO THAT [benefit]

**Acceptance criteria:**
```
GIVEN [precondition]
WHEN [action]
THEN [expected result]
```

### US-002: [Title]
...

## 3. Functional Requirements

Use EARS notation. One heading per requirement, so `[[spec#FR-NNN]]` links resolve. When an SRS exists, reuse its FR-NNN IDs unchanged.

### FR-001

WHEN [condition] THE SYSTEM SHALL [behavior]

**Priority**: must
[Only for formal requirements (Formal Requirements section); omit both lines otherwise]
**Formal**: invariant | policy | algorithm
**Formal target**: L0 | L1 | L2

### FR-002

...

**Priority**: should

## 4. Non-Functional Requirements

Use `NFR-{CAT}-NNN` IDs (PERF, SEC, USE, REL, COM, MNT, POR), one heading per requirement. When an NFR document exists, reuse its IDs unchanged.

### NFR-PERF-001

[e.g., Response time < 200ms at p95]

### NFR-SEC-001

[e.g., All inputs sanitized, auth required]

### NFR-USE-001

[e.g., WCAG 2.1 AA compliance]

## 5. Data Model

[Entity descriptions. Key attributes and relationships. No implementation details — describe WHAT data exists, not HOW it's stored.]

| Entity | Description | Key Attributes |
|--------|-------------|----------------|
| [Name] | [What it represents] | [Important fields] |

## 6. Edge Cases and Error Handling

| Scenario | Expected Behavior |
|----------|-------------------|
| [Input is empty] | [System responds with...] |
| [Concurrent access] | [System handles by...] |
| [External service unavailable] | [System degrades to...] |

## 7. Success Criteria

Measurable metrics that prove the feature works:

| ID | Metric | Target |
|----|--------|--------|
| SC-001 | [e.g., Task completion rate] | [e.g., > 95%] |
| SC-002 | [e.g., Error rate] | [e.g., < 0.1%] |

## 8. Agent Boundaries

### Always (without asking)
- [e.g., Run tests after changes]
- [e.g., Follow existing code patterns]

### Ask First
- [e.g., Adding new dependencies]
- [e.g., Changing public API]

### Never
- [e.g., Commit secrets]
- [e.g., Modify unrelated code]

## 9. Open Questions

- [NEEDS CLARIFICATION: ...]

## 10. See Also

- [[constitution]] — project principles
- [[MOC-specs]] — all specifications
- [Links to related specs, docs, designs, discussions]
