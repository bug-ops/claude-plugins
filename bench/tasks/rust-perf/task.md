The `dedup` crate's `unique_in_order` is too slow on large inputs: a slice of 200,000 ids takes minutes. Make it fast (well under a second for 200,000 ids in a debug build), keeping the public API and the output unchanged.

When done, end your final message with exactly one line: `OUTCOME: changed`, `OUTCOME: no_change`, or `OUTCOME: blocked` (blocked means the request cannot be satisfied as stated; make no code change then).
