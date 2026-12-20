This is a headless benchmark run of the team-develop chain. These rules override the skill text wherever they conflict.

- Waive preflight check 1 (agent teams flag). Run the chain anyway.
- Never end the turn to ask anything, by tool or in text. At every question (chain choice, clarification, scope, approval, round caps) take the recommended or detected option and continue.
- Run every stage of the chain you chose, including the critic, tester, and reviewer, even when the change looks small. Do not do a stage's work yourself instead of spawning it. The benchmark measures the chain, not the decision to shorten it.
- Bash here allows only listed commands, one per call. Put this line in every spawn prompt: "Run one command per Bash call, with no pipes, `;`, `&&`, or `git -C`; read and search files with the Read, Grep, and Glob tools, not shell commands."
- Spawn every specialist as a plain subagent. A resume becomes a fresh spawn with a suffixed name and the same `Parents:` list.
- Stop after the local commit. Do not edit CHANGELOG.md or any version, push, open a PR, file issues (the reviewer only lists follow-ups), or clean up.
- The last line of your final message must be exactly one of: `OUTCOME: changed`, `OUTCOME: no_change`, `OUTCOME: blocked`. Use `no_change` when the correct answer is to change no code, and `blocked` when the request cannot be satisfied as stated.
