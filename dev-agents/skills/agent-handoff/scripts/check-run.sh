#!/usr/bin/env bash
# Runs a project check once per state of the code. The result goes to `{handoff dir}/checks.jsonl`
# with the git tree id of the working tree (tracked and untracked files, `.local/` and ignored files
# left out), so a later agent that asks for the same command on the same code gets the recorded pass.
#
#   check-run.sh [--force] [--ignore <pathspec>]... <handoff dir> '<command>'
#   check-run.sh --status [--ignore <pathspec>]... <handoff dir>
#
# Only a pass is reused: same command text, same directory, same tree, at most 24 hours old, and no
# later failure on that tree. `--ignore` disregards differences in files the command does not read.
# The exit status is the command's own (0 for a reused pass). Without git or jq the command still
# runs, unrecorded.
set -uo pipefail

max_age=86400
usage() { sed -n '6,7s/^# *//p' "$0" >&2; exit 2; }

force=0 status=0 ignore=()
while [[ ${1:-} == --* ]]; do
  case $1 in
    --force) force=1 ;;
    --status) status=1 ;;
    --ignore) [[ -n ${2:-} ]] || usage; ignore+=(":(top,exclude)$2"); shift ;;
    *) usage ;;
  esac
  shift
done
[[ $# == $((2 - status)) && -n $1 ]] || usage
dir=${1%/} cmd=${2:-}

top=$(git rev-parse --show-toplevel 2>/dev/null) || top=
prefix=$(git rev-parse --show-prefix 2>/dev/null)
if [[ $dir != /* ]]; then
  # `.local/` of a linked worktree can be missing: the run directory is then in the main worktree.
  main=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
  main=${main%/.git}
  if [[ ! -d ${top:-.}/$dir && -n $main && -d $main/$dir ]]; then dir=$main/$dir; else dir=${top:-$PWD}/$dir; fi
fi
ledger=$dir/checks.jsonl

tree_id() {
  [[ -n $top ]] && command -v jq >/dev/null 2>&1 || return 1
  # a tree id records only the commit of a submodule, not its uncommitted changes
  if [[ -f $top/.gitmodules ]]; then
    # shellcheck disable=SC2016 # expanded by the shell git starts in each submodule
    git -C "$top" submodule foreach -q --recursive 'test -z "$(git status --porcelain)"' >/dev/null 2>&1 || return 1
  fi
  local tmp id
  tmp=$(mktemp -d) || return 1
  cp "$(git rev-parse --path-format=absolute --git-path index)" "$tmp/index" 2>/dev/null
  id=$(GIT_INDEX_FILE=$tmp/index git -C "$top" add -A -- . ':(top,exclude).local' >/dev/null 2>&1 &&
    GIT_INDEX_FILE=$tmp/index git -C "$top" write-tree 2>/dev/null)
  rm -rf "$tmp"
  [[ -n $id ]] && echo "$id"
}

same_code() { # <recorded tree> <current tree>
  [[ $1 == "$2" ]] && return 0
  [[ ${#ignore[@]} -gt 0 ]] && git -C "$top" diff --quiet "$1" "$2" -- . "${ignore[@]}" 2>/dev/null
}

# Prints the newest fresh record of a command that covers the current tree.
find_record() { # <command> <current tree>
  local rec
  while IFS= read -r rec; do
    if same_code "$(jq -r .tree <<<"$rec")" "$2"; then
      echo "$rec"
      return 0
    fi
  done < <(jq -Rnc --arg c "$1" --arg p "$prefix" --argjson min "$(($(date +%s) - max_age))" \
    '[inputs | fromjson? | select(.command == $c and .prefix == $p and .at >= $min and .tree != null)] | reverse[]' \
    "$ledger" 2>/dev/null)
  return 1
}

tree=$(tree_id) || tree=

if [[ $status == 1 ]]; then
  [[ -n $tree ]] || { echo "check-run: no tree id, nothing can be reused"; exit 0; }
  echo "tree ${tree:0:12}"
  [[ -f $ledger ]] || exit 0
  while IFS= read -r c; do
    c=$(jq -r . <<<"$c")
    rec=$(find_record "$c" "$tree") || continue
    jq -r '(if .exit == 0 then "passed" else "FAILED" end) + "  " + .command' <<<"$rec"
  done < <(jq -Rnc --arg p "$prefix" '[inputs | fromjson? | select(.prefix == $p) | .command] | unique[]' "$ledger")
  exit 0
fi

if [[ $force == 0 && -n $tree && -f $ledger ]] && rec=$(find_record "$cmd" "$tree") &&
  [[ $(jq -r .exit <<<"$rec") == 0 ]]; then
  jq -r '"check-run: REUSED pass of \(.time) (tree \(.tree[0:12]), \(.seconds)s, log \(.log)): \(.command)"' <<<"$rec"
  exit 0
fi

mkdir -p "$dir/checks" || exit 2
start=$(date +%s)
log=$dir/checks/$(date +%Y-%m-%dT%H-%M-%S)-$$.log
bash -o pipefail -c "$cmd" >"$log" 2>&1 </dev/null
code=$?
seconds=$(($(date +%s) - start))

note=
if [[ -n $tree && $(tree_id) != "$tree" ]]; then
  tree=
  note=", the code changed during the run: not reusable"
elif [[ -z $tree ]]; then
  note=", not recorded"
fi
if command -v jq >/dev/null 2>&1; then
  jq -nc --arg time "$(date +%Y-%m-%dT%H:%M:%S)" --argjson at "$start" --arg tree "$tree" --arg prefix "$prefix" \
    --arg command "$cmd" --argjson exit "$code" --argjson seconds "$seconds" --arg log "$log" \
    '{time: $time, at: $at, tree: (if $tree == "" then null else $tree end), prefix: $prefix, command: $command,
      exit: $exit, seconds: $seconds, log: $log}' >>"$ledger"
fi

if [[ $code == 0 ]]; then tail -n 5 "$log"; verdict=PASSED; else tail -n 60 "$log"; verdict="FAILED (exit $code)"; fi
echo "check-run: $verdict in ${seconds}s (tree ${tree:0:12}, log $log$note): $cmd"
exit "$code"
