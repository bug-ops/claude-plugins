#!/usr/bin/env bash
# Acceptance tests for the guard.sh tokenizer (#74), registry age/download warnings (#73),
# session-scoped jq warning (M8), and the read-only role's own-file exemption (M11).
# Helpers (stub curl, payload, expect) are copied from test-hooks.sh because that file runs its
# cases at top level and cannot be sourced. The stub curl here also honours -o and -w.
set -uo pipefail

guard=$(cd "$(dirname "$0")/../.." && pwd -P)/dev-agents/hooks/guard.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)
status=0

mkdir -p "$work/bin" "$work/config/teams/t1" "$work/repo/src" "$work/repo/.local" "$work/repo/tests" \
  "$work/home" "$work/tmp"
git -C "$work/repo" init -q
touch "$work/repo/src/a.rs" "$work/repo/tests/t.rs"
printf 'tests/t.rs\ntests/future.rs\n' >"$work/repo/.local/protected-tests"

ago() {
  date -u -d "$1 days ago" +%Y-%m-%dT%H:%M:%S 2>/dev/null || date -u -v-"$1"d +%Y-%m-%dT%H:%M:%S
}
export STUB_YOUNG_TS
STUB_YOUNG_TS=$(ago 1)

export STUB_LOG=$work/curl.log

cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
[[ $1 == -q ]] || exit 7
url=${*: -1}
printf '%s\n' "$url" >>"$STUB_LOG"
args=("$@")
out="" wfmt=""
for ((i = 0; i < ${#args[@]}; i++)); do
  case ${args[i]} in
    -o) out=${args[i + 1]} ;;
    -w) wfmt=${args[i + 1]} ;;
  esac
done
old='2020-01-01T00:00:00'
code=200
body='{}'
case $url in
  *zzz-neterr*) exit 6 ;;
  *proxy.golang.org/*[A-Z]*) body='bad request: invalid escaped module path' code=404 ;;
  *zzz-missing* | */crates/2 | */2) body='' code=404 ;;
  *proxy.golang.org/*zzz-goyoung/@v/list) body=$'v0.1.0\n' ;;
  *proxy.golang.org/*zzz-gosort/@v/list) body=$'v1.10.0\nv0.10.0\nv0.9.0\n' ;;
  *proxy.golang.org/*zzz-gopseudo/@v/list) body='' ;;
  *proxy.golang.org/*zzz-goyoung/@v/v0.1.0.info | *proxy.golang.org/*zzz-gosort/@v/v0.9.0.info | *proxy.golang.org/*zzz-gopseudo/@latest)
    body="{\"Version\":\"v0.1.0\",\"Time\":\"${STUB_YOUNG_TS}Z\"}" ;;
  *proxy.golang.org/*/@v/list) body=$'v1.0.0\n' ;;
  *proxy.golang.org/*.info | *proxy.golang.org/*/@latest) body="{\"Version\":\"v1.0.0\",\"Time\":\"${old}Z\"}" ;;
  *reservoir.lean-lang.org*zzz-leanyoung*) body="{\"createdAt\":\"${STUB_YOUNG_TS}Z\",\"stars\":0}" ;;
  *reservoir.lean-lang.org*) body="{\"createdAt\":\"${old}Z\",\"stars\":10}" ;;
  *crates.io*zzz-young*) body="{\"crate\":{\"created_at\":\"$STUB_YOUNG_TS.123456+00:00\",\"recent_downloads\":50000}}" ;;
  *crates.io*zzz-lowdl*) body="{\"crate\":{\"created_at\":\"$old.123456+00:00\",\"recent_downloads\":3}}" ;;
  *crates.io*zzz-oldpop*) body="{\"crate\":{\"created_at\":\"$old.123456+00:00\",\"recent_downloads\":500000}}" ;;
  *crates.io*zzz-huge*)
    {
      printf '{"crate":{"created_at":"%s.123456+00:00","recent_downloads":99999},"pad":"' "$old"
      head -c 5000000 /dev/zero | tr '\0' 'a'
      printf '"}'
    } >"${TMPDIR:-/tmp}/stub-huge.$$"
    body=$(cat "${TMPDIR:-/tmp}/stub-huge.$$")
    rm -f "${TMPDIR:-/tmp}/stub-huge.$$" ;;
  *api.npmjs.org*zzz-npmyoung*) body='{"downloads":99999}' ;;
  *api.npmjs.org*zzz-npmlow*) body='{"downloads":3}' ;;
  *api.npmjs.org*zzz-npmpop*) body='{"downloads":500000}' ;;
  *api.npmjs.org*zzz-dlerr*) body='' code=500 ;;
  *registry.npmjs.org*zzz-npmyoung*) body="{\"time\":{\"created\":\"$STUB_YOUNG_TS.000Z\"}}" ;;
  *pypistats.org*zzz-pyyoung*) body='{"data":{"last_month":99999}}' ;;
  *pypistats.org*zzz-pylow*) body='{"data":{"last_month":3}}' ;;
  *pypistats.org*zzz-pypop*) body='{"data":{"last_month":500000}}' ;;
  *pypistats.org*zzz-pydlerr*) body='' code=429 ;;
  *pypi.org*zzz-pyyoung*) body="{\"releases\":{\"0.1\":[{\"upload_time_iso_8601\":\"$STUB_YOUNG_TS.000000Z\"}]}}" ;;
  *pypi.org*zzz-pylow* | *pypi.org*zzz-pypop* | *pypi.org*zzz-pydlerr*)
    body="{\"releases\":{\"0.1\":[],\"0.2\":[{\"upload_time_iso_8601\":\"2024-05-01T00:00:00.000000Z\"},{\"upload_time_iso_8601\":\"$old.000000Z\"}]}}" ;;
  *registry.npmjs.org*zzz-npmlow* | *registry.npmjs.org*zzz-npmpop* | *registry.npmjs.org*zzz-dlerr*) body="{\"time\":{\"created\":\"$old.000Z\"}}" ;;
esac
if [[ -n $out ]]; then
  printf '%s' "$body" >"$out"
  printf '%s' "${wfmt//%\{http_code\}/$code}"
else
  printf '%s%s' "$body" "${wfmt//%\{http_code\}/$code}"
fi
EOF
chmod +x "$work/bin/curl"

cat >"$work/config/teams/t1/config.json" <<'EOF'
{"leadSessionId":"sess-1","members":[]}
EOF

extra_env=()
py_unset=(-u PIP_INDEX_URL -u PIP_EXTRA_INDEX_URL -u PIP_CONFIG_FILE -u UV_INDEX -u UV_DEFAULT_INDEX -u UV_INDEX_URL -u UV_EXTRA_INDEX_URL -u UV_CONFIG_FILE -u XDG_CONFIG_HOME -u VIRTUAL_ENV)
go_unset=(-u GOPROXY -u GOPRIVATE -u GONOPROXY -u GONOSUMDB -u GOENV -u RESERVOIR_API_URL -u RESERVOIR_API_BASE_URL)
repo=$work/repo

run() {
  env -u CARGO_HOME -u NPM_CONFIG_USERCONFIG "${py_unset[@]}" "${go_unset[@]}" "${extra_env[@]+"${extra_env[@]}"}" PATH="$work/bin:$PATH" HOME="$work/home" \
    TMPDIR="$work/tmp" CLAUDE_CONFIG_DIR="$work/config" CLAUDE_PROJECT_DIR=/nonexistent bash "$guard" <<<"$1"
}

# sid "-" omits session_id from the payload
payload() {
  jq -nc --arg tool "$1" --arg input "$2" --arg cwd "$3" --arg at "${4:-}" --arg sid "${5:-sess-1}" '
    {tool_name: $tool, cwd: $cwd, tool_input: ($input | fromjson)}
    + (if $sid != "-" then {session_id: $sid} else {} end)
    + (if $at != "" then {agent_type: $at} else {} end)'
}

decision() { jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$1" >/dev/null 2>&1 && echo deny || echo allow; }

expect() {
  local want=$1 name=$2 out got
  out=$(run "$3")
  got=$(decision "$out")
  if [[ $got == "$want" ]]; then echo "ok   $name"; else
    echo "FAIL $name: expected $want, got $got: $out" >&2
    status=1
  fi
}

# want: yes|no; optional needle that the warning must contain
expect_warning() {
  local want=$1 name=$2 out got=no needle=${4:-} msg
  out=$(run "$3")
  msg=$(jq -r '.systemMessage // empty' <<<"$out" 2>/dev/null)
  [[ -n $msg ]] && got=yes
  if [[ $got == yes && -n $needle && $msg != *"$needle"* ]]; then got="yes-without-'$needle'"; fi
  if [[ $got == "$want" || ( $want == yes && -n $needle && $got == yes ) ]]; then echo "ok   $name"; else
    echo "FAIL $name: expected warning=$want${needle:+ containing '$needle'}, got $got: $out" >&2
    status=1
  fi
}

cmd_in() { jq -nc --arg c "$1" '{command: $c}'; }
file_in() { jq -nc --arg p "$1" '{file_path: $p}'; }
bash_as() { payload Bash "$(cmd_in "$2")" "$repo" "$1" "${3:-sess-1}"; }
dev="dev-agents:developer"
nl=$'\n'

# ---- #74: the 14 bypass shapes (deny) ----
expect deny "#74 git -C with a quoted dir" "$(bash_as $dev 'git -C "dir with space" commit -m x')"
expect deny "#74 command git" "$(bash_as $dev 'command git commit -m x')"
expect deny "#74 xargs git" "$(bash_as $dev 'xargs git commit')"
expect deny "#74 exec git" "$(bash_as $dev 'exec git push')"
expect deny "#74 if/then" "$(bash_as $dev 'if true; then git commit -m x; fi')"
expect deny "#74 brace group" "$(bash_as $dev '{ git commit -m x; }')"
expect deny "#74 sudo git" "$(bash_as $dev 'sudo git commit -m x')"
expect deny "#74 absolute path git" "$(bash_as $dev '/usr/bin/git commit -m x')"
expect deny "#74 quoted git" "$(bash_as $dev '"git" commit -m x')"
expect deny "#74 backslash continuation" "$(bash_as $dev "git \\${nl} commit -m x")"
expect deny "#74 time git" "$(bash_as $dev 'time git commit -m x')"
expect deny "#74 nice git" "$(bash_as $dev 'nice git push')"
expect deny "#74 env with an option" "$(bash_as $dev 'env -i git commit -m x')"
expect deny "#74 eval git" "$(bash_as $dev 'eval git commit -m x')"

# ---- #74: prefix variants with a value-taking option ----
expect deny "#74 env -u takes a value" "$(bash_as $dev 'env -u FOO git commit -m x')"
expect deny "#74 sudo -u takes a value" "$(bash_as $dev 'sudo -u root git push')"
expect deny "#74 xargs -n takes a value" "$(bash_as $dev 'xargs -n1 git commit')"
expect deny "#74 nice -n takes a value" "$(bash_as $dev 'nice -n 5 git push')"
expect deny "#74 exec -a takes a value" "$(bash_as $dev 'exec -a x git push')"
expect deny "#74 time -p" "$(bash_as $dev 'time -p git commit -m x')"
expect deny "#74 git -c global with value" "$(bash_as $dev 'git -c user.name=x commit -m x')"
expect deny "#74 git --git-dir value" "$(bash_as $dev 'git --git-dir .git push')"
expect deny "#74 assignment prefix" "$(bash_as $dev 'FOO=1 git commit -m x')"
expect deny "#74 while loop" "$(bash_as $dev 'while true; do git push; done')"
expect deny "#74 negation" "$(bash_as $dev '! git commit -m x')"
expect deny "#74 nested bash -c" "$(bash_as $dev "bash -c \"bash -c 'git commit -m x'\"")"
expect deny "#74 env -S split string" "$(bash_as $dev "env -S 'git commit -m x'")"

# ---- wrappers Claude Code's permission matcher strips ----
expect deny "wrapper timeout with a duration" "$(bash_as $dev 'timeout 600 git push')"
expect deny "wrapper timeout with options" "$(bash_as $dev 'timeout -s KILL -k 5 --preserve-status 30s git commit -m x')"
expect deny "wrapper timeout after an assignment" "$(bash_as $dev 'FOO=1 timeout 5 git commit -m x')"
expect deny "wrapper nohup" "$(bash_as $dev 'nohup git push')"
expect deny "wrapper stdbuf joined mode" "$(bash_as $dev 'stdbuf -oL git push')"
expect deny "wrapper stdbuf separate mode" "$(bash_as $dev 'stdbuf -o L -e 0 git push')"
expect deny "wrapper builtin" "$(bash_as $dev 'builtin git push')"
expect deny "wrapper noglob" "$(bash_as $dev 'noglob git push')"
expect deny "wrapper chain" "$(bash_as $dev 'nohup nice -n 5 timeout 60 git push')"
expect allow "wrapper timeout around another command" "$(bash_as $dev 'timeout 60 git status')"
expect allow "wrapper timeout whose duration looks like a command" "$(bash_as $dev 'timeout git status')"

# ---- #74: false positives (allow) ----
expect allow "#74 FP quoted body line starts with git commit" \
  "$(bash_as $dev "gh issue create --body \"notes${nl}git commit is banned\"")"
expect allow "#74 FP heredoc body line starts with git push" \
  "$(bash_as $dev "gh issue create --body-file - <<'EOF'${nl}notes${nl}git push origin${nl}EOF")"
expect allow "#74 FP unquoted heredoc body without expansions is inert" \
  "$(bash_as $dev "cat <<EOF${nl}git push origin${nl}EOF")"
expect allow "#74 git status stays allowed" "$(bash_as $dev 'git status && git diff')"
expect allow "#74 commit as an argument of another subcommand" "$(bash_as $dev 'git log --grep commit')"
expect allow "#74 echo mention" "$(bash_as $dev 'echo git commit')"
expect allow "#74 main session may commit through a prefix" "$(bash_as '' 'sudo git commit -m x')"

# ---- S1: shell-interpreter heredocs ----
expect deny "S1 bash heredoc runs git commit" "$(bash_as $dev "bash <<'EOF'${nl}git commit -m x${nl}EOF")"
expect deny "S1 sh heredoc installs a missing package" "$(bash_as $dev "sh <<'EOF'${nl}npm install zzz-missing-pkg${nl}EOF")"
expect deny "S1 cat heredoc piped into bash" "$(bash_as $dev "cat <<'EOF' | bash${nl}git push${nl}EOF")"
expect allow "S1 gh heredoc with git push text" "$(bash_as $dev "gh issue create --body-file - <<'EOF'${nl}git push${nl}EOF")"

# ---- N1: expansions in heredoc bodies ----
expect deny "N1 unquoted heredoc: \$(git push) in the body runs" \
  "$(bash_as $dev "gh issue create --body-file - <<EOF${nl}status: \$(git push origin HEAD)${nl}EOF")"
expect deny "N1 unquoted heredoc: backtick git push in the body runs" \
  "$(bash_as $dev "gh issue create --body-file - <<EOF${nl}status: \`git push origin HEAD\`${nl}EOF")"
expect allow "N1 quoted heredoc: \$(git push) in the body is inert" \
  "$(bash_as $dev "gh issue create --body-file - <<'EOF'${nl}status: \$(git push origin HEAD)${nl}EOF")"

# ---- S2: non-literal words ----
expect allow "S2 package name with a command substitution suffix" "$(bash_as '' 'npm install zzz-missing-pkg$(echo -suffix)')"
expect allow "S2 package name from a command substitution" "$(bash_as '' 'npm install $(echo zzz-missing-pkg)')"
expect allow "S2 variable command word is a documented miss" "$(bash_as $dev '$GIT commit -m x')"
expect deny "S2 expansion in a later argument does not hide git commit" "$(bash_as $dev 'git commit -m "$(date)"')"
expect deny "S2 git commit inside a command substitution" "$(bash_as $dev 'echo $(git commit -m x)')"

# ---- rule 4 on the tokenizer ----
expect deny "M2 sudo npm install of a missing package" "$(bash_as '' 'sudo npm install zzz-missing-pkg')"
expect deny "wrapper timeout npm install of a missing package" "$(bash_as '' 'timeout 120 npm install zzz-missing-pkg')"
expect allow "F1 package-manager words inside a quoted body are not an install" \
  "$(bash_as '' 'gh issue create --body "steps; npm install zzz-missing-pkg fails"')"
expect deny "#73 yarn workspace app add of a missing package" "$(bash_as '' 'yarn workspace app add zzz-missing-pkg')"
expect allow "#73 yarn workspace name is not a package" "$(bash_as '' 'yarn workspace zzz-missing-ws add lodash')"
expect deny "PyPI: sudo pip3.13 install of a missing package" "$(bash_as '' 'sudo -H pip3.13 install zzz-missing-pkg')"
expect deny "PyPI: quoted manager word" "$(bash_as '' '"uv" add zzz-missing-pkg')"
expect deny "PyPI: install inside bash -c" "$(bash_as '' "bash -c 'cd app && uv pip install zzz-missing-pkg'")"
expect allow "PyPI: installer words inside a quoted body are not an install" \
  "$(bash_as '' 'gh issue create --body "steps; pip install zzz-missing-pkg fails"')"
expect deny "Go: sudo go get of a missing module" "$(bash_as '' 'sudo -E go get example.com/zzz-missing-mod')"
expect deny "Go: quoted go word" "$(bash_as '' '"go" get example.com/zzz-missing-mod')"
expect deny "Go: go install inside bash -c" "$(bash_as '' "bash -c 'cd tools && go install example.com/zzz-missing-mod/cmd/x@v1.0.0'")"
expect allow "Go: go words inside a quoted body are not an install" \
  "$(bash_as '' 'gh issue create --body "steps; go get example.com/zzz-missing-mod fails"')"

# ---- M2 documented behaviour ----
expect deny "M2 bare role name via payload still applies rule 3" "$(bash_as developer 'git commit -m x')"

# ---- #73: age and download warnings ----
expect allow "#73 young crate is never denied" "$(bash_as '' 'cargo add zzz-young')"
expect_warning yes "#73 young crate warns" "$(bash_as '' 'cargo add zzz-young')" zzz-young
expect_warning yes "#73 low-download crate names the 90-day window" "$(bash_as '' 'cargo add zzz-lowdl')" "90 days"
expect_warning no "#73 old popular crate is silent" "$(bash_as '' 'cargo add zzz-oldpop')"
expect_warning no "#73 200 without fields is silent" "$(bash_as '' 'cargo add serde')"
expect_warning no "#73 multi-MB body is handled silently" "$(bash_as '' 'cargo add zzz-huge')"
expect_warning yes "#73 young npm package warns" "$(bash_as '' 'npm install zzz-npmyoung')" zzz-npmyoung
expect_warning yes "#73 low-download npm package names the last-month window" "$(bash_as '' 'npm install zzz-npmlow')" "last month"
expect_warning no "#73 old popular npm package is silent" "$(bash_as '' 'npm install zzz-npmpop')"
expect_warning yes "#73 downloads API error warns not verified" "$(bash_as '' 'npm install zzz-dlerr')" "not verified"
expect allow "#73 downloads API error is never a denial" "$(bash_as '' 'npm install zzz-dlerr')"
expect allow "PyPI: young package is never denied" "$(bash_as '' 'uv add zzz-pyyoung')"
expect_warning yes "PyPI: young package warns" "$(bash_as '' 'uv add zzz-pyyoung')" "1 day(s) ago"
expect_warning yes "PyPI: low-download package names the last-month window" "$(bash_as '' 'pip install zzz-pylow')" "last month"
expect_warning yes "PyPI: the name is normalized before the lookup" "$(bash_as '' 'uv add Zzz_PyLow')" "last month"
expect_warning no "PyPI: old popular package is silent" "$(bash_as '' 'poetry add zzz-pypop')"
expect_warning yes "PyPI: downloads API error warns not verified" "$(bash_as '' 'pdm add zzz-pydlerr')" "not verified"
expect allow "PyPI: downloads API error is never a denial" "$(bash_as '' 'pdm add zzz-pydlerr')"
expect allow "Go: young module is never denied" "$(bash_as '' 'go get example.com/zzz-goyoung')"
expect_warning yes "Go: young module warns" "$(bash_as '' 'go get example.com/zzz-goyoung@v0.1.0')" "1 day(s) ago"
expect_warning yes "Go: age comes from the lowest version in numeric order" "$(bash_as '' 'go get example.com/zzz-gosort')" "1 day(s) ago"
expect_warning yes "Go: module with only pseudo-versions takes the age of @latest" \
  "$(bash_as '' 'go install example.com/zzz-gopseudo@latest')" "1 day(s) ago"
expect_warning no "Go: old module is silent (no download check for Go)" "$(bash_as '' 'go get golang.org/x/mod')"
expect_warning yes "Go: network error warns" "$(bash_as '' 'go get example.com/zzz-neterr')" "Could not verify"
expect allow "Go: network error is never a denial" "$(bash_as '' 'go get example.com/zzz-neterr')"
: >"$STUB_LOG"
run "$(bash_as '' 'go get github.com/zzz-missing-org/Repo/sub/pkg')" >/dev/null
want="https://proxy.golang.org/github.com/zzz-missing-org/!repo/sub/pkg/@v/list
https://proxy.golang.org/github.com/zzz-missing-org/!repo/sub/@v/list
https://proxy.golang.org/github.com/zzz-missing-org/!repo/@v/list"
if [[ $(cat "$STUB_LOG") == "$want" ]]; then echo "ok   Go: escaped prefixes are queried down to host/owner/repo"; else
  echo "FAIL Go: prefix lookups: $(cat "$STUB_LOG")" >&2
  status=1
fi
extra_env=(DEV_AGENTS_DEP_MIN_AGE_DAYS=0)
expect_warning no "#73 min-age threshold is configurable" "$(bash_as '' 'cargo add zzz-young')"
extra_env=(DEV_AGENTS_DEP_MIN_DOWNLOADS=1)
expect_warning no "#73 min-downloads threshold is configurable" "$(bash_as '' 'cargo add zzz-lowdl')"
extra_env=()
expect_warning yes "#73 manifest edit gets the same warning" \
  "$(payload Write "$(jq -nc --arg p "$repo/Cargo.toml" --arg c $'[dependencies]\nzzz-young = "1"\n' '{file_path:$p,content:$c}')" "$repo")" zzz-young
expect_warning yes "Lean: young Reservoir package in lakefile.toml warns" \
  "$(payload Write "$(jq -nc --arg p "$repo/lakefile.toml" --arg c $'[[require]]\nname = "zzz-leanyoung"\nscope = "zzz-owner"\n' '{file_path:$p,content:$c}')" "$repo")" "1 day(s) ago"
expect_warning no "Lean: old Reservoir package is silent (no download check)" \
  "$(payload Write "$(jq -nc --arg p "$repo/lakefile.toml" --arg c $'[[require]]\nname = "batteries"\nscope = "leanprover-community"\n' '{file_path:$p,content:$c}')" "$repo")"

# M1: lookup leaves the state dir as it found it (markers and records survive, temp files do not)
mkdir -p "$repo/src2"
expect allow "M1 setup: critic records a new file" \
  "$(payload Write "$(file_in "$repo/src2/rec.rs")" "$repo" dev-agents:critic sess-m1)"
state=$work/tmp/dev-agents-guard-$UID
before=$(find "$work/tmp" -type f | wc -l | tr -d ' ')
run "$(bash_as '' 'cargo add zzz-lowdl')" >/dev/null
after=$(find "$work/tmp" -type f | wc -l | tr -d ' ')
if [[ -d $state && $before -ge 1 && $before == "$after" ]]; then echo "ok   M1 lookup keeps state and leaves no temp files"; else
  echo "FAIL M1 lookup state: state dir '$state' exists=$([[ -d $state ]] && echo y || echo n), files before=$before after=$after" >&2
  status=1
fi

# ---- M11: read-only role may edit only files it created ----
critic="dev-agents:critic"
reviewer="dev-agents:code-reviewer"
mk() { mkdir -p "$(dirname "$1")"; : >"$1"; }
f=$repo/src/created_by_critic.rs
expect allow "M11 critic writes a new file" "$(payload Write "$(file_in "$f")" "$repo" $critic sess-m11)"
mk "$f"
expect allow "M11 critic edits the file it created" "$(payload Edit "$(file_in "$f")" "$repo" $critic sess-m11)"
expect deny "M11 another read-only role cannot edit that file" "$(payload Edit "$(file_in "$f")" "$repo" $reviewer sess-m11)"
expect deny "M11 the same role in another session cannot edit it" "$(payload Edit "$(file_in "$f")" "$repo" $critic sess-other)"
expect deny "M11 existing file never created by the role is denied" "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" $critic sess-m11)"
mk "$repo/tests/future.rs"
payload Write "$(file_in "$repo/tests/future.rs")" "$repo" $critic sess-m11 >/dev/null
expect deny "M11 protected listed path stays denied after a Write" "$(payload Edit "$(file_in "$repo/tests/future.rs")" "$repo" $critic sess-m11)"
g=$repo/src/created_no_sid.rs
run "$(payload Write "$(file_in "$g")" "$repo" $critic -)" >/dev/null
mk "$g"
expect deny "M11 without a session id the old behaviour holds" "$(payload Edit "$(file_in "$g")" "$repo" $critic -)"
expect allow "M11 .local writes stay allowed" "$(payload Write "$(file_in "$repo/.local/handoff/x.md")" "$repo" $critic sess-m11)"

# ---- M8: jq missing warns once per session id ----
mkdir -p "$work/nojq" "$work/tmp-m8"
for t in bash env cat git dirname basename readlink realpath grep sed tr awk curl stat date id mkdir chmod mktemp rm head cut ls sort uniq wc find uname cp mv touch pwd sleep; do
  src=$(command -v "$t" 2>/dev/null || true)
  [[ -n $src && $src == /* ]] && ln -sf "$src" "$work/nojq/$t"
done
ln -sf "$work/bin/curl" "$work/nojq/curl"
nojq_warns() {
  local out
  out=$(env PATH="$work/nojq" HOME="$work/home" TMPDIR="$work/tmp-m8" CLAUDE_CONFIG_DIR="$work/config" \
    "$work/nojq/bash" "$guard" <<<"$1")
  [[ $out == *systemMessage* ]] && echo yes || echo no
}
nojq_expect() {
  local want=$1 name=$2 got
  got=$(nojq_warns "$3")
  if [[ $got == "$want" ]]; then echo "ok   $name"; else
    echo "FAIL $name: expected warning=$want, got $got" >&2
    status=1
  fi
}
p_a=$(payload Bash "$(cmd_in 'git status')" "$repo" $dev sess-A)
p_b=$(payload Bash "$(cmd_in 'git status')" "$repo" $dev sess-B)
p_n=$(payload Bash "$(cmd_in 'git status')" "$repo" $dev -)
nojq_expect yes "M8 first call of a session warns" "$p_a"
nojq_expect no "M8 second call of the same session is silent" "$p_a"
nojq_expect yes "M8 a new session id warns again" "$p_b"
nojq_expect yes "M8 no session id warns on every call (1)" "$p_n"
nojq_expect yes "M8 no session id warns on every call (2)" "$p_n"

# ---- validator findings: io-number redirects ----
expect allow "S1 io-number: cargo add of an existing crate with 2>&1" "$(bash_as '' 'cargo add serde 2>&1')"
expect allow "S1 io-number: cargo add with 2>/dev/null" "$(bash_as '' 'cargo add serde 2>/dev/null')"
expect allow "S1 io-number: cargo add with 2>>log" "$(bash_as '' 'cargo add serde 2>>log')"
expect allow "S1 io-number: cargo add with 1>out" "$(bash_as '' 'cargo add serde 1>out')"
expect allow "S1 io-number: cargo add with >&2" "$(bash_as '' 'cargo add serde >&2')"
expect allow "S1 io-number: cargo add with &>file" "$(bash_as '' 'cargo add serde &>file')"
expect allow "S1 io-number: npm install with 2>&1" "$(bash_as '' 'npm install lodash 2>&1')"
expect deny "S1 io-number: leading 2>&1 before git commit" "$(bash_as $dev '2>&1 git commit -m x')"
expect deny "S1 io-number: trailing 2>&1 after git commit" "$(bash_as $dev 'git commit -m x 2>&1')"
expect deny "S1 io-number: leading 2>/dev/null before git push" "$(bash_as $dev '2>/dev/null git push')"
expect deny "S1 io-number: leading 1>out before git commit" "$(bash_as $dev '1>out git commit -m x')"
expect deny "S1 io-number: leading &>file before git commit" "$(bash_as $dev '&>file git commit -m x')"
expect deny "S1 io-number: leading >&2 before git push" "$(bash_as $dev '>&2 git push')"
expect deny "S1 io-number: 2>/dev/null before npm install of a missing package" "$(bash_as '' '2>/dev/null npm install zzz-missing-pkg')"
expect deny "S1 io-number: missing package followed by 2>&1" "$(bash_as '' 'npm install zzz-missing-pkg 2>&1')"

# ---- validator findings: here-strings ----
expect deny "herestring: bash <<< 'git push'" "$(bash_as $dev "bash <<< 'git push'")"
expect deny "herestring: cat <<< piped into sh" "$(bash_as $dev 'cat <<< "git push" | sh')"
expect deny "herestring: sh <<< installs a missing package" "$(bash_as '' 'sh <<< "npm install zzz-missing-pkg"')"
expect allow "herestring: gh with a git push text" "$(bash_as $dev 'gh issue create --body-file - <<< "git push"')"
expect allow "herestring: cat of a git push text" "$(bash_as $dev 'cat <<< "git push"')"

# ---- validator findings: created-file record forgery (M6/S2) ----
forge="$repo/forged.txt"$'\n'"critic"$'\t'"$repo/src/a.rs"
run "$(payload Write "$(file_in "$forge")" "$repo" $critic sess-forge)" >/dev/null
expect deny "M6 newline in a Write path cannot forge a created-file record" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" $critic sess-forge)"
forge2="$repo/forged2.txt"$'\t'"x"$'\n'"critic"$'\t'"$repo/src/a.rs"
run "$(payload Write "$(file_in "$forge2")" "$repo" $critic sess-forge2)" >/dev/null
expect deny "M6 tab and newline in a Write path cannot forge a created-file record" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" $critic sess-forge2)"

# ---- validator findings: depth cap must not fail open silently (S4) ----
expect_not_silent() {
  local name=$1 out
  out=$(run "$2")
  if [[ $(decision "$out") == deny ]] || jq -e '.systemMessage // empty' <<<"$out" >/dev/null 2>&1; then echo "ok   $name"; else
    echo "FAIL $name: silent allow: $out" >&2
    status=1
  fi
}
deep_open=$(printf '$(%.0s' {1..17})
deep_close=$(printf ')%.0s' {1..17})
expect_not_silent "S4 17 nested substitutions then git push is denied or warned" "$(bash_as $dev "echo ${deep_open}echo${deep_close}; git push")"
deep_open=$(printf '$(%.0s' {1..10})
deep_close=$(printf ')%.0s' {1..10})
expect deny "S4 10 nested substitutions then git push is denied" "$(bash_as $dev "echo ${deep_open}echo${deep_close}; git push")"

# ---- validator findings: leading-zero thresholds (M5) ----
extra_env=(DEV_AGENTS_DEP_MIN_AGE_DAYS=08)
expect_warning yes "M5 min-age 08 still warns for a 1-day-old crate" "$(bash_as '' 'cargo add zzz-young')" zzz-young
extra_env=(DEV_AGENTS_DEP_MIN_DOWNLOADS=0100)
expect_warning yes "M5 min-downloads 0100 still warns for a 3-download crate" "$(bash_as '' 'cargo add zzz-lowdl')" "90 days"
extra_env=()

# ---- arithmetic shifts and unterminated heredocs ----
expect deny "arith: (( x = x<<2 )) is not a heredoc, the next line's git commit runs" \
  "$(bash_as $dev "x=1; (( x = x<<2 ))${nl}git commit -m x")"
expect deny "arith: \$(( 1<<2 )) is not a heredoc, the next line's git push runs" \
  "$(bash_as $dev "echo \$(( 1<<2 ))${nl}git push")"
expect allow "arith: \$(( 1<<2 )) alone is allowed" "$(bash_as $dev 'echo $(( 1<<2 ))')"
expect allow "arith: \$(( 1<<2 )) next to git status is allowed" "$(bash_as $dev "x=\$(( 1<<2 ))${nl}git status")"
expect deny "heredoc: unterminated heredoc fails closed, the remaining git commit is tokenized" \
  "$(bash_as $dev "cat <<EOF${nl}git commit -m x")"
expect deny "heredoc: unterminated quoted heredoc to bash fails closed" \
  "$(bash_as $dev "bash <<'EOF'${nl}git push")"
expect allow "heredoc: terminated quoted heredoc to cat keeps git commit inert" \
  "$(bash_as $dev "cat <<'EOF'${nl}git commit -m x${nl}EOF")"
expect deny "heredoc: command after a terminated heredoc still runs" \
  "$(bash_as $dev "cat <<'EOF'${nl}text${nl}EOF${nl}git commit -m x")"

# ---- bash options before -c ----
expect deny "bash -o pipefail -c runs git commit" "$(bash_as $dev 'bash -o pipefail -c "git commit -m x"')"
expect deny "bash -O extglob -c runs git commit" "$(bash_as $dev 'bash -O extglob -c "git commit -m x"')"
expect deny "bash -euo pipefail -c runs git commit" "$(bash_as $dev 'bash -euo pipefail -c "git commit -m x"')"
expect deny "bash -ec runs git commit" "$(bash_as $dev 'bash -ec "git commit -m x"')"
expect deny "bash --noprofile -c runs git commit" "$(bash_as $dev 'bash --noprofile -c "git commit -m x"')"
expect allow "bash -o pipefail -c with a harmless command" "$(bash_as $dev 'bash -o pipefail -c "echo ok"')"

# ---- ambiguous (( and $(( openings (M7/M8) ----
expect deny "M7 \$((git push) ) is a subshell in a command substitution" "$(bash_as $dev 'echo $((git push) )')"
expect deny "M7 ((git push) ; true) is nested subshells" "$(bash_as $dev '((git push) ; true)')"
expect deny "M8 backtick git push inside \$(( ))" "$(bash_as $dev 'echo $((`git push`))')"
expect allow "M7 \$((1<<3)) stays allowed" "$(bash_as $dev 'echo $((1<<3))')"
expect deny "M7 (( x = x<<2 )) newline git commit stays denied" "$(bash_as $dev "(( x = x<<2 ))${nl}git commit -m x")"

expect deny "M7 arithmetic shift by a variable named like a heredoc delimiter is not a heredoc" \
  "$(bash_as $dev "x=\$(( 1<<EOF ))${nl}git push${nl}EOF")"
expect deny "M7 command substitution inside \$(( )) runs git push" "$(bash_as $dev 'echo $(( $(git push) + 1 ))')"
expect deny "M7 nested parentheses in \$(( )) then git push" "$(bash_as $dev "echo \$(( (1+2)*3 ))${nl}git push")"
expect allow "M7 nested parentheses in \$(( )) alone" "$(bash_as $dev 'echo $(( (1+2)*3 ))')"

# ---- N2 and prefilter: bounded runtime on large payloads ----
big_payload() { # <kind> -> writes $work/big.json
  local kind=$1
  {
    case $kind in
      dense) printf "bash <<'EOF'\n"; yes 'echo ab; ls "x" | wc' | head -c 200000 || true; printf '\ngit commit -m x\nEOF\n' ;;
      dense30) printf "bash <<'EOF'\n"; yes 'echo ab; ls "x" | wc' | head -c 10000 || true; printf '\ngit commit -m x\nEOF\n' ;;
      inert) printf "gh issue create --body-file - <<'EOF'\n"; yes 'git commit text; cargo build' | head -c 200000 || true; printf '\nEOF\n' ;;
    esac
  } >"$work/big.cmd"
  jq -nc --rawfile c "$work/big.cmd" --arg cwd "$repo" --arg at "$dev" \
    '{tool_name:"Bash",session_id:"sess-big",cwd:$cwd,agent_type:$at,tool_input:{command:$c}}' >"$work/big.json"
}
bounded() { # <bash-binary> <limit-seconds>; returns 1 on timeout
  local start=$SECONDS pid
  env PATH="$work/bin:$PATH" HOME="$work/home" TMPDIR="$work/tmp" CLAUDE_CONFIG_DIR="$work/config" \
    "$1" "$guard" <"$work/big.json" >"$work/big.out" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if ((SECONDS - start >= $2)); then
      kill "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      return 1
    fi
    sleep 1
  done
  wait "$pid"
}
big_check() { # <name> <kind> <bash-binary>
  big_payload "$2"
  if ! bounded "$3" 10; then
    echo "FAIL $1: guard did not finish within 10 s" >&2
    status=1
  elif [[ $2 == dense && $(jq -r '.systemMessage // empty' "$work/big.out" 2>/dev/null) != *"larger than"* ]]; then
    echo "FAIL $1: over-cap command must carry the 'larger than' warning: $(head -c 200 "$work/big.out")" >&2
    status=1
  else
    echo "ok   $1"
  fi
}
# well under the tokenize cap: the tokenizer really runs, so the body's git commit must be denied; generous bound for loaded CI
under_cap() { # <name> <bash-binary>
  big_payload dense30
  if ! bounded "$2" 25; then echo "FAIL $1: guard did not finish within 25 s" >&2; status=1
  elif [[ $(decision "$(cat "$work/big.out")") == deny ]]; then echo "ok   $1"
  else echo "FAIL $1: expected deny, got: $(head -c 200 "$work/big.out")" >&2; status=1; fi
}
big_check "prefilter 200 KB inert gh heredoc (bash)" inert bash
under_cap "N2 10 KB token-dense interpreter heredoc ending in git commit is denied (bash)" bash
if [[ -x /bin/bash && $(/bin/bash -c 'echo $BASH_VERSION') == 3.2.* ]]; then
  big_check "N2 200 KB token-dense interpreter heredoc on /bin/bash 3.2" dense /bin/bash
  big_check "prefilter 200 KB inert gh heredoc on /bin/bash 3.2" inert /bin/bash
  under_cap "N2 10 KB token-dense interpreter heredoc ending in git commit is denied on /bin/bash 3.2" /bin/bash
else
  echo "skip N2 /bin/bash 3.2 cases (/bin/bash is not bash 3.2 here)"
  big_check "N2 200 KB token-dense interpreter heredoc (bash)" dense bash
fi

exit "$status"
