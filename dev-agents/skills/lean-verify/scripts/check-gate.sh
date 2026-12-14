#!/usr/bin/env bash
# Mechanical gate of lean-verify: lake build, source scan, type check of every traced theorem
# against its approved statement, and #print axioms. Only this script writes proof events.
# Usage: check-gate.sh [--formal-dir DIR] [--level L0|L1|L2] [--emit-dir DIR] [--allow-unapproved]
#   --level             cap every requirement's target at this level (default: each at its target)
#   --emit-dir          write proof_checked or proof_failed there (never inside formal/events)
#   --allow-unapproved  skip the approval check, for self-checks while drafting; emits nothing
# Exit codes: 0 gate passed, 1 gate failed, 2 usage or setup error.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
formal=formal
level=()
emit=()
approval=(--require-approval)

while (($#)); do
  case $1 in
    --formal-dir) formal=${2:?}; shift 2 ;;
    --level) level=(--level "${2:?}"); shift 2 ;;
    --emit-dir) emit=(--emit-dir "${2:?}"); shift 2 ;;
    --allow-unapproved) approval=(); shift ;;
    -h | --help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "check-gate: unknown argument: $1" >&2; exit 2 ;;
  esac
done

if ((${#emit[@]})) && ((${#approval[@]} == 0)); then
  echo "check-gate: --emit-dir cannot be combined with --allow-unapproved" >&2
  exit 2
fi
[[ -f $formal/trace.yaml ]] || { echo "check-gate: $formal/trace.yaml not found" >&2; exit 2; }
command -v lake >/dev/null || { echo "check-gate: lake not on PATH (install elan: https://lean-lang.org/install)" >&2; exit 2; }

trace=(python3 "$here/trace-check.py" --formal-dir "$formal")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

build=ok
(cd "$formal" && lake build) >"$work/build.log" 2>&1 || build=failed

lean=skipped
if [[ $build == ok ]]; then
  mkdir -p "$formal/.gate"
  "${trace[@]}" gate-file ${level[@]+"${level[@]}"} >"$formal/.gate/Gate.lean"
  lean=ok
  (cd "$formal" && lake env lean .gate/Gate.lean) >"$work/gate.log" 2>&1 || lean=failed
fi

"${trace[@]}" audit ${level[@]+"${level[@]}"} ${approval[@]+"${approval[@]}"} ${emit[@]+"${emit[@]}"} \
  --build "$build" --build-log "$work/build.log" --lean "$lean" --lean-log "$work/gate.log"
