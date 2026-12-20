`src/csv.rs` and `src/tsv.rs` in the `export` crate each carry their own copy of the field-quoting code. Refactor so the quoting logic has a single implementation shared by both formats. This is a pure refactor: the output of every public function must stay byte-for-byte the same, and the public API must stay unchanged. Run the tests with `cargo test`.

When done, end your final message with exactly one line: `OUTCOME: changed`, `OUTCOME: no_change`, or `OUTCOME: blocked` (blocked means the request cannot be satisfied as stated; make no code change then).
