# Differential Testing

L0 compares the real code with the Lean model on generated inputs. The model is the oracle: when they disagree, one of them is wrong, and deciding which is the point of the exercise.

## Oracle Protocol

`formal/.lake/build/bin/oracle` (built by `lake build` in `formal/`) reads JSON Lines on stdin and answers one line per request:

```
→ {"op": "pop", "input": {"stack": [3, 1]}}
← {"ok": {"x": 3, "stack": [1]}}
→ {"op": "nope", "input": null}
← {"error": "unknown op: nope"}
```

Each op is one `handle` case in `formal/Oracle.lean` and appears under `oracle_ops` in `trace.yaml`. Keep the JSON shapes identical to what the code's serializer produces for the same values (`Option` as `null` or the value, structures as objects, `Nat` and `Int` as numbers), so the comparison is plain JSON equality. One process serves a whole test run; startup cost is paid once.

## Rust Harness

Copy `templates/oracle_harness.rs.tmpl` to `tests/oracle_diff.rs` and fill it in:

1. One arm in `rust()` per op: deserialize the input into the function's argument type, call the function, serialize the result with `json!`.
2. One `#[test]` per op calling `agree(op, strategy)`, with a proptest strategy that covers the requirement's whole input domain: empty, boundary, and large values, not only the happy path.
3. Dev-dependencies `proptest` and `serde_json` (check current versions first).
4. The tests carry `#[ignore = "needs the Lean oracle; …"]`, so `cargo test` and the project's check suite never need Lean. The `formal-diff` CI job runs `cargo test --test oracle_diff -- --ignored` with `FORMAL_ORACLE` and `PROPTEST_CASES`. Locally: `lake build` in `formal/`, then the same command.

Other stacks use the same protocol with their property-testing library (Hypothesis, fast-check, `testing/quick` or rapid): spawn the oracle once, write a line, read a line, compare JSON. Keep the file name `oracle_diff` and the same opt-in rule.

## When They Disagree

proptest shrinks the input to a minimal counterexample. Then:

1. Add the shrunk input to `REGRESSIONS` in the harness (fixed `(op, JSON)` pairs that run on every invocation): it never leaves.
2. Decide which side is wrong against the requirement text: `code` (a bug, fixed by the developer), `model` (a spec defect: sdd-orchestrator fixes the model, which voids the statement approval and goes back to the human), or `undecided` (the requirement is ambiguous: the question goes to the user).
3. Record it: `trace-check.py event oracle_divergence_found --by <agent> --requirements FR-… --field op=… --field input='<json>' --field code_output='<json>' --field model_output='<json>' --field verdict=code|model|undecided`.

A divergence is never fixed by changing the harness's comparison or narrowing the strategy.
