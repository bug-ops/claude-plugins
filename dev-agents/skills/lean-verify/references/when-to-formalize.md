# When to Formalize

A `Formal` tag costs a model, statements, a human review, and CI time. Tag a requirement only when all three hold:

1. **Crisp property.** It can be written as a total function's input/output relation, an invariant over states, or an allow/deny rule over a finite description of a request. "Responds quickly", "is user friendly", or "works correctly" never qualify.
2. **Pure core.** The behaviour lives, or can be moved by the architect, into code with no I/O, clock, randomness, or concurrency. The model describes that core; the shell around it stays tested the usual way.
3. **Expensive failure.** A defect would corrupt data, leak access, lose money, or break a protocol peer, and ordinary tests have missed this class of bug before (or the input space is too large to enumerate).

Good candidates: parsers and serializers with a round-trip law, pointer and path resolution (RFC 6901), access-control and quota policies, state machines with forbidden transitions, merge and reconciliation algorithms, numeric conversions with overflow rules, ordering and deduplication invariants.

Poor candidates: UI, logging, configuration plumbing, performance targets, anything defined by an external service's behaviour, and code behind `unsafe` or FFI.

## Kinds

| `Formal` | States | Typical statement |
|---|---|---|
| `invariant` | A property every reachable state or output keeps | `∀ s op, wf s → wf (step s op)` |
| `policy` | Which requests are allowed or denied | `∀ req, decide req = allow ↔ rule req` |
| `algorithm` | The output's relation to the input | `∀ x, decode (encode x) = some x` |

## Target

Default `Formal target` is `L1`. Choose `L0` when only the oracle is worth it (the model is clear but statements would restate it), and `L2` only when the team commits to proofs for it. `L3` is not available yet.

## Limit

At most **3** formal requirements per feature. More needs a written justification from the architect in the plan (why each is crisp, pure, and expensive); the critic checks it.
