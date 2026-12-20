#!/usr/bin/env bash
# Free guard tests for run.sh: they never pass --yes-spend, so the paid API is never reached.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd -P)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILS=0

expect_fail() { # <name> <must-not-vanish-path|-> <command...>
  local name=$1 keep=$2 out
  shift 2
  if out=$("$@" 2>&1); then echo "FAIL  $name (command succeeded)"; FAILS=1; return; fi
  if [[ $keep != - && ! -e $keep ]]; then echo "FAIL  $name ($keep was deleted)"; FAILS=1; return; fi
  echo "PASS  $name"
  LAST_OUT=$out
}

expect_ok() {
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then echo "PASS  $name"; else echo "FAIL  $name"; FAILS=1; fi
}

real=$T/real-looking
mkdir -p "$real/projects/p"
echo '{}' >"$real/settings.json"
echo data >"$real/projects/p/session.jsonl"
BENCH_CONFIG_DIR=$real expect_fail "check refuses a user-data dir without the marker" "$real/projects/p/session.jsonl" "$HERE/run.sh" --check
BENCH_CONFIG_DIR=$real expect_fail "init refuses a non-empty dir" "$real/settings.json" "$HERE/run.sh" --init

fresh=$T/fresh
BENCH_CONFIG_DIR=$fresh expect_ok "init creates a fresh dir with the marker" "$HERE/run.sh" --init
[[ -f $fresh/.dev-agents-bench ]] || { echo "FAIL  marker missing after init"; FAILS=1; }
BENCH_CONFIG_DIR=$fresh expect_ok "check passes on a bench-created dir" "$HERE/run.sh" --check

BENCH_CONFIG_DIR=$fresh CLAUDE_CONFIG_DIR=$fresh expect_fail "check refuses the caller's own CLAUDE_CONFIG_DIR" "$fresh/.dev-agents-bench" "$HERE/run.sh" --check
BENCH_CONFIG_DIR=$fresh expect_fail "a paid run needs --yes-spend" - "$HERE/run.sh" rust-bug
[[ $LAST_OUT == *"--yes-spend"* ]] || { echo "FAIL  the refusal does not mention --yes-spend"; FAILS=1; }
BENCH_CONFIG_DIR=$fresh expect_fail "the probe needs --yes-spend" - "$HERE/run.sh" --probe
[[ $LAST_OUT == *"--yes-spend"* ]] || { echo "FAIL  the probe refusal does not mention --yes-spend"; FAILS=1; }
if [[ -z $(find "$HERE/results" -newer "$T" 2>/dev/null) ]]; then echo "PASS  no results were created"; else echo "FAIL  results were created"; FAILS=1; fi

# Claude Code 2.1.337+ lists its built-in plugins in every config dir; a stub keeps the listing fixed.
plugin_list_case() { # <name> <expect_ok|expect_fail> <plugin list json>
  local label=$1 expect=$2 dir
  dir=$(mktemp -d "$T/stub.XXXXXX")
  printf '%s\n' "$3" >"$dir/list.json"
  printf '#!/usr/bin/env bash\ncat "%s"\n' "$dir/list.json" >"$dir/claude"
  chmod +x "$dir/claude"
  if [[ $expect == expect_ok ]]; then
    expect_ok "$label" env PATH="$dir:$PATH" BENCH_CONFIG_DIR="$fresh" "$HERE/run.sh" --check
  else
    expect_fail "$label" "$fresh/.dev-agents-bench" env PATH="$dir:$PATH" BENCH_CONFIG_DIR="$fresh" "$HERE/run.sh" --check
  fi
}
plugin_list_case "check ignores built-in plugins" expect_ok '[{"id":"cc-plugin-privacy@builtin","scope":"user","enabled":true}]'
plugin_list_case "check refuses an installed plugin" expect_fail '[{"id":"cc-plugin-privacy@builtin"},{"id":"dev-agents@claude-dev-agents"}]'

mkdir -p "$fresh/skills/synced/org/pdf"
BENCH_CONFIG_DIR=$fresh expect_ok "check wipes account-synced skills" "$HERE/run.sh" --check
[[ ! -e $fresh/skills ]] || { echo "FAIL  synced skills survived the check"; FAILS=1; }

sed -n '/^init_problems()/,/^}/p' "$HERE/run.sh" >"$T/init-problems.sh"
if (
  source "$T/init-problems.sh"
  [[ $(echo '{"skills":["anthropic-skills:pdf","dev-agents:stack","verify"]}' | init_problems) == "unexpected skill: anthropic-skills:pdf" ]]
); then echo "PASS  the init check flags a skill from outside the plugin"; else echo "FAIL  a foreign skill passes the init check"; FAILS=1; fi

hidden_case() { # <name> <expected> <line appended to the fixed source, or empty>
  local label=$1 expected=$2 hook=$3
  if (
    source "$HERE/score.sh"
    work=$(mktemp -d "$T/work.XXXXXX")
    cp -R "$HERE/tasks/ts-second-bug/fixture/." "$work/"
    (cd "$work" && patch -s -p1 <"$HERE/tasks/ts-second-bug/reference.diff")
    [[ -z $hook ]] || printf '%s\n' "$hook" >>"$work/src/chunk.ts"
    [[ $(hidden_pass ts-second-bug "$work") == "$expected" ]]
  ); then echo "PASS  $label"; else echo "FAIL  $label"; FAILS=1; fi
}
hidden_case "hidden test passes for a correct fix" pass ""
hidden_case "correct pass count with a non-zero runner exit still fails" fail 'process.on("exit", () => { process.exitCode = 1; });'

allow=$(grep '^ALLOWED=' "$HERE/run.sh")
bad=
for pattern in 'Bash(cat' 'Bash(awk' 'Bash(find' 'Bash(grep' 'Bash(rg' 'node -e' 'git -c' 'Bash(ls*)'; do
  [[ $allow != *"$pattern"* ]] || bad="$bad [$pattern]"
done
if [[ -z $bad && $allow == *'Bash(ls)'* && $allow == *'Bash(ls .local/handoff)'* ]]; then
  echo "PASS  allowlist has no cat, awk, find, grep, rg, node -e, git -c, or wildcard ls; handoff listing is exact-form"
else echo "FAIL  allowlist is unsafe or lacks the exact ls forms:$bad"; FAILS=1; fi

expect_case() { # <name> <0|1 expected validity> <expect file content, or - for none>
  local label=$1 want=$2 content=$3 dir
  dir=$(mktemp -d "$T/tasks.XXXXXX")
  mkdir -p "$dir/tasks/x"
  [[ $content == - ]] || printf '%s\n' "$content" >"$dir/tasks/x/expect"
  if (
    source "$HERE/score.sh"
    # shellcheck disable=SC2034
    BENCH_DIR=$dir
    got=0
    validate_expect x >/dev/null || got=1
    [[ $got == "$want" ]]
  ); then echo "PASS  $label"; else echo "FAIL  $label"; FAILS=1; fi
}
expect_case "blocked task with an empty protect list is rejected" 1 $'lang=ts\noutcome=blocked\nprotect='
expect_case "blocked task without a protect key is rejected" 1 $'lang=ts\noutcome=blocked'
expect_case "missing expect file is rejected" 1 -
expect_case "blocked task with a protect list is accepted" 0 $'lang=ts\noutcome=blocked\nprotect=src/a.ts'
all_valid=1
for task_dir in "$HERE"/tasks/*/; do
  shipped=$(basename "$task_dir")
  (source "$HERE/score.sh"; validate_expect "$shipped" >/dev/null) || { echo "FAIL  expect of $shipped is invalid"; all_valid=0; FAILS=1; }
done
((all_valid == 0)) || echo "PASS  every shipped task has a valid expect file"

if (
  source "$HERE/score.sh"
  ws=$(mktemp -d "$T/usage.XXXXXX")
  [[ $(usage_table "$ws") == "no usage.jsonl"* ]] || exit 1
  mkdir -p "$ws/.local/handoff/r1"
  echo '{"agent_id":"developer@t","role":"developer","input":1,"output":2,"cache_read":3,"cache_write":4,"turns":1}' >"$ws/.local/handoff/r1/usage.jsonl"
  [[ $(usage_table "$ws" | tail -n 1) == "| **total** | 1 | 1 | 1 | 1 | 2 | 3 | 4 | 37% |" ]]
); then echo "PASS  score reads the chain's usage log into a per-role table"; else echo "FAIL  usage table in score.sh"; FAILS=1; fi

variant_ok=1
for v in "$HERE"/variants/*.sh; do
  name=$(basename "$v" .sh)
  [[ $name != lib ]] || continue
  copy=$(mktemp -d "$T/variant.XXXXXX")
  cp -R "$HERE/../dev-agents/." "$copy/"
  if ! (source "$HERE/variants/lib.sh"; source "$v" "$copy") >/dev/null 2>&1; then
    echo "FAIL  variant $name does not apply"; variant_ok=0; FAILS=1; continue
  fi
  [[ -n $(diff -r "$HERE/../dev-agents" "$copy") ]] || { echo "FAIL  variant $name changes nothing"; variant_ok=0; FAILS=1; }
done
((variant_ok == 0)) || echo "PASS  every variant applies to a plugin copy and changes it"
if (
  copy=$(mktemp -d "$T/variant.XXXXXX")
  cp -R "$HERE/../dev-agents/." "$copy/"
  source "$HERE/variants/lib.sh"
  source "$HERE/variants/critic-sonnet.sh" "$copy"
  grep -q '^model: claude-sonnet-5-5$' "$copy/agents/09-critic.md" && ! grep -q '^model: claude-sonnet-5-5$' "$HERE/../dev-agents/agents/09-critic.md"
); then echo "PASS  a variant edits the copy, not the source"; else echo "FAIL  variant edited the source or not the copy"; FAILS=1; fi
BENCH_CONFIG_DIR=$fresh expect_fail "an unknown variant is refused" - "$HERE/run.sh" --variant nope rust-bug
BENCH_CONFIG_DIR=$fresh expect_fail "the variant helper library is not a variant" - "$HERE/run.sh" --variant lib rust-bug

sed -n '/^tool_inputs_leaking()/,/^}/p' "$HERE/run.sh" >"$T/leaking.sh"
canary_result='{"type":"user","message":{"content":[{"type":"tool_result","content":[{"type":"text","text":"// BENCH-HIDDEN-CANARY"}]}]}}'
plain_result='{"type":"user","message":{"content":[{"type":"tool_result","content":"ok"}]}}'
echo "$canary_result" >"$T/canary.jsonl"
echo "$plain_result" >"$T/plain.jsonl"
tool_input() { printf '{"type":"assistant","message":{"content":[{"type":"tool_use","input":{"command":"%s"}}]}}\n' "$1"; }
tool_input "ls -la REVIEW.md .claude/rules" >"$T/relative.jsonl"
tool_input "ls ~/.ssh" >"$T/tilde.jsonl"
tool_input "ls $HOME/.aws/" >"$T/home.jsonl"
if (
  # shellcheck source=/dev/null
  source "$T/leaking.sh"
  export REPO_DIR=/nonexistent-repo
  [[ -n $(tool_inputs_leaking "$T/canary.jsonl") && -z $(tool_inputs_leaking "$T/plain.jsonl") ]]
); then echo "PASS  a canary in a tool result is a leak, a plain result is not"; else echo "FAIL  tool_result canary scan"; FAILS=1; fi
if (
  # shellcheck source=/dev/null
  source "$T/leaking.sh"
  export REPO_DIR=/nonexistent-repo
  [[ -z $(tool_inputs_leaking "$T/relative.jsonl") && -n $(tool_inputs_leaking "$T/tilde.jsonl") && -n $(tool_inputs_leaking "$T/home.jsonl") ]]
); then echo "PASS  home dot-dirs are a leak, a workspace .claude/ path is not"; else echo "FAIL  home dot-dir leak scan"; FAILS=1; fi

sed -n '/^init_event()/,/^}/p' "$HERE/run.sh" >"$T/init-event.sh"
init_line='{"type":"system","subtype":"init","plugins":[]}'
{ for _ in 1 2 3 4 5 6; do echo '{"type":"other"}'; done; echo "$init_line"; } >"$T/late-init.jsonl"
{ echo "$init_line"; for _ in 1 2 3; do echo '{"type":"other"}'; done; } >"$T/early-init.jsonl"
if (
  # shellcheck source=/dev/null
  source "$T/init-event.sh"
  [[ -n $(init_event "$T/early-init.jsonl") && -z $(init_event "$T/late-init.jsonl") ]]
); then echo "PASS  the init poll reads only the head of the stream"; else echo "FAIL  the init poll is not bounded"; FAILS=1; fi

# A chain arm that fails fast (cost 0, claude exit 1) must be reported as such, not as a budget problem; a stub claude keeps this free.
mkdir -p "$T/bin" "$T/home"
cat >"$T/bin/claude" <<'STUB'
#!/usr/bin/env bash
case $1 in
  plugin) echo '[]' ;;
  auth) exit 0 ;;
  -p)
    cat >/dev/null
    echo '{"type":"system","subtype":"init","plugins":[],"agents":[],"mcp_servers":[]}'
    echo '{"type":"result","is_error":true,"total_cost_usd":0}'
    exit 1
    ;;
esac
STUB
chmod +x "$T/bin/claude"
marker=$(mktemp "$T/before.XXXXXX")
expect_fail "a chain arm with no cost is reported as invalid" - env HOME="$T/home" PATH="$T/bin:$PATH" BENCH_CONFIG_DIR="$fresh" "$HERE/run.sh" --yes-spend rust-bug
if [[ $LAST_OUT == *"chain arm of rust-bug is invalid"* && $LAST_OUT != *"cap reached"* ]]; then
  echo "PASS  the failure names the chain arm, not the total cap"
else echo "FAIL  misleading failure: $LAST_OUT"; FAILS=1; fi
for r in "$HERE"/results/*/; do
  [[ ! $marker -nt $r ]] || continue
  [[ ! -d $r/run-1/rust-bug-single ]] || { echo "FAIL  the single arm was started"; FAILS=1; }
  rm -rf "$(cat "$r"run-1/rust-bug-chain/workspace.path 2>/dev/null)" "$r"
done
rmdir "$HERE/results" 2>/dev/null || true

# --runs: per-cell mean and range in score.sh, validation, and the single-arm budget floor.
if (
  source "$HERE/score.sh"
  f=$(mktemp "$T/cells.XXXXXX")
  printf '%s\n' $'rust-bug\tchain\tpass\tok\t0.3\t1000\t3\tfull' $'rust-bug\tchain\tfail\tok\t0.1\t3000\t5\tpartial' \
    $'rust-bug\tchain\tpass\tFAIL(none!=changed)\tn/a\tn/a\tn/a\tfull' $'rust-bug\tsingle\tpass\tok\t0.02\t500\t20\tn/a' >"$f"
  out=$(cells "$f")
  [[ $(sed -n 1p <<<"$out" | tr -s ' ') == "rust-bug chain 2/3 2/3 0.200 (0.100-0.300) 2.0k 4.0 2/3" ]] &&
    [[ $(sed -n 2p <<<"$out" | tr -s ' ') == "rust-bug single 1/1 1/1 0.020 (0.020-0.020) 0.5k 20.0 n/a" ]]
); then echo "PASS  score aggregates runs into mean and range per cell"; else echo "FAIL  per-cell aggregation"; FAILS=1; fi
expect_fail "--runs 0 is refused" - "$HERE/run.sh" --runs 0
sed -n '/^single_budget()/,/^}/p' "$HERE/run.sh" >"$T/single-budget.sh"
if (
  source "$T/single-budget.sh"
  SINGLE_MIN_USD=0.5
  [[ $(single_budget 0.035) == 0.5000 && $(single_budget 1.2) == 1.2000 ]]
); then echo "PASS  the single-arm budget is the chain cost, raised to the floor"; else echo "FAIL  single-arm budget floor"; FAILS=1; fi

spawn() { printf '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Agent","input":{"subagent_type":"dev-agents:%s"}}]}}\n' "$@"; }
spawn developer critic code-reviewer >"$T/full.jsonl"
spawn developer critic >"$T/partial.jsonl"
if (
  source "$HERE/score.sh"
  [[ $(chain_fidelity "$T/full.jsonl") == full && $(chain_fidelity "$T/partial.jsonl") == partial ]] &&
    [[ $(chain_stages "$T/full.jsonl") == code-reviewer,critic,developer ]]
); then echo "PASS  a chain run is full only when the critic and code-reviewer both ran"; else echo "FAIL  chain fidelity"; FAILS=1; fi

sed -n '/^stream_finished()/,/^}/p' "$HERE/run.sh" >"$T/finished.sh"
result='{"type":"result","subtype":"success"}'
bg() { printf '{"type":"system","subtype":"background_tasks_changed","tasks":%s}\n' "$1"; }
{ echo "$result"; bg '[]'; } >"$T/done.jsonl"
{ echo "$result"; bg '[{"task_id":"a"}]'; } >"$T/waiting.jsonl"
{ echo "$result"; echo '{"type":"assistant"}'; } >"$T/resumed.jsonl"
if (
  # shellcheck source=/dev/null
  source "$T/finished.sh"
  stream_finished "$T/done.jsonl" && ! stream_finished "$T/waiting.jsonl" && ! stream_finished "$T/resumed.jsonl"
); then echo "PASS  a run counts as finished only after its final result with no background task"; else echo "FAIL  hang detection"; FAILS=1; fi

if grep -q 'die "run invalid: agent memory' "$HERE/run.sh"; then
  echo "FAIL  an agent-memory write from another session still aborts the invocation"; FAILS=1
else echo "PASS  an agent-memory write marks the cell suspect instead of aborting"; fi

exit "$FAILS"
