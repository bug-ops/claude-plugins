#!/usr/bin/env bash
# Exercises dev-agents/skills/agent-handoff/scripts/check-run.sh in a scratch repository: a passed
# check is reused only for the same command on the same code.
# shellcheck disable=SC2016,SC2034 # assertions are evaluated later, from single quotes
set -euo pipefail

script=$(cd "$(dirname "$0")/../.." && pwd -P)/dev-agents/skills/agent-handoff/scripts/check-run.sh
work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
status=0
run=.local/handoff/2026-12-25T10-00-00-develop
repo=$work/repo
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

git init -q "$repo"
cd "$repo"
mkdir -p src "$run"
printf 'target/\n' >.gitignore # `.local/` is deliberately not ignored
echo one >src/a.rs
echo log >CHANGELOG.md
git add .gitignore src CHANGELOG.md
git commit -qm init

count=$work/count
runs() { wc -l <"$count" | tr -d ' '; }
: >"$count"
cmd="echo x >>'$count'"
expect() { # <name> <expected number of real runs so far> [check-run options...]
  local name=$1 want=$2
  shift 2
  bash "$script" "$@" "$run" "$cmd" >"$work/out" 2>&1 || true
  if [[ $(runs) == "$want" ]]; then echo "ok   $name"; else
    echo "FAIL $name: $(runs) runs, expected $want" >&2
    cat "$work/out" >&2
    status=1
  fi
}
assert() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1" >&2; status=1; fi; }

expect "first call runs" 1
expect "same code is reused" 1
assert "a reuse says so" 'grep -q "REUSED pass" "$work/out"'
echo h >"$run/h.md"
expect "a handoff file does not change the code" 1
mkdir target && echo o >target/o
expect "an ignored file does not change the code" 1
expect "--force runs" 2 --force
echo two >>src/a.rs
expect "an edit runs" 3
git add -A src
expect "staging is reused" 3
git commit -qm two
expect "committing is reused" 3
echo new >src/b.rs
expect "an untracked file runs" 4
rm src/b.rs
expect "back to checked code is reused" 4
echo entry >>CHANGELOG.md
expect "--ignore disregards the named files" 4 --ignore '*.md'
expect "without --ignore the same edit runs" 5
echo three >>src/a.rs
expect "--ignore still sees code edits" 6 --ignore '*.md'
(cd src && bash "$script" "$run" "$cmd" >/dev/null)
assert "another directory runs, in the same ledger" '[[ $(runs) == 7 && ! -d src/.local ]]'
git worktree add -q "$work/linked" HEAD
(cd "$work/linked" && bash "$script" "$run" "$cmd" >/dev/null)
assert "a linked worktree uses the ledger of the main one" '[[ ! -d $work/linked/.local ]]'
assert "no index or worktree change is left behind" '[[ -z $(git diff --cached --name-only) ]]'

cmd="echo x >>'$count'; exit 3"
: >"$count"
code=0; bash "$script" "$run" "$cmd" >/dev/null || code=$?
assert "the exit status is the command's" '[[ $code == 3 ]]'
expect "a failure is never reused" 2
flaky="test ! -e '$work/broken'"
bash "$script" "$run" "$flaky" >/dev/null
touch "$work/broken"
bash "$script" --force "$run" "$flaky" >/dev/null || true
assert "a later failure revokes a pass" '! bash "$script" "$run" "$flaky" >/dev/null'
assert "a failing pipeline fails" '! bash "$script" "$run" "false | cat" >/dev/null'

cmd="echo x >>'$count'; echo y >>src/a.rs"
: >"$count"
expect "code that changes during the run" 1
assert "is reported" 'grep -q "changed during the run" "$work/out"'
expect "and is not reused" 2

cmd="echo x >>'$count' # aged"
: >"$count"
expect "a fresh record" 1
jq -c '.at -= 90000' "$run/checks.jsonl" >"$work/l" && mv "$work/l" "$run/checks.jsonl"
expect "expires after a day" 2
echo 'not json' >>"$run/checks.jsonl"
expect "a broken line does not hide the others" 2
out=$(bash "$script" --status "$run")
assert "--status lists the checks of the current code" '[[ $out == "tree "*"passed  $cmd"* && $out != *"exit 3"* ]]'

mkdir "$work/plain" && cd "$work/plain"
assert "outside git the command still runs" '[[ $(bash "$script" h "echo hi") == *hi*"not recorded"* ]]'
exit "$status"
