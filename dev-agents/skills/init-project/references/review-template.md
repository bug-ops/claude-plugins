# Review rules

Read by Claude Code's `/code-review` and by the dev-agents `code-reviewer` and `critic`. These rules override the generic review checklists where they conflict; they never relax security or the stack profile's safety rules.

## Focus

<!-- What matters most in this repository, in priority order. -->
- Correctness of public API behaviour and error handling
- Tests for every changed behaviour

## Skip

<!-- Finding classes not worth a review comment here. -->
- Style that the formatter or linter already enforces
- Renames and refactors outside the changed lines

## Nits

At most 3 NITPICK findings per review; drop the rest.

## Evidence

A finding that claims code behaves wrongly comes with a failing test, a reproducer, or a command and its output.
