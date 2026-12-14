#!/usr/bin/env bash
# Negative tests of the lean-verify gate: the fixture passes, every bad variant fails.
# Cases marked lean need lake on PATH; without it they are skipped and the run says so.
# Usage: run.sh [case-name ...]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
scripts="$here/../scripts"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
has_lake=false
command -v lake >/dev/null && has_lake=true

base="$work/base"
cp -R "$here/fixture" "$base"
mkdir -p "$base/formal/scripts"
cp "$scripts/check-gate.sh" "$scripts/trace-check.py" "$base/formal/scripts/"
(
  cd "$base"
  git init -q
  git -c user.name=fixture -c user.email=fixture@example.invalid add -A
  git -c user.name=fixture -c user.email=fixture@example.invalid commit -qm fixture
  python3 formal/scripts/trace-check.py approve --decision approved --requirements FR-001,FR-002 \
    --method cli --by fixture >/dev/null
  git -c user.name=fixture -c user.email=fixture@example.invalid add -A
  git -c user.name=fixture -c user.email=fixture@example.invalid commit -qm approve
)

replace() { python3 - "$@" <<'PY'
import sys
path, old, new = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
assert old in text, f"{old!r} not in {path}"
open(path, "w", encoding="utf-8").write(text.replace(old, new, 1))
PY
}

# name | needs (trace|lean) | expected (pass|fail) | mutation
mutate() {
  case $1 in
    good) ;;
    sorry-in-model) replace formal/Stack/Model.lean "x :: s" "sorry" ;;
    axiom-declared) printf '\naxiom cheat : False\n' >>formal/Stack/Model.lean ;;
    weakened-statement) replace formal/Stack/Spec/Stack.lean "= some (x, s)" "≠ none" ;;
    model-changed) replace formal/Stack/Model.lean "x :: s" "s ++ [x]" ;;
    unapproved) git rm -q -r formal/events ;;
    dangling-requirement) replace specs/stack/spec.md "### FR-002" "### FR-020" ;;
    missing-theorem) replace formal/trace.yaml "Stack.Proofs.popNonEmpty" "Stack.Proofs.popNonEmptyX" ;;
    missing-witness) replace formal/trace.yaml "    witnesses: [Stack.Spec.popNonEmpty_witness]" "" ;;
    implemented-by) replace formal/Stack/Model.lean "def push" "@[implemented_by pop] def push" ;;
    skip-kernel) printf '\nset_option debug.skipKernelTC true\n' >>formal/Stack/Proofs/Stack.lean ;;
    spec-imports-proofs) replace formal/Stack/Spec/Stack.lean "import Stack.Model" "import Stack.Model
import Stack.Proofs.Stack" ;;
    unimported-file) printf 'theorem t : True := trivial\n' >formal/Stack/Proofs/Extra.lean ;;
    event-edited) replace "$(ls formal/events/*.yaml)" "method: cli" "method: ask-user-question" ;;
    gate-event-committed) printf 'event: proof_checked\nid: evt-x-proof_checked\n' >formal/events/evt-x-proof_checked.yaml ;;
    l3-target) replace formal/trace.yaml "target: L2" "target: L3" ;;
    sorry-in-proof) replace formal/Stack/Proofs/Stack.lean "  intro s x
  rfl" "  sorry" ;;
    proof-of-weaker) replace formal/Stack/Proofs/Stack.lean "theorem popAfterPush : Stack.Spec.popAfterPush := by
  intro s x
  rfl" "theorem popAfterPush : True := trivial" ;;
    native-decide) replace formal/Stack/Proofs/Stack.lean "  intro s x
  rfl" "  have : (2 : Nat) + 2 = 4 := by native_decide
  intro s x
  rfl" ;;
    native-decide-allowed)
      mutate native-decide
      replace formal/trace.yaml "  native_decide: []" "  native_decide: [Stack.Proofs.popAfterPush]" ;;
    *) echo "unknown case $1" >&2; return 1 ;;
  esac
}

cases=(
  "good lean pass"
  "sorry-in-model trace fail"
  "axiom-declared trace fail"
  "weakened-statement trace fail"
  "model-changed trace fail"
  "unapproved trace fail"
  "dangling-requirement trace fail"
  "missing-theorem trace fail"
  "missing-witness trace fail"
  "implemented-by trace fail"
  "skip-kernel trace fail"
  "spec-imports-proofs trace fail"
  "unimported-file trace fail"
  "event-edited trace fail"
  "gate-event-committed trace fail"
  "l3-target trace fail"
  "sorry-in-proof lean fail"
  "proof-of-weaker lean fail"
  "native-decide lean fail"
  "native-decide-allowed lean pass"
)

failures=0 skipped=0 ran=0
for entry in "${cases[@]}"; do
  read -r name needs expected <<<"$entry"
  if (($#)) && [[ " $* " != *" $name "* ]]; then continue; fi
  if [[ $needs == lean && $has_lake == false ]]; then
    echo "SKIP $name (needs lake)"
    skipped=$((skipped + 1))
    continue
  fi
  dir="$work/$name"
  cp -R "$base" "$dir"
  (cd "$dir" && mutate "$name")
  if [[ $has_lake == true ]]; then
    cmd=(bash "$dir/formal/scripts/check-gate.sh" --formal-dir "$dir/formal")
  else
    cmd=(python3 "$dir/formal/scripts/trace-check.py" --formal-dir "$dir/formal" check --require-approval)
  fi
  actual=pass
  "${cmd[@]}" >"$work/$name.log" 2>&1 || actual=fail
  [[ -n ${VERBOSE:-} ]] && sed "s/^/     /" "$work/$name.log"
  ran=$((ran + 1))
  if [[ $actual == "$expected" ]]; then
    echo "ok   $name ($actual)"
  else
    echo "FAIL $name: expected $expected, got $actual"
    sed 's/^/     /' "$work/$name.log"
    failures=$((failures + 1))
  fi
done

if [[ $has_lake == false ]]; then
  echo "note: no lake on PATH; trace-level checks only, the 'good' case was checked without Lean"
  cp -R "$base" "$work/good-trace"
  if python3 "$work/good-trace/formal/scripts/trace-check.py" --formal-dir "$work/good-trace/formal" check --require-approval >"$work/good-trace.log" 2>&1; then
    echo "ok   good (trace-level pass)"
  else
    echo "FAIL good (trace-level): expected pass"
    sed 's/^/     /' "$work/good-trace.log"
    failures=$((failures + 1))
  fi
fi
echo "ran $ran, failed $failures, skipped $skipped"
((failures == 0))
