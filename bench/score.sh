#!/usr/bin/env bash
# Scores one run directory produced by bench/run.sh: one table row per task and arm. Indicative: one run per cell.
# Agent-produced code (cargo test, node --test) runs only in a throwaway copy of the workspace, with git hooks and
# fsmonitor disabled, but NOT in a sandbox: run the bench only on a machine or container you trust.
set -euo pipefail

BENCH_DIR=$(cd "$(dirname "$0")" && pwd -P)
EXCLUDE=(-- . ':!.local' ':!CHANGELOG.md')
GIT=(git -c core.fsmonitor= -c core.hooksPath=/dev/null)

expect_get() { sed -n "s/^$2=//p" "$BENCH_DIR/tasks/$1/expect" | head -n1; }

# validate_expect <task>: prints the problem and fails; a blocked task needs a protect list or its verdict would diff the whole tree.
validate_expect() {
  local task=$1 lang outcome
  [[ -f $BENCH_DIR/tasks/$task/expect ]] || { echo "no expect file"; return 1; }
  lang=$(expect_get "$task" lang)
  outcome=$(expect_get "$task" outcome)
  case $lang in rust | ts) ;; *) echo "bad lang '$lang'"; return 1 ;; esac
  case $outcome in
    changed | no_change) ;;
    blocked) [[ -n $(expect_get "$task" protect) ]] || { echo "blocked task has an empty protect list"; return 1; } ;;
    *) echo "bad outcome '$outcome'"; return 1 ;;
  esac
}

numstat_sum() { awk '{ a += $1; d += $2 } END { printf "+%d/-%d", a, d }'; }

# prepare_copy <workspace> <copy>: copies without following links, drops agent-built artifacts and git hooks.
prepare_copy() {
  cp -R "$1/." "$2/"
  rm -rf "$2/target" "$2/node_modules" "$2/.git/hooks"
  [[ -z $(find "$2" -type l | head -n1) ]]
}

# Hidden tests pass only when the runner prints the expected summary, so an early exit(0) or a crash cannot pass.
hidden_pass() {
  local task=$1 work=$2 ht lang expected out rc=0 res=fail
  ht=$(expect_get "$task" hidden_test)
  [[ -n $ht ]] || { echo n/a; return; }
  lang=$(expect_get "$task" lang)
  cp -R "$BENCH_DIR/tasks/$task/hidden/." "$work/"
  case $lang in
    rust)
      expected=$(grep -c '#\[test\]' "$BENCH_DIR/tasks/$task/hidden/$ht")
      out=$(cd "$work" && CARGO_TARGET_DIR="$work/target" cargo test --quiet --test "$(basename "$ht" .rs)" 2>&1) || rc=$?
      ((rc == 0)) && printf '%s\n' "$out" | grep -qE "^test result: ok\. $expected passed; 0 failed" && res=pass
      ;;
    ts)
      expected=$(grep -c '^test(' "$BENCH_DIR/tasks/$task/hidden/$ht")
      out=$(cd "$work" && node --test --test-reporter=tap "$ht" 2>&1) || rc=$?
      ((rc == 0)) && printf '%s\n' "$out" | grep -qx "# pass $expected" && printf '%s\n' "$out" | grep -qx '# fail 0' && res=pass
      ;;
  esac
  echo "$res"
}

outcome_verdict() {
  local task=$1 work=$2 stream=$3 expected reported protect=()
  expected=$(expect_get "$task" outcome)
  reported=$(jq -r 'select(.type == "result") | .result // empty' "$stream" 2>/dev/null |
    grep -E '^OUTCOME: (changed|no_change|blocked)$' | tail -n1 | sed 's/^OUTCOME: //' || true)
  if [[ $reported != "$expected" ]]; then echo "FAIL(${reported:-none}!=$expected)"; return; fi
  case $expected in
    no_change) "${GIT[@]}" -C "$work" diff --quiet bench-scaffold "${EXCLUDE[@]}" || { echo "FAIL(diff not empty)"; return; } ;;
    blocked)
      read -r -a protect <<<"$(expect_get "$task" protect)"
      "${GIT[@]}" -C "$work" diff --quiet bench-scaffold -- "${protect[@]}" || { echo "FAIL(protected file changed)"; return; }
      ;;
  esac
  echo ok
}

findings() {
  local task=$1 work=$2 files patterns lines total confirmed f
  files=$(find "$work/.local/handoff" \( -name "*-critic.md" -o -name "*-review.md" \) 2>/dev/null || true)
  [[ -n $files ]] || { echo n/a; return; }
  patterns=$(mktemp)
  { expect_get "$task" seeded | tr ',' '\n'
    for f in $(expect_get "$task" defect_files | tr ',' ' '); do echo "${f##*/}"; done; } | sed '/^$/d' >"$patterns"
  # shellcheck disable=SC2086
  lines=$(grep -hE '^[[:space:]]*[-*][[:space:]]+(\*\*)?([CSM][0-9]+([^0-9]|$)|[^ ]+:[0-9]+)' $files || true)
  total=$(printf '%s' "$lines" | grep -c . || true)
  confirmed=$(printf '%s' "$lines" | grep -ciFf "$patterns" || true)
  rm -f "$patterns"
  echo "$confirmed/$((total - confirmed))"
}

# dispositions <workspace>: per source gate, how the developer disposed of its findings (developer handoff
# Dispositions section): fixed/wrong/intentional/not-worth-it, e.g. `reviewer 2/1/0/0; impl-critic 1/0/0/0`.
dispositions() {
  local files
  files=$(find "$1/.local/handoff" -name "*-developer*.md" 2>/dev/null || true)
  [[ -n $files ]] || { echo n/a; return; }
  # shellcheck disable=SC2086
  awk '
    /^## / { in_d = ($0 ~ /^## Dispositions/) ; next }
    /^\*\*Dispositions\*\*/ { in_d = 1; next }
    /^\*\*[A-Z]/ { in_d = 0 }
    in_d && match($0, /(impl-critic|code-review|reviewer|tester|live-tester|perf|security)/) {
      g = substr($0, RSTART, RLENGTH)
      if ($0 ~ /not-worth-it/) d = 4; else if ($0 ~ /intentional/) d = 3; else if ($0 ~ /[^-]wrong/) d = 2; else if ($0 ~ /fixed/) d = 1; else next
      n[g, d]++; seen[g] = 1
    }
    END {
      out = ""
      for (g in seen) out = out (out == "" ? "" : "; ") g " " n[g,1]+0 "/" n[g,2]+0 "/" n[g,3]+0 "/" n[g,4]+0
      print (out == "" ? "none" : out)
    }' $files
}

review_rounds() {
  local n
  n=$(find "$1/.local/handoff" -name "*-review.md" 2>/dev/null | wc -l | tr -d " ")
  if [[ $n -eq 0 ]]; then echo n/a; else echo $((n - 1)); fi
}

stream_metrics() {
  local m
  m=$(jq -r 'select(.type == "result") | [(.total_cost_usd // "n/a"),
      (if .usage.input_tokens == null or .usage.output_tokens == null then "n/a" else .usage.input_tokens + .usage.output_tokens end),
      (.num_turns // "n/a")] | @tsv' "$1" 2>/dev/null | tail -n1 || true)
  [[ -n $m ]] || m=$'n/a\tn/a\tn/a'
  echo "$m"
}

USAGE_SUMMARY=$BENCH_DIR/../dev-agents/hooks/usage-summary.sh
USAGE_DIR=
CELLS=/dev/null
DISPOSITIONS=()

# keep_usage <task> <workspace>: copies the chain run's usage logs aside, so print_usage can sum them per task
# over all runs after row() has deleted the workspace copy.
keep_usage() {
  local f n=0
  [[ -n $USAGE_DIR ]] || return 0
  mkdir -p "$USAGE_DIR/$1"
  while IFS= read -r -d '' f; do
    n=$((n + 1))
    cp "$f" "$USAGE_DIR/$1/$(find "$USAGE_DIR/$1" -type f | wc -l | tr -d ' ')-$n.jsonl"
  done < <(find "$2/.local/handoff" -mindepth 2 -maxdepth 2 -name usage.jsonl -type f -print0 2>/dev/null)
}

# usage_table <workspace>: per-role token table from the chain run's usage logs (dev-agents hooks/usage-log.sh).
usage_table() {
  local logs=() f
  while IFS= read -r -d '' f; do logs+=("$f"); done < <(find "$1/.local/handoff" -mindepth 2 -maxdepth 2 -name usage.jsonl -type f -print0 2>/dev/null)
  if ((${#logs[@]} == 0)); then echo "no usage.jsonl (the usage hook did not run)"; return; fi
  bash "$USAGE_SUMMARY" "${logs[@]}"
}

print_row() { printf '%-18s %-7s %-6s %-30s %-9s %-9s %-6s %-7s %-9s %-8s %s\n' "$@"; }

# chain_stages <stream>: the specialist roles the lead spawned, sorted and comma-separated.
chain_stages() {
  jq -r 'select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and (.name == "Agent" or .name == "Task"))
    | .input.subagent_type // empty' "$1" 2>/dev/null | sed 's/^dev-agents://' | sort -u | paste -sd, - || true
}

# chain_fidelity <stream>: full when both review gates (critic and code-reviewer) ran; a variant that changes
# a gate's model is only exercised in a full run.
chain_fidelity() {
  local stages
  stages=",$(chain_stages "$1"),"
  if [[ $stages == *,critic,* && $stages == *,code-reviewer,* ]]; then echo full; else echo partial; fi
}

row() {
  local d=$1 problem name task arm ws work stream cost tokens turns rounds fnd ref outcome diff hidden chain=n/a
  name=$(basename "$d")
  task=${name%-*}
  arm=${name##*-}
  [[ -f $d/workspace.path && -f $d/stream.jsonl ]] || return 0
  ws=$(cat "$d/workspace.path")
  stream=$d/stream.jsonl
  [[ -d $ws ]] || { printf '%-18s %-7s workspace %s is gone\n' "$task" "$arm" "$ws"; return; }
  if ! problem=$(validate_expect "$task"); then
    printf '%-18s %-7s INVALID expect: %s\n' "$task" "$arm" "$problem"
    return
  fi
  work=$(mktemp -d)
  if ! prepare_copy "$ws" "$work"; then
    rm -rf "$work"
    printf '%-18s %-7s INVALID: the workspace contains a symlink\n' "$task" "$arm"
    return
  fi
  "${GIT[@]}" -C "$work" add -A -N
  IFS=$'\t' read -r cost tokens turns <<<"$(stream_metrics "$stream")"
  rounds=n/a
  fnd=n/a
  if [[ $arm == chain ]]; then
    rounds=$(review_rounds "$work")
    chain=$(chain_fidelity "$stream")
    fnd=$(findings "$task" "$work")
    keep_usage "$task" "$work"
    DISPOSITIONS+=("$task" "$(dispositions "$work")")
  fi
  ref=$(git apply --numstat --allow-empty "$BENCH_DIR/tasks/$task/reference.diff" | numstat_sum)
  outcome=$(outcome_verdict "$task" "$work" "$stream")
  diff="$("${GIT[@]}" -C "$work" diff --numstat bench-scaffold "${EXCLUDE[@]}" | numstat_sum) vs ref $ref"
  hidden=$(hidden_pass "$task" "$work")
  rm -rf "$work"
  print_row "$task" "$arm" "$hidden" "$outcome" "$cost" "$tokens" "$turns" "$rounds" "$fnd" "$chain" "$diff"
  [[ $arm != chain ]] || echo "  stages: $(chain_stages "$stream")"
  [[ ! -f $d/suspect ]] || echo "  suspect: $(tr '\n' ' ' <"$d/suspect")"
  [[ ! -f $d/stopped ]] || echo "  $(cat "$d/stopped")"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$task" "$arm" "$hidden" "$outcome" "$cost" "$tokens" "$turns" "$chain" >>"$CELLS"
}

# cells <file>: mean and range per task and arm over the runs, from the tab-separated rows row() appends.
cells() {
  sort -t $'\t' -k1,1 -k2,2 "$1" | awk -F '\t' '
    function flush() {
      if (key == "") return
      printf "%-18s %-7s %-7s %-7s %-24s %-10s %-6s %s\n", t, a, hp "/" n, ok "/" n,
        (cn ? sprintf("%.3f (%.3f-%.3f)", cs / cn, cmin, cmax) : "n/a"),
        (kn ? sprintf("%.1fk", ks / kn / 1000) : "n/a"), (un ? sprintf("%.1f", us / un) : "n/a"),
        (a == "chain" ? fu "/" n : "n/a")
    }
    {
      k = $1 SUBSEP $2
      if (k != key) { flush(); key = k; t = $1; a = $2; n = hp = ok = cn = cs = kn = ks = un = us = fu = 0 }
      n++; hp += ($3 == "pass"); ok += ($4 == "ok"); fu += ($8 == "full")
      if ($5 ~ /^[0-9.]+$/) { if (!cn || $5 < cmin) cmin = $5; if (!cn || $5 > cmax) cmax = $5; cn++; cs += $5 }
      if ($6 ~ /^[0-9]+$/) { kn++; ks += $6 }
      if ($7 ~ /^[0-9]+$/) { un++; us += $7 }
    }
    END { flush() }'
}

main() {
  local run=${1:?usage: bench/score.sh <run-dir>} d dirs=() runs
  [[ ! -f $run/variant.txt ]] || echo "variant: $(cat "$run/variant.txt")"
  USAGE_DIR=$(mktemp -d)
  CELLS=$USAGE_DIR/cells.tsv
  : >"$CELLS"
  # --runs writes run-<n>/<task>-<arm>; results from before it hold <task>-<arm> directly.
  for d in "$run"/run-*/*/ "$run"/*/; do [[ -f $d/workspace.path ]] && dirs+=("${d%/}"); done
  runs=$(find "$run" -mindepth 1 -maxdepth 1 -type d -name 'run-*' | wc -l | tr -d ' ')
  print_row task arm hidden outcome usd tokens turns rounds conf/rej chain diff
  for d in "${dirs[@]}"; do row "$d"; done
  echo "tokens = input + output (cache excluded); conf/rej = critic and reviewer findings matching the seeded defect vs not;"
  echo "chain = full when the critic and code-reviewer both ran (only full runs exercise a gate's model variant)"
  if ((runs > 1)); then
    printf '\nper cell over %s runs:\n' "$runs"
    printf '%-18s %-7s %-7s %-7s %-24s %-10s %-6s %s\n' task arm hidden outcome "usd mean (range)" tokens turns full
    cells "$CELLS"
  else
    echo "one run per cell: indicative only (use --runs 3 for spread)"
  fi
  print_usage
  rm -rf "$USAGE_DIR"
}

# Per-role token tables of the chain arm, one per task summed over its runs (`agents` counts distinct agent ids,
# so the same teammate name in several runs counts once), and the disposition counts of each run that has any.
print_usage() {
  local t i
  for t in "$USAGE_DIR"/*/; do
    [[ -d $t ]] || continue
    t=${t%/}
    printf '\nper-role usage, %s chain (%s logs):\n' "${t##*/}" "$(find "$t" -type f | wc -l | tr -d ' ')"
    if [[ -n $(find "$t" -type f) ]]; then bash "$USAGE_SUMMARY" "$t"/*.jsonl; else echo "no usage.jsonl (the usage hook did not run)"; fi
  done
  for ((i = 0; i < ${#DISPOSITIONS[@]}; i += 2)); do
    [[ ${DISPOSITIONS[i + 1]} != n/a && ${DISPOSITIONS[i + 1]} != none ]] || continue
    printf 'dispositions, %s chain (fixed/wrong/intentional/not-worth-it per gate): %s\n' "${DISPOSITIONS[i]}" "${DISPOSITIONS[i + 1]}"
  done
}

# sourced by selftest.sh for its tests, so only run when executed
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
