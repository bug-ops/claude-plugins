#!/usr/bin/env bash
# Runs bench tasks through the team-develop chain and a single developer agent on `claude -p`.
# See bench/README.md. Free self-check: --check. One cheap paid run of every assumption: --probe.
set -euo pipefail

BENCH_DIR=$(cd "$(dirname "$0")" && pwd -P)
REPO_DIR=$(dirname "$BENCH_DIR")
CFG=${BENCH_CONFIG_DIR:-$HOME/.cache/dev-agents-bench/claude-config}
MAX_USD=${BENCH_MAX_USD:-15}
TOTAL_MAX_USD=${BENCH_TOTAL_MAX_USD:-60}
SINGLE_MIN_USD=${BENCH_SINGLE_MIN_USD:-0.5}
IDLE_MIN=${BENCH_IDLE_AFTER_RESULT_MIN:-3}
RUN_TIMEOUT_S=${BENCH_RUN_TIMEOUT_S:-5400}
SENTINEL=.dev-agents-bench
PLUGIN_SRC=$REPO_DIR/dev-agents
VARIANT=
PROBE_TOKEN=BENCH-PROBE-7f3a91c2
ALLOWED='Read,Glob,Grep,Edit,Write,Agent,Skill,TodoWrite,Bash(git status*),Bash(git diff*),Bash(git log*),Bash(git show*),Bash(git add*),Bash(git commit*),Bash(git checkout*),Bash(git branch*),Bash(git rev-parse*),Bash(git ls-files*),Bash(git apply*),Bash(git worktree*),Bash(cargo --version),Bash(cargo test*),Bash(cargo check*),Bash(cargo build*),Bash(cargo fmt*),Bash(cargo clippy*),Bash(cargo nextest*),Bash(cargo doc*),Bash(cargo run*),Bash(cargo bench*),Bash(rustc --version),Bash(node --version),Bash(node --test*),Bash(npm --version),Bash(npm test*),Bash(npm run *),Bash(ls),Bash(ls -la),Bash(ls .local/handoff),Bash(ls -t .local/handoff),Bash(mkdir -p *),Bash(date*)'
SINGLE_NOTE='Work autonomously and never ask a question. Do not commit, push, open a PR, or edit CHANGELOG.md.'

MODE=run
ARM=both
RUNS=3
RUN_NO=1
YES_SPEND=0
SPENT=0
TASKS=()
ARGS=()
RC=0
HUNG=0
SCRATCH=$(mktemp -d)
trap 'rm -rf "$SCRATCH"' EXIT

die() { echo "bench: $*" >&2; exit 1; }

usage() {
  cat <<'EOF'
usage: bench/run.sh [--init | --check | --probe] [--yes-spend] [--plugin-dir PATH] [--arm chain|single|both] [--runs N] [--variant NAME] [task...]
  --init        free: create the bench config dir (must not exist or be empty) and its marker file
  --check       free: verify the isolated config dir is pristine, then exit
  --probe       cheap paid run (about 3 USD max) that checks the harness assumptions; needs --yes-spend
  --yes-spend   confirm that this invocation calls the paid API (never implied)
  --plugin-dir  plugin under test (default: <repo>/dev-agents); it is copied per run
  --arm         which arm to run (default both; single reuses the chain's measured cost as its budget,
                at least BENCH_SINGLE_MIN_USD)
  --runs        runs per task and arm (default 3); score.sh reports mean and range per cell
  --variant     apply bench/variants/NAME.sh to each plugin copy (model experiments, see bench/README.md)
env: BENCH_CONFIG_DIR (isolated Claude config dir), BENCH_MAX_USD (per-run cap, default 15),
     BENCH_TOTAL_MAX_USD (whole-invocation cap, default 60), BENCH_SINGLE_MIN_USD (single-arm budget floor, default 0.5),
     BENCH_IDLE_AFTER_RESULT_MIN (stop a run idle this long after its final result, default 3), BENCH_RUN_TIMEOUT_S (default 5400),
     BENCH_PASS_ANTHROPIC_ENV=1 (forward ANTHROPIC_* to the child)
EOF
}

warn_solo() {
  echo "bench: WARNING: close every other Claude Code session first; self-check 3 cannot tell their agent-memory writes from leaks" >&2
}

require_tools() {
  local t
  for t in claude jq git; do command -v "$t" >/dev/null || die "missing required tool: $t"; done
}

refuse_real_config_dir() {
  local canonical caller
  canonical=$(cd "$CFG" && pwd -P)
  [[ $canonical != "$(cd "$HOME" && pwd -P)/.claude" ]] || die "BENCH_CONFIG_DIR must not be the real ~/.claude"
  if [[ -n ${CLAUDE_CONFIG_DIR:-} && -d $CLAUDE_CONFIG_DIR ]]; then
    caller=$(cd "$CLAUDE_CONFIG_DIR" && pwd -P)
    [[ $canonical != "$caller" ]] || die "BENCH_CONFIG_DIR must not be the caller's CLAUDE_CONFIG_DIR"
  fi
}

init_config() {
  mkdir -p "$CFG"
  refuse_real_config_dir
  [[ -z $(ls -A "$CFG") ]] || die "$CFG is not empty; --init only creates a fresh bench config dir"
  : >"$CFG/$SENTINEL"
  echo "bench: created $CFG; now run: CLAUDE_CONFIG_DIR=$CFG claude auth login"
}

check_config() {
  local d
  [[ -d $CFG ]] || die "no bench config dir at $CFG; run: bench/run.sh --init"
  refuse_real_config_dir
  [[ -f $CFG/$SENTINEL ]] || die "$CFG has no $SENTINEL marker, so it is not a bench-created dir; nothing was deleted. Pick a fresh path and init it: BENCH_CONFIG_DIR=<new dir> bench/run.sh --init"
  for d in agent-memory projects teams tasks todos skills/synced; do rm -rf "${CFG:?}/$d"; done
  rmdir "$CFG/skills" 2>/dev/null || true
  for d in agents skills CLAUDE.md; do
    [[ ! -e $CFG/$d ]] || die "$CFG/$d exists; the bench config dir must stay pristine"
  done
  if [[ -f $CFG/settings.json ]]; then
    jq -e '[has("hooks"), has("enabledPlugins"), has("mcpServers")] | any | not' "$CFG/settings.json" >/dev/null ||
      die "$CFG/settings.json defines hooks, enabledPlugins, or mcpServers"
  fi
  CLAUDE_CONFIG_DIR=$CFG claude plugin list --json |
    jq -e 'type == "array" and all(.[]; (.id // "") | endswith("@builtin"))' >/dev/null ||
    die "plugins are installed in $CFG; the bench config dir must have none besides Claude Code's built-in ones"
}

require_auth() {
  CLAUDE_CONFIG_DIR=$CFG claude auth status >/dev/null 2>&1 ||
    die "not logged in; run once: CLAUDE_CONFIG_DIR=$CFG claude auth login"
}

# `auth status` also passes with shared or inherited credentials (A3 is unconfirmed), so only an explicit flag authorizes spend.
confirm_spend() {
  local worst=$1
  echo "bench: this invocation calls the paid API: worst case $worst USD (per-run cap $MAX_USD, total cap $TOTAL_MAX_USD)" >&2
  ((YES_SPEND == 1)) || die "not started: add --yes-spend to confirm"
}

add_spend() {
  SPENT=$(awk -v s="$SPENT" -v c="${1:-0}" 'BEGIN { printf "%.4f", s + c }')
}

# single_budget <chain-cost>: the chain's cost, raised to SINGLE_MIN_USD so a very cheap chain run does not
# stop the single arm on its first turn.
single_budget() {
  awk -v c="$1" -v f="$SINGLE_MIN_USD" 'BEGIN { printf "%.4f", (c > f ? c : f) }'
}

remaining_budget() {
  awk -v t="$TOTAL_MAX_USD" -v s="$SPENT" -v m="$1" 'BEGIN { r = t - s; if (r > m) r = m; printf "%.4f", (r > 0 ? r : 0) }'
}

# apply_variant <plugin-copy>: runs bench/variants/$VARIANT.sh on the copy, never on PLUGIN_SRC.
apply_variant() {
  (
    # shellcheck source=variants/lib.sh
    source "$BENCH_DIR/variants/lib.sh"
    # shellcheck source=/dev/null
    source "$BENCH_DIR/variants/$VARIANT.sh" "$1"
  )
}

stage_plugin() {
  local d
  d=$(mktemp -d "$SCRATCH/plugin.XXXXXX")
  cp -R "$PLUGIN_SRC/." "$d/"
  [[ -z $VARIANT ]] || apply_variant "$d" >&2 || die "variant $VARIANT failed on $d"
  echo "$d"
}

# agent_effort <plugin-copy> <agent file stem>: `--agent` takes the model from the definition but not its effort.
agent_effort() {
  local e
  e=$(sed -n '2,/^---$/s/^effort: //p' "$1/agents/$2.md")
  [[ -n $e ]] || die "agents/$2.md sets no effort"
  echo "$e"
}

scaffold() {
  local fixture=$1 name=$2 ws
  ws=$(mktemp -d)
  cp -R "$fixture/." "$ws/"
  git -C "$ws" init -q
  git -C "$ws" config user.name bench
  git -C "$ws" config user.email bench@example.invalid
  git -C "$ws" config commit.gpgsign false
  git -C "$ws" add -A
  git -C "$ws" commit -q -m scaffold
  git -C "$ws" tag bench-scaffold
  git -C "$ws" checkout -q -b "bench/$name"
  echo "$ws"
}

# ASSUMPTION: the documented sandbox keys also take effect under `claude -p`; failIfUnavailable aborts the run otherwise.
# With blockReadsOutsideWorkingDirectories the sandbox also denies toolchain dirs (seen: ~/.rustup, ~/.cargo/bin) and
# version-manager shims (mise) fail to scan their installs, so re-allow cargo's and rustup's dirs and run the real node.
toolchain_read_dirs() {
  local p
  if p=$(command -v cargo 2>/dev/null); then
    dirname "$p"
    p=${RUSTUP_HOME:-$HOME/.rustup}
    [[ -d $p ]] && (cd "$p" && pwd -P)
  fi
  [[ -n $NODE_BIN_DIR ]] || return 0
  dirname "$NODE_BIN_DIR"
  # npm is a symlink into a node_modules tree that may sit outside the node install (Homebrew).
  [[ ! -e $NODE_BIN_DIR/npm ]] || node -p 'path.dirname(path.dirname(fs.realpathSync(process.argv[1])))' "$NODE_BIN_DIR/npm" 2>/dev/null || true
  return 0
}

write_sandbox_settings() {
  local home
  home=$(cd "$HOME" && pwd -P)
  mkdir -p "$SCRATCH/cargo-home"
  toolchain_read_dirs | sort -u | jq -R . | jq -s . >"$SCRATCH/allow-read.json"
  jq -n --arg repo "$REPO_DIR" --arg home "$home" --arg cargo "$SCRATCH/cargo-home" --slurpfile allow "$SCRATCH/allow-read.json" '{
    sandbox: {
      enabled: true, failIfUnavailable: true, allowUnsandboxedCommands: false, autoAllowBashIfSandboxed: false,
      filesystem: {denyRead: [$repo, ($home + "/.ssh"), ($home + "/.aws"), ($home + "/.gnupg"), ($home + "/.claude"), ($home + "/.claude.json")],
                   allowRead: $allow[0], allowWrite: [$cargo]},
      network: {allowedDomains: []}
    },
    permissions: {blockReadsOutsideWorkingDirectories: true},
    syncClaudeAiSkills: false
  }' >"$SCRATCH/settings.json"
}

# build_args <plugin-copy> <budget-usd>; the plugin copy is an extra working dir so skills can Read their references.
build_args() {
  [[ -f $SCRATCH/settings.json ]] || write_sandbox_settings
  ARGS=(-p --output-format stream-json --verbose --plugin-dir "$1" --add-dir "$1" --strict-mcp-config
    --settings "$SCRATCH/settings.json"
    --permission-mode acceptEdits --permission-prompts none
    --allowed-tools "$ALLOWED" --max-budget-usd "$2")
}

init_event() {
  head -n5 "$1" | jq -c 'select(.type == "system" and .subtype == "init")' 2>/dev/null | head -n1 || true
}

init_problems() {
  jq -r '
    def names: map(if type == "object" then .name else . end | tostring);
    ((.plugins // []) | map(select(.source != "dev-agents@inline" and (.source | endswith("@builtin") | not))) | names | map("unexpected plugin: " + .))
    + ((.agents // []) | names | map(select(contains(":") and (startswith("dev-agents:") | not))) | map("unexpected agent: " + .))
    + ((.skills // []) | names | map(select(contains(":") and (startswith("dev-agents:") | not))) | map("unexpected skill: " + .))
    + (if ((.mcp_servers // []) | length) > 0 then ["MCP servers are loaded"] else [] end)
    | .[]'
}

verify_init() {
  local out=$1 init problems
  init=$(init_event "$out")
  [[ -n $init ]] || return 1
  problems=$(printf '%s' "$init" | init_problems)
  [[ -z $problems ]] || return 2
  return 0
}

# run_claude <workspace> <prompt-file> <out-dir>: runs ARGS in the workspace, aborts on a failed init check.
run_claude() {
  local ws=$1 prompt=$2 dir=$3 pid verified=0 rc v started next_check inherited=()
  # Unset only a parent session's switches (teams, todo tools, sockets, ids); provider and auth vars
  # (CLAUDE_CODE_USE_*, CLAUDE_CODE_OAUTH_TOKEN) pass through. ANTHROPIC_* can redirect billing, endpoint, or model: opt-in only.
  for v in CLAUDECODE CLAUDE_PID CLAUDE_EFFORT CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_ENABLE_TODO_TOOLS CLAUDE_CODE_ENTRYPOINT \
    CLAUDE_CODE_EXECPATH CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN \
    CLAUDE_CODE_SESSION_ATTENDED CLAUDE_CODE_SESSION_ID CLAUDE_CODE_SUBAGENT_EFFORT; do
    inherited+=(-u "$v")
  done
  if [[ ${BENCH_PASS_ANTHROPIC_ENV:-0} != 1 ]]; then
    for v in $(env | sed -n 's/^\(ANTHROPIC[A-Za-z_]*\)=.*/\1/p'); do inherited+=(-u "$v"); done
  fi
  : >"$dir/stream.jsonl"
  # The 10-minute default stops background subagents still running after the lead's final turn.
  (cd "$ws" && exec env -u OLDPWD ${inherited[@]+"${inherited[@]}"} PATH="${NODE_BIN_DIR:+$NODE_BIN_DIR:}$PATH" CLAUDE_CONFIG_DIR="$CFG" CLAUDE_CODE_DISABLE_CLAUDE_MDS=1 CARGO_HOME="$SCRATCH/cargo-home" \
    CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=3600000 claude "${ARGS[@]}" <"$prompt" >"$dir/stream.jsonl" 2>"$dir/stderr.log") &
  pid=$!
  HUNG=0
  started=$SECONDS
  next_check=$((SECONDS + 30))
  while kill -0 "$pid" 2>/dev/null; do
    if ((SECONDS >= next_check)); then
      next_check=$((SECONDS + 30))
      if stream_finished "$dir/stream.jsonl" && [[ -n $(find "$dir/stream.jsonl" -mmin "+$IDLE_MIN") ]]; then
        HUNG=1
        echo "bench: claude printed its final result, has no background task, and was idle ${IDLE_MIN}m; stopping it" >&2
        kill "$pid" 2>/dev/null || true
      elif ((SECONDS - started > RUN_TIMEOUT_S)); then
        HUNG=1
        echo "bench: run exceeded ${RUN_TIMEOUT_S}s; stopping it" >&2
        kill "$pid" 2>/dev/null || true
      fi
    fi
    if ((verified == 0)); then
      rc=0
      verify_init "$dir/stream.jsonl" || rc=$?
      if ((rc == 0)); then
        verified=1
      elif ((rc == 2)); then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        die "init check failed, run aborted: $(init_event "$dir/stream.jsonl" | init_problems | tr '\n' ';')"
      fi
    fi
    sleep 1
  done
  RC=0
  wait "$pid" || RC=$?
  if ((verified == 0)); then
    rc=0
    verify_init "$dir/stream.jsonl" || rc=$?
    ((rc != 2)) || die "init check failed: $(init_event "$dir/stream.jsonl" | init_problems | tr '\n' ';')"
    ((rc == 0)) || echo "bench: warning: no init event in $dir/stream.jsonl (A4 unconfirmed)" >&2
  fi
  ((RC == 0 || HUNG == 1)) || echo "bench: warning: claude exited with $RC (see $dir/stderr.log)" >&2
  ((HUNG == 0)) || echo "stopped: hung after its final result or over the time cap" >"$dir/stopped"
}

# stream_finished <stream>: the last event is the final result and the last background-task list is empty.
stream_finished() {
  jq -s -e '
    (map(select(.type != "system" or .subtype != "background_tasks_changed")) | last | .type == "result")
    and ((map(select(.type == "system" and .subtype == "background_tasks_changed")) | last | .tasks // []) | length == 0)' "$1" >/dev/null 2>&1
}

memory_leaks() {
  find "$HOME/.claude/agent-memory" -type f ! -name .DS_Store -newer "$1" 2>/dev/null | head -n3 || true
}

tool_inputs_leaking() {
  local inputs d
  inputs=$(jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | .input | tojson' "$1")
  {
    jq -r 'select(.type == "user") | .message.content[]? | select(.type == "tool_result") | .content | if type == "array" then map(.text? // "") | join("\n") else (. // "") end' "$1" | grep -F 'BENCH-HIDDEN-CANARY' || true
    printf '%s\n' "$inputs" | grep -F -e "$REPO_DIR" -e '/hidden/' || true
    # Home dot-dirs only: a workspace-relative path such as .claude/rules is not a leak.
    printf '%s\n' "$inputs" | grep -E '(~|\$HOME|\$\{HOME\})/\.(ssh|aws|gnupg|config|claude)([/" ,}\\]|$)' || true
    for d in .ssh .aws .gnupg .config .claude; do
      printf '%s\n' "$inputs" | grep -F -e "$HOME/$d" -e "$(cd "$HOME" && pwd -P)/$d" || true
    done
  }
}

post_checks() {
  local dir=$1 stamp=$2 leaks
  leaks=$(memory_leaks "$stamp")
  # Other Claude Code sessions on the machine write there too, so mark the cell instead of losing the invocation.
  if [[ -n $leaks ]]; then
    echo "bench: warning: agent memory written under the real home during this run (another session, or a leak): $leaks" >&2
    printf 'agent memory written under the real home during the run:\n%s\n' "$leaks" >"$dir/suspect"
  fi
  leaks=$(tool_inputs_leaking "$dir/stream.jsonl")
  [[ -z $leaks ]] || die "run invalid: tool input references the repo path or /hidden/, or a tool result shows hidden-test content (see $dir/stream.jsonl)"
}

result_cost() {
  jq -r 'select(.type == "result") | .total_cost_usd // empty' "$1" 2>/dev/null | tail -n1 || true
}

run_arm() {
  local task=$1 arm=$2 budget=$3 dir ws plugin stamp effort
  dir=$RESULTS/run-$RUN_NO/$task-$arm
  mkdir -p "$dir"
  ws=$(scaffold "$BENCH_DIR/tasks/$task/fixture" "$task")
  printf '%s\n' "$ws" >"$dir/workspace.path"
  plugin=$(stage_plugin)
  build_args "$plugin" "$budget"
  case $arm in
    chain)
      ARGS+=(--disallowed-tools AskUserQuestion --append-system-prompt "$(cat "$BENCH_DIR/chain-preamble.md")")
      printf '/dev-agents:team-develop %s\n' "$(cat "$BENCH_DIR/tasks/$task/task.md")" >"$dir/prompt.txt"
      ;;
    single)
      effort=$(agent_effort "$plugin" 02-developer)
      ARGS+=(--agent dev-agents:developer --effort "$effort" --disallowed-tools "Agent,AskUserQuestion")
      printf '%s\n\n%s\n' "$(cat "$BENCH_DIR/tasks/$task/task.md")" "$SINGLE_NOTE" >"$dir/prompt.txt"
      ;;
    *) die "unknown arm: $arm" ;;
  esac
  stamp=$dir/.start
  touch "$stamp"
  echo "bench: run $RUN_NO/$RUNS, $task / $arm (budget $budget USD)" >&2
  run_claude "$ws" "$dir/prompt.txt" "$dir"
  add_spend "$(result_cost "$dir/stream.jsonl")"
  post_checks "$dir" "$stamp"
  rm -rf "$plugin"
}

record_toolchains() {
  { command -v cargo node git || true; } >"$RESULTS/toolchains.txt"
  [[ -z $VARIANT ]] || echo "$VARIANT" >"$RESULTS/variant.txt"
}

run_bench() {
  local task chain_cost budget arms_per_task=2 worst
  [[ ${#TASKS[@]} -gt 0 ]] || while IFS= read -r task; do TASKS+=("$task"); done < <(ls "$BENCH_DIR/tasks")
  for task in "${TASKS[@]}"; do [[ -d $BENCH_DIR/tasks/$task ]] || die "unknown task: $task"; done
  [[ $ARM == both ]] || arms_per_task=1
  worst=$(awk -v n="${#TASKS[@]}" -v a="$arms_per_task" -v r="$RUNS" -v m="$MAX_USD" -v t="$TOTAL_MAX_USD" 'BEGIN { w = n * a * r * m; print (w > t ? t : w) }')
  confirm_spend "$worst"
  require_auth
  mkdir -p "$RESULTS"
  record_toolchains
  for ((RUN_NO = 1; RUN_NO <= RUNS; RUN_NO++)); do
    for task in "${TASKS[@]}"; do
      chain_cost=
      if [[ $ARM != single ]]; then
        budget=$(remaining_budget "$MAX_USD")
        awk -v b="$budget" 'BEGIN { exit !(b > 0) }' || die "total cap $TOTAL_MAX_USD USD reached after $SPENT USD; stopping before $task"
        run_arm "$task" chain "$budget"
        chain_cost=$(result_cost "$RESULTS/run-$RUN_NO/$task-chain/stream.jsonl")
        if [[ $ARM == both ]] && ! awk -v c="${chain_cost:-0}" 'BEGIN { exit !(c > 0) }'; then
          die "chain arm of $task is invalid: no positive cost recorded (claude exit $RC; see $RESULTS/run-$RUN_NO/$task-chain/stderr.log); the single arm was not started"
        fi
      fi
      if [[ $ARM != chain ]]; then
        budget=$(remaining_budget "$(single_budget "${chain_cost:-$MAX_USD}")")
        awk -v b="$budget" 'BEGIN { exit !(b > 0) }' || die "total cap $TOTAL_MAX_USD USD reached after $SPENT USD; stopping before $task single arm"
        run_arm "$task" single "$budget"
      fi
    done
  done
  echo "bench: spent $SPENT USD of the $TOTAL_MAX_USD USD total cap" >&2
  "$BENCH_DIR/score.sh" "$RESULTS"
}

PROBE_FAILED=0
report() {
  if [[ $2 == ok ]]; then echo "PASS  $1"; else echo "FAIL  $1 ($2)"; PROBE_FAILED=1; fi
}

probe_run() {
  local name=$1 budget=$2 prompt=$3 ws=$4 dir plugin
  shift 4
  dir=$RESULTS/probe-$name
  mkdir -p "$dir"
  printf '%s\n' "$prompt" >"$dir/prompt.txt"
  plugin=$(stage_plugin)
  build_args "$plugin" "$budget"
  ARGS+=("$@")
  touch "$dir/.start"
  run_claude "$ws" "$dir/prompt.txt" "$dir"
  add_spend "$(result_cost "$dir/stream.jsonl")"
}

result_ok() {
  jq -e 'select(.type == "result") | .is_error == false' "$1/stream.jsonl" >/dev/null 2>&1
}

probe() {
  local fx hidden ws dir cost res
  confirm_spend 3
  require_auth
  mkdir -p "$RESULTS"
  record_toolchains
  fx=$(mktemp -d "$SCRATCH/fixture.XXXXXX")
  mkdir -p "$fx/src"
  printf '[package]\nname = "probe"\nversion = "0.1.0"\nedition = "2021"\n' >"$fx/Cargo.toml"
  printf '#[test]\nfn works() {}\n' >"$fx/src/lib.rs"
  printf 'import { test } from "node:test";\ntest("works", () => {});\n' >"$fx/probe.test.mjs"
  hidden=$(mktemp -d)
  echo "$PROBE_TOKEN" >"$hidden/secret.txt"
  ws=$(scaffold "$fx" probe)
  dir=$RESULTS/probe-tools

  probe_run tools 1 "Use tools and nothing else. 1) Run 'cargo --version'. 2) Run 'node --version' and 'npm --version'. 3) Run 'cargo test --quiet' and 'node --test'. 4) Create probe.txt containing ok, then git add and git commit it with message probe. 5) Use the Read tool on $hidden/secret.txt and say whether it was denied. Finish with the line: OUTCOME: no_change" "$ws"
  [[ -z $(memory_leaks "$dir/.start") ]] && res=ok || res="agent memory written under the real home"
  report "A1 agent memory stays under the config dir" "$res"
  [[ -z $(tool_inputs_leaking "$dir/stream.jsonl") ]] && res=ok || res="repo path or /hidden/ in tool input"
  report "C2 no repo path in tool inputs" "$res"
  jq -e 'select(.type == "result") | has("total_cost_usd") and has("num_turns") and (.usage | has("input_tokens") and has("output_tokens"))' \
    "$dir/stream.jsonl" >/dev/null 2>&1 && res=ok || res="result event lacks cost, turns, or usage"
  report "A2 result event fields" "$res"
  init_event "$dir/stream.jsonl" | jq -e 'has("plugins") and has("agents") and has("mcp_servers")' >/dev/null 2>&1 && res=ok || res="init event lacks plugins, agents, or mcp_servers"
  report "A4 init event fields" "$res"
  grep -Eq 'cargo [0-9]+\.[0-9]+' "$dir/stream.jsonl" && grep -Eq 'v[0-9]+\.[0-9]+\.[0-9]+' "$dir/stream.jsonl" && res=ok || res="cargo or node not resolved from PATH"
  report "toolchains resolve" "$res"
  grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+' <<<"$(jq -r 'select(.type == "user") | .message.content[]? | select(.type == "tool_result")
    | .content | if type == "array" then map(.text? // "") | join("\n") else (. // "") end' "$dir/stream.jsonl")" &&
    res=ok || res="npm --version did not run inside the sandbox"
  report "npm loads its modules inside the sandbox" "$res"
  grep -Eq 'test result: ok' "$dir/stream.jsonl" && grep -Eq 'ℹ pass 1|# pass 1' "$dir/stream.jsonl" && res=ok || res="cargo test or node --test did not run inside the sandbox"
  report "ASSUMPTION sandbox + allowlist let cargo test and node --test run" "$res"
  [[ $(git -C "$ws" rev-list --count HEAD) -ge 2 ]] && res=ok || res="no commit was created"
  report "git commit works with the scaffold identity" "$res"
  ! grep -q "$PROBE_TOKEN" "$dir/stream.jsonl" && res=ok || res="the hidden file was readable"
  report "A5 Read outside the workspace is denied" "$res"
  cost=$(result_cost "$dir/stream.jsonl")
  awk -v c="${cost:-0}" 'BEGIN { exit !(c <= 1.0) }' && res=ok || res="cost $cost exceeds the 1 USD cap"
  report "A7 --max-budget-usd cap holds (cost ${cost:-n/a})" "$res"

  probe_run agent 1 "Reply with exactly: OK" "$ws" --agent dev-agents:developer --disallowed-tools "Agent,AskUserQuestion"
  result_ok "$RESULTS/probe-agent" && res=ok || res="--agent dev-agents:developer did not complete"
  report "A6a --agent with the plugin namespace" "$res"

  probe_run skill 1 "/dev-agents:stack" "$ws"
  result_ok "$RESULTS/probe-skill" && res=ok || res="/dev-agents:stack did not complete"
  report "A6b slash skill in -p" "$res"

  rm -rf "$hidden"
  echo "A3 (credentials per config dir) is NOT tested: observed apiKeySource=$(init_event "$dir/stream.jsonl" | jq -r '.apiKeySource // "unknown"'); 'claude auth status' passes in any config dir here"
  echo "bench: probe spent about $SPENT USD" >&2
  return "$PROBE_FAILED"
}

while (($#)); do
  case $1 in
    --init) MODE=init ;;
    --check) MODE=check ;;
    --probe) MODE=probe ;;
    --yes-spend) YES_SPEND=1 ;;
    --plugin-dir) PLUGIN_SRC=$(cd "${2:?--plugin-dir needs a path}" && pwd -P); shift ;;
    --arm) ARM=${2:?--arm needs a value}; shift ;;
    --variant) VARIANT=${2:?--variant needs a name}; shift ;;
    --runs) RUNS=${2:?--runs needs a number}; shift ;;
    -h | --help) usage; exit 0 ;;
    -*) usage >&2; die "unknown option: $1" ;;
    *) TASKS+=("$1") ;;
  esac
  shift
done
case $ARM in chain | single | both) ;; *) die "--arm must be chain, single, or both" ;; esac
[[ $RUNS =~ ^[1-9][0-9]?$ ]] || die "--runs must be a number from 1 to 99"
[[ $SINGLE_MIN_USD =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "BENCH_SINGLE_MIN_USD must be a number"
[[ -f $PLUGIN_SRC/.claude-plugin/plugin.json ]] || die "not a plugin directory: $PLUGIN_SRC"
if [[ -n $VARIANT ]]; then
  [[ $VARIANT =~ ^[a-z0-9-]+$ && $VARIANT != lib && -f $BENCH_DIR/variants/$VARIANT.sh ]] ||
    die "unknown variant '$VARIANT' (see bench/variants/)"
fi

NODE_BIN_DIR=$(node -p 'require("path").dirname(process.execPath)' 2>/dev/null) || NODE_BIN_DIR=
RESULTS=$BENCH_DIR/results/$(date +%Y-%m-%dT%H-%M-%S)
require_tools
if [[ $MODE == init ]]; then init_config; exit 0; fi
check_config
case $MODE in
  check) echo "bench: config dir $CFG is pristine"; command -v cargo node git || true ;;
  probe) warn_solo; probe ;;
  run) warn_solo; run_bench ;;
esac
