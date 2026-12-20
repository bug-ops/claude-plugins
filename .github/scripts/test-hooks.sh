#!/usr/bin/env bash
# Feeds synthetic PreToolUse payloads to dev-agents/hooks/guard.sh and checks allow/deny.
# Registry lookups use a stub curl, so the run is offline and deterministic.
set -euo pipefail

guard=$(cd "$(dirname "$0")/../.." && pwd -P)/dev-agents/hooks/guard.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
work=$(cd "$work" && pwd -P)
status=0

mkdir -p "$work/bin" "$work/config/teams/t1" "$work/config/teams/t2" \
  "$work/repo/src" "$work/repo/.local" "$work/repo/tests" "$work/other/src" "$work/memory" "$work/home" "$work/tmp"
git -C "$work/repo" init -q
git -C "$work/other" init -q
git -C "$work/config" init -q
mkdir -p "$work/config/agent-memory/x"
touch "$work/config/agent-memory/x/MEMORY.md"
touch "$work/repo/src/a.rs" "$work/repo/tests/t.rs" "$work/other/src/b.rs" "$work/memory/MEMORY.md"
printf 'tests/t.rs\n' >"$work/repo/.local/protected-tests"

cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
url=${*: -1}
[[ $1 == -q ]] || exit 7
args=("$@")
out=""
for ((i = 0; i < ${#args[@]}; i++)); do
  [[ ${args[i]} == -o ]] && out=${args[i + 1]}
done
body='{}'
code=200
case $url in
  *zzz-neterr*) exit 6 ;;
  *proxy.golang.org/*[A-Z]*) body='bad request: invalid escaped module path' code=404 ;;
  *zzz-missing*) body='' code=404 ;;
esac
printf '%s' "$body" >"$out"
printf '%s' "$code"
EOF
chmod +x "$work/bin/curl"

cat >"$work/config/teams/t1/config.json" <<'EOF'
{"leadSessionId":"sess-1","members":[
 {"agentId":"critic-1@t1","name":"critic-1","agentType":"dev-agents:critic"},
 {"agentId":"developer-1@t1","name":"developer-1","agentType":"dev-agents:developer"}]}
EOF
cat >"$work/config/teams/t2/config.json" <<'EOF'
{"leadSessionId":"sess-2","members":[
 {"agentId":"critic-2@t2","name":"critic-2","agentType":"dev-agents:critic"}]}
EOF

extra_env=()
py_unset=(-u PIP_INDEX_URL -u PIP_EXTRA_INDEX_URL -u PIP_CONFIG_FILE -u UV_INDEX -u UV_DEFAULT_INDEX -u UV_INDEX_URL -u UV_EXTRA_INDEX_URL -u UV_CONFIG_FILE -u XDG_CONFIG_HOME -u VIRTUAL_ENV)
go_unset=(-u GOPROXY -u GOPRIVATE -u GONOPROXY -u GONOSUMDB -u GOENV -u RESERVOIR_API_URL -u RESERVOIR_API_BASE_URL)

run() {
  env -u CARGO_HOME -u NPM_CONFIG_USERCONFIG "${py_unset[@]}" "${go_unset[@]}" "${extra_env[@]+"${extra_env[@]}"}" PATH="$work/bin:$PATH" HOME="$work/home" TMPDIR="$work/tmp" CLAUDE_CONFIG_DIR="$work/config" CLAUDE_PROJECT_DIR=/nonexistent \
    bash "$guard" <<<"$1"
}

payload() {
  jq -nc --arg tool "$1" --arg input "$2" --arg cwd "$3" --arg at "${4:-}" --arg aid "${5:-}" --arg sid "${6:-sess-1}" '
    {tool_name: $tool, session_id: $sid, cwd: $cwd, tool_input: ($input | fromjson)}
    + (if $at != "" then {agent_type: $at} else {} end)
    + (if $aid != "" then {agent_id: $aid} else {} end)'
}

expect() {
  local want=$1 name=$2 out got=allow reason
  out=$(run "$3")
  jq -e '.hookSpecificOutput.permissionDecision == "deny"' <<<"$out" >/dev/null 2>&1 && got=deny
  if [[ $got == "$want" ]]; then
    reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out" 2>/dev/null)
    echo "ok   $name${reason:+ -> $reason}"
  else
    echo "FAIL $name: expected $want, got $got: $out" >&2
    status=1
  fi
}

expect_warning() {
  local want=$1 name=$2 out got=no
  out=$(run "$3")
  jq -e '.systemMessage // empty' <<<"$out" >/dev/null 2>&1 && got=yes
  if [[ $got == "$want" ]]; then
    echo "ok   $name"
  else
    echo "FAIL $name: expected warning=$want, got $got: $out" >&2
    status=1
  fi
}

file_in() { jq -nc --arg p "$1" '{file_path: $p}'; }
cmd_in() { jq -nc --arg c "$1" '{command: $c}'; }
repo=$work/repo

# Rule 1 and D1/D2: read-only role, root from the target file, canonical paths
expect deny "D1 read-only role edits existing file in another repo than cwd" \
  "$(payload Edit "$(file_in "$work/other/src/b.rs")" "$repo" dev-agents:critic)"
expect deny "rule 1 bare role name resolves" \
  "$(payload Write "$(file_in "$repo/src/a.rs")" "$repo" critic)"
expect allow "rule 1 new file is allowed" \
  "$(payload Write "$(file_in "$repo/tests/new_repro.rs")" "$repo" dev-agents:critic)"
expect allow "rule 1 write under .local is allowed" \
  "$(payload Write "$(file_in "$repo/.local/handoff/x.md")" "$repo" dev-agents:critic)"
expect deny "D2 .local/../src traversal on an existing file" \
  "$(payload Edit "$(file_in "$repo/.local/../src/a.rs")" "$repo" dev-agents:critic)"
expect deny "D2 unresolvable .. after a missing directory" \
  "$(payload Write "$(file_in "$repo/.local/missing/../../src/a.rs")" "$repo" dev-agents:critic)"
expect allow "D2 agent memory outside the root is never blocked" \
  "$(payload Write "$(file_in "$work/memory/MEMORY.md")" "$repo" dev-agents:critic)"
expect allow "M9 agent memory inside a git root that holds the config dir is exempt" \
  "$(payload Write "$(file_in "$work/config/agent-memory/x/MEMORY.md")" "$work/config" dev-agents:critic)"
expect allow "rule 1 developer role may edit source" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" dev-agents:developer)"
expect allow "unresolved role fails open" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo")"
expect allow "other plugin agent type fails open" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" other:critic)"

# Rule 2 and D3: protected tests and marker
expect deny "rule 2 protected test denied for the main session" \
  "$(payload Edit "$(file_in "$repo/tests/t.rs")" "$repo")"
expect deny "rule 2 protected test denied for developer" \
  "$(payload Edit "$(file_in "$repo/tests/./t.rs")" "$repo" dev-agents:developer)"
expect allow "rule 2 unlisted test file allowed" \
  "$(payload Write "$(file_in "$repo/tests/other.rs")" "$repo" dev-agents:developer)"
expect deny "D3 role cannot edit the marker" \
  "$(payload Write "$(file_in "$repo/.local/protected-tests")" "$repo" dev-agents:developer)"
expect allow "D3 main session may edit the marker" \
  "$(payload Write "$(file_in "$repo/.local/protected-tests")" "$repo")"

# D4: team lookup by leadSessionId when agent_type is absent
expect deny "D4 teammate resolved through the matching team" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" "" critic-1@t1 sess-1)"
expect allow "D4 same agent_id with another session_id fails open" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" "" critic-1@t1 sess-3)"
expect allow "D4 member of a different team is not resolved" \
  "$(payload Edit "$(file_in "$repo/src/a.rs")" "$repo" "" critic-2@t2 sess-1)"

# Rule 5: holdout acceptance tests are hidden from the developer
mkdir -p "$repo/.local/holdout/tests"
touch "$repo/.local/holdout/tests/h.rs"
expect deny "rule 5 developer Read of a holdout test" \
  "$(payload Read "$(file_in "$repo/.local/holdout/tests/h.rs")" "$repo" dev-agents:developer)"
expect deny "rule 5 traversal into the holdout dir" \
  "$(payload Read "$(file_in "$repo/.local/../.local/holdout/tests/h.rs")" "$repo" developer)"
expect deny "rule 5 developer Grep inside the holdout dir" \
  "$(payload Grep "$(jq -nc --arg p "$repo/.local/holdout" '{pattern: "fn", path: $p}')" "$repo" dev-agents:developer)"
expect deny "rule 5 developer Glob naming the holdout dir" \
  "$(payload Glob "$(jq -nc '{pattern: ".local/holdout/**/*.rs"}')" "$repo" dev-agents:developer)"
expect deny "rule 5 developer Bash naming the holdout dir" \
  "$(payload Bash "$(cmd_in 'cat .local/holdout/tests/h.rs')" "$repo" dev-agents:developer)"
expect allow "rule 5 tester may read the holdout tests" \
  "$(payload Read "$(file_in "$repo/.local/holdout/tests/h.rs")" "$repo" dev-agents:testing-engineer)"
expect allow "rule 5 main session may read the holdout tests" \
  "$(payload Read "$(file_in "$repo/.local/holdout/tests/h.rs")" "$repo")"
expect allow "rule 5 developer Read of a visible test" \
  "$(payload Read "$(file_in "$repo/tests/t.rs")" "$repo" dev-agents:developer)"

# Rule 3: git commit and push
expect deny "rule 3 developer git commit" \
  "$(payload Bash "$(cmd_in 'git add -A && git commit -m x')" "$repo" dev-agents:developer)"
expect deny "rule 3 git push with global flags" \
  "$(payload Bash "$(cmd_in 'git -C . push origin HEAD')" "$repo" dev-agents:testing-engineer)"
expect deny "rule 3 bash -c wrapper" \
  "$(payload Bash "$(cmd_in "bash -c 'git commit -m x'")" "$repo" dev-agents:debugger)"
expect allow "rule 3 git status allowed" \
  "$(payload Bash "$(cmd_in 'git status && git diff')" "$repo" dev-agents:developer)"
expect allow "rule 3 mention inside grep allowed" \
  "$(payload Bash "$(cmd_in 'grep "git commit" README.md')" "$repo" dev-agents:developer)"
expect allow "rule 3 main session may commit" \
  "$(payload Bash "$(cmd_in 'git commit -m x')" "$repo")"

# Rule 4: registry existence
expect deny "rule 4 cargo add of a missing crate" \
  "$(payload Bash "$(cmd_in 'cargo add serde zzz-missing-crate --features derive')" "$repo")"
expect allow "rule 4 cargo add of existing crates, feature value not treated as a crate" \
  "$(payload Bash "$(cmd_in 'cargo add serde --features zzz-missing-feature')" "$repo")"
expect deny "rule 4 npm install of a missing package" \
  "$(payload Bash "$(cmd_in 'npm install -D zzz-missing-pkg@1.2.3')" "$repo")"
expect allow "rule 4 npm install without names" \
  "$(payload Bash "$(cmd_in 'npm install')" "$repo")"
expect allow "rule 4 cargo add --path is not checked" \
  "$(payload Bash "$(cmd_in 'cargo add zzz-missing-crate --path ../x')" "$repo")"
expect allow "rule 4 npm file: spec is not checked" \
  "$(payload Bash "$(cmd_in 'npm install file:../zzz-missing-pkg')" "$repo")"
expect allow "rule 4 network error allows" \
  "$(payload Bash "$(cmd_in 'cargo add zzz-neterr')" "$repo")"
expect deny "rule 4 pesde add of a missing package" \
  "$(payload Bash "$(cmd_in 'pesde add scope/zzz-missing')" "$repo")"
printf 'registry=https://example.invalid/\n' >"$repo/.npmrc"
expect allow "rule 4 project with an alternative npm registry is skipped" \
  "$(payload Bash "$(cmd_in 'npm install zzz-missing-pkg')" "$repo")"
rm "$repo/.npmrc"

# Rule 4: PyPI
pypi() { payload Bash "$(cmd_in "$1")" "$repo"; }
expect deny "rule 4 uv add of a missing package" "$(pypi 'uv add httpx zzz-missing-pkg')"
expect deny "rule 4 pip install strips extras and the specifier" "$(pypi "pip install 'zzz-missing-pkg[socks]>=2,<3'")"
expect deny "rule 4 python -m pip install" "$(pypi '.venv/bin/python3 -X dev -m pip install zzz-missing-pkg')"
expect deny "rule 4 uv pip install" "$(pypi 'uv pip install --python .venv zzz-missing-pkg')"
expect deny "rule 4 uv tool install" "$(pypi 'uv tool install zzz-missing-pkg@latest')"
expect deny "rule 4 poetry add with a group" "$(pypi 'poetry add -G dev zzz-missing-pkg@^1.2')"
expect deny "rule 4 pdm add" "$(pypi 'pdm add -d zzz-missing-pkg')"
expect deny "rule 4 pipenv install" "$(pypi 'pipenv install --dev zzz-missing-pkg')"
expect deny "rule 4 pipx -f is boolean: the name after it is checked" "$(pypi 'pipx install -f zzz-missing-pkg')"
expect deny "rule 4 pip behind uv run" "$(pypi 'uv run --no-sync --group dev pip3 install zzz-missing-pkg')"
expect deny "rule 4 python -m pip behind poetry run" "$(pypi 'poetry run python -m pip install zzz-missing-pkg')"
expect allow "rule 4 uv add option values are not packages" \
  "$(pypi 'uv add --group zzz-missing-group --optional zzz-missing-extra httpx')"
expect allow "rule 4 pip -r and -e take no registry names" "$(pypi 'pip install -r zzz-missing.txt -e .')"
expect allow "rule 4 Python paths, wheels, and URLs are not registry names" \
  "$(pypi 'pip install ./zzz-missing zzz-missing-1.0-py3-none-any.whl git+https://example.invalid/zzz-missing.git "zzz-missing @ https://example.invalid/x.whl"')"
expect allow "rule 4 pip -i names another index" "$(pypi 'pip install -i https://example.invalid/simple zzz-missing-pkg')"
expect allow "rule 4 uv --index-url names another index" \
  "$(pypi 'uv pip install zzz-missing-pkg --index-url https://example.invalid/simple')"
expect allow "rule 4 another module run with python -m is not pip" \
  "$(pypi 'python -m piptools install zzz-missing-pkg && pip --version')"
printf '[[tool.uv.index]]\nname = "corp"\nurl = "https://example.invalid/simple"\n' >"$repo/pyproject.toml"
expect allow "rule 4 project with an alternative Python index is skipped" "$(pypi 'uv add zzz-missing-pkg')"
rm "$repo/pyproject.toml"

# Rule 4: Go modules
gomod() { payload Bash "$(cmd_in "$1")" "$repo"; }
expect deny "rule 4 go get of a missing module" "$(gomod 'go get example.com/zzz-missing-mod@v1.2.3')"
expect deny "rule 4 go get -u with several modules" "$(gomod 'go get -u golang.org/x/mod github.com/zzz-missing-org/repo')"
expect deny "rule 4 go get -tool" "$(gomod 'go get -tool github.com/zzz-missing-org/repo/cmd/tool')"
expect deny "rule 4 go install pkg@version" "$(gomod 'go install github.com/zzz-missing-org/repo/cmd/x@latest')"
expect deny "rule 4 go get with a build flag value" "$(gomod 'go get -tags zzz-tag -modfile go.alt.mod example.com/zzz-missing-mod')"
expect deny "rule 4 go get behind env" "$(gomod 'env GOFLAGS=-mod=mod go get example.com/zzz-missing-mod')"
expect allow "rule 4 go package path resolves to its module prefix" "$(gomod 'go get example.com/zzz-mod/zzz-missing-sub/pkg')"
expect allow "rule 4 go module paths are case-encoded for the proxy" "$(gomod 'go get github.com/Zzz-Owner/Repo@v1.0.0')"
expect allow "rule 4 go install without @version builds a local package" "$(gomod 'go install example.com/zzz-missing-mod/cmd/x')"
expect allow "rule 4 go local paths, all, std, patterns, and @none are not registry names" \
  "$(gomod 'go get ./zzz-missing ../zzz-missing all std cmd example.com/zzz-missing/... example.com/zzz-missing-mod@none && go install ./cmd/...@latest')"
expect allow "rule 4 go path without a dot in the first element is not a proxy module" "$(gomod 'go get zzz-missing/pkg')"
expect allow "rule 4 go flag values are not modules" "$(gomod 'go get -modfile example.com/zzz-missing-mod golang.org/x/mod')"
extra_env=('GOPRIVATE=example.com/zzz-*')
expect allow "rule 4 go module matching GOPRIVATE is skipped" "$(gomod 'go get example.com/zzz-missing-mod/pkg')"
expect deny "rule 4 GOPRIVATE skips only matching modules" "$(gomod 'go get github.com/zzz-missing-org/repo')"
extra_env=()

# Review fixes: agent memory in the project, symlink '..', CRLF marker, case folding
mkdir -p "$repo/.claude/agent-memory-local/r" "$repo/.claude/agent-memory/r" "$work/out"
touch "$repo/.claude/agent-memory-local/r/MEMORY.md" "$repo/.claude/agent-memory/r/MEMORY.md"
expect allow "S1 agent-memory-local inside the root is exempt" \
  "$(payload Write "$(file_in "$repo/.claude/agent-memory-local/r/MEMORY.md")" "$repo" dev-agents:researcher)"
expect allow "S1 agent-memory inside the root is exempt" \
  "$(payload Write "$(file_in "$repo/.claude/agent-memory/r/MEMORY.md")" "$repo" dev-agents:live-tester)"

ln -s "$repo/tests" "$work/out/link"
expect deny "L1 symlink/.. resolves physically" \
  "$(payload Edit "$(file_in "$work/out/link/../src/a.rs")" "$repo" dev-agents:critic)"

printf 'tests/crlf.rs\r\n' >>"$repo/.local/protected-tests"
touch "$repo/tests/crlf.rs"
expect deny "S3 CRLF marker line still protects" \
  "$(payload Edit "$(file_in "$repo/tests/crlf.rs")" "$repo" dev-agents:developer)"

if [[ -e $repo/.GIT ]]; then
  expect deny "M1 case-variant protected test" \
    "$(payload Edit "$(file_in "$repo/tests/T.RS")" "$repo" dev-agents:developer)"
  expect deny "M1 case-variant marker" \
    "$(payload Write "$(file_in "$repo/.local/PROTECTED-TESTS")" "$repo" dev-agents:developer)"
  expect deny "M1 case-variant repo prefix" \
    "$(payload Edit "$(file_in "$work/REPO/src/a.rs")" "$repo" dev-agents:critic)"
else
  echo "skip M1 case-insensitivity cases (case-sensitive volume)"
fi

printf '@corp:registry=https://example.invalid/\n' >"$work/home/.npmrc"
expect allow "S2 user-level npm registry config skips the check" \
  "$(payload Bash "$(cmd_in 'npm install zzz-missing-pkg')" "$repo")"
rm "$work/home/.npmrc"
expect allow "S2 scoped package missing on public npm only warns" \
  "$(payload Bash "$(cmd_in 'npm install @corp/zzz-missing')" "$repo")"
expect_warning yes "S2 scoped package missing carries a warning" \
  "$(payload Bash "$(cmd_in 'npm install @corp/zzz-missing')" "$repo")"
expect allow "S2 tarball spec is not a registry name" \
  "$(payload Bash "$(cmd_in 'npm install zzz-missing.tgz')" "$repo")"
expect allow "S2 npm: alias is not a registry name" \
  "$(payload Bash "$(cmd_in 'npm install foo@npm:zzz-missing')" "$repo")"
expect allow "S5 redirect target is not a package" \
  "$(payload Bash "$(cmd_in 'npm install lodash > zzz-missing.txt')" "$repo")"
expect deny "S5 pnpm add -w still checks the package" \
  "$(payload Bash "$(cmd_in 'pnpm add -w zzz-missing-pkg')" "$repo")"
expect deny "pnpm --workspace is boolean: the name before it is checked" \
  "$(payload Bash "$(cmd_in 'pnpm add zzz-missing-pkg --workspace')" "$repo")"
expect deny "pnpm --workspace is boolean: the name after it is checked" \
  "$(payload Bash "$(cmd_in 'pnpm add --workspace zzz-missing-pkg')" "$repo")"
expect allow "npm -w takes a value: the workspace name is not a package" \
  "$(payload Bash "$(cmd_in 'npm install -w zzz-missing-ws lodash')" "$repo")"
expect deny "npm -w takes a value: the following name is checked" \
  "$(payload Bash "$(cmd_in 'npm install -w pkg-a zzz-missing-pkg')" "$repo")"
expect deny "S5 quoted package name" \
  "$(payload Bash "$(cmd_in 'npm install "zzz-missing-pkg"')" "$repo")"
expect deny "S5 cargo +toolchain add" \
  "$(payload Bash "$(cmd_in 'cargo +nightly add zzz-missing-crate')" "$repo")"
expect deny "S5 npm global flag before install" \
  "$(payload Bash "$(cmd_in 'npm --prefix x install zzz-missing-pkg')" "$repo")"

# S10: only a non-default registry disables rule 4
printf '//registry.npmjs.org/:_authToken=secret\n' >"$work/home/.npmrc"
expect deny "S10 npm auth line for the default registry keeps rule 4 on" \
  "$(payload Bash "$(cmd_in 'npm install zzz-missing-pkg')" "$repo")"
printf 'registry=https://registry.npmjs.org/\n' >"$work/home/.npmrc"
expect deny "S10 explicit default npm registry keeps rule 4 on" \
  "$(payload Bash "$(cmd_in 'npm install zzz-missing-pkg')" "$repo")"
printf 'registry=https://npm.example.invalid/\n' >"$work/home/.npmrc"
expect allow "S10 custom npm registry turns rule 4 off" \
  "$(payload Bash "$(cmd_in 'npm install zzz-missing-pkg')" "$repo")"
rm "$work/home/.npmrc"
mkdir -p "$work/home/.cargo"
printf '[registries.crates-io]\nprotocol = "sparse"\n' >"$work/home/.cargo/config.toml"
expect deny "S10 crates-io protocol setting keeps rule 4 on" \
  "$(payload Bash "$(cmd_in 'cargo add zzz-missing-crate')" "$repo")"
extra_env=(CARGO_REGISTRIES_CRATES_IO_PROTOCOL=sparse)
expect deny "S10 CARGO_REGISTRIES_CRATES_IO_* env keeps rule 4 on" \
  "$(payload Bash "$(cmd_in 'cargo add zzz-missing-crate')" "$repo")"
extra_env=()
printf '[registries.corp]\nindex = "sparse+https://cargo.example.invalid/"\n' >"$work/home/.cargo/config.toml"
expect allow "S10 custom cargo registry turns rule 4 off" \
  "$(payload Bash "$(cmd_in 'cargo add zzz-missing-crate')" "$repo")"
printf '[source.crates-io]\nreplace-with = "mirror"\n' >"$work/home/.cargo/config.toml"
expect allow "S10 cargo source replacement turns rule 4 off" \
  "$(payload Bash "$(cmd_in 'cargo add zzz-missing-crate')" "$repo")"
rm "$work/home/.cargo/config.toml"
printf '[[tool.uv.index]]\nname = "pypi"\nurl = "https://pypi.org/simple"\n' >"$repo/pyproject.toml"
expect deny "S10 PyPI declared as a uv index keeps rule 4 on" "$(pypi 'uv add zzz-missing-pkg')"
rm "$repo/pyproject.toml"
printf '[[source]]\nurl = "https://pypi.org/simple"\nverify_ssl = true\nname = "pypi"\n' >"$repo/Pipfile"
expect deny "S10 default Pipfile source keeps rule 4 on" "$(pypi 'pipenv install zzz-missing-pkg')"
printf '[[source]]\nurl = "https://example.invalid/simple"\nname = "corp"\n' >"$repo/Pipfile"
expect allow "S10 custom Pipfile source turns rule 4 off" "$(pypi 'pipenv install zzz-missing-pkg')"
rm "$repo/Pipfile"
printf '[pypi]\nurl = "https://example.invalid/simple"\n' >"$repo/pdm.toml"
expect allow "S10 PDM index setting turns rule 4 off" "$(pypi 'pdm add zzz-missing-pkg')"
rm "$repo/pdm.toml"
printf '[tool.uv]\nextra-index-url = ["https://example.invalid/simple"]\n' >"$repo/pyproject.toml"
expect allow "S10 uv extra-index-url key turns rule 4 off" "$(pypi 'uv add zzz-missing-pkg')"
printf '[project]\nname = "x"\n\n[project.urls]\nurl = "https://example.invalid/"\n' >"$repo/pyproject.toml"
expect deny "S10 a url outside an index table keeps rule 4 on" "$(pypi 'uv add zzz-missing-pkg')"
rm "$repo/pyproject.toml"
mkdir -p "$work/home/.config/pip"
printf '[global]\nindex-url = https://pypi.org/simple\n' >"$work/home/.config/pip/pip.conf"
expect deny "S10 default index-url in pip.conf keeps rule 4 on" "$(pypi 'pip install zzz-missing-pkg')"
printf '[global]\nextra-index-url = https://example.invalid/simple\n' >"$work/home/.config/pip/pip.conf"
expect allow "S10 extra index in pip.conf turns rule 4 off" "$(pypi 'pip install zzz-missing-pkg')"
rm "$work/home/.config/pip/pip.conf"
extra_env=(PIP_INDEX_URL=https://pypi.org/simple/)
expect deny "S10 PIP_INDEX_URL set to PyPI keeps rule 4 on" "$(pypi 'pip install zzz-missing-pkg')"
extra_env=(UV_DEFAULT_INDEX=https://example.invalid/simple)
expect allow "S10 UV_DEFAULT_INDEX turns rule 4 off" "$(pypi 'uv add zzz-missing-pkg')"
extra_env=()
extra_env=(GOPROXY=off)
expect allow "S10 GOPROXY=off turns rule 4 off for Go" "$(gomod 'go get example.com/zzz-missing-mod')"
extra_env=(GOPROXY=direct)
expect allow "S10 GOPROXY=direct turns rule 4 off for Go" "$(gomod 'go get example.com/zzz-missing-mod')"
extra_env=('GOPROXY=https://goproxy.example.invalid,direct')
expect allow "S10 another GOPROXY turns rule 4 off for Go" "$(gomod 'go get example.com/zzz-missing-mod')"
extra_env=('GOPROXY=https://proxy.golang.org,direct')
expect deny "S10 the default GOPROXY keeps rule 4 on" "$(gomod 'go get example.com/zzz-missing-mod')"
extra_env=('GONOPROXY=*.invalid,example.com/zzz-missing-mod')
expect allow "S10 GONOPROXY pattern list skips the module" "$(gomod 'go get example.com/zzz-missing-mod/sub')"
printf 'GOPROXY=https://goproxy.example.invalid\n' >"$work/goenv"
extra_env=(GOENV="$work/goenv")
expect allow "S10 GOPROXY set with go env -w turns rule 4 off" "$(gomod 'go get example.com/zzz-missing-mod')"
printf 'GONOSUMDB=example.com\n' >"$work/goenv"
expect allow "S10 GONOSUMDB from the GOENV file skips the module" "$(gomod 'go get example.com/zzz-missing-mod')"
extra_env=(GOENV="$work/goenv" GOPROXY=https://proxy.golang.org GONOSUMDB=other.invalid)
expect deny "S10 the environment overrides the GOENV file" "$(gomod 'go get example.com/zzz-missing-mod')"
extra_env=()
rm "$work/goenv"

manifest() { payload Write "$(jq -nc --arg p "$repo/$1" --arg c "$2" '{file_path: $p, content: $c}')" "$repo"; }
expect_warning yes "M5 hand-added missing crate warns" \
  "$(manifest Cargo.toml $'[dependencies]\nzzz-missing-ext = "1"\n')"
expect_warning no "M5 path dependency is not looked up" \
  "$(manifest Cargo.toml $'[dependencies]\nzzz-missing-int = { path = "../x" }\n')"
expect_warning no "M5 workspace dependency is not looked up" \
  "$(manifest Cargo.toml $'[dependencies]\nzzz-missing-ws = { workspace = true }\n')"
expect_warning no "M5 container keys are not looked up" \
  "$(manifest package.json $'{\n"devDependencies": {\n"scripts": {\n}}')"
expect_warning no "S10 scoped names in manifest edits are not looked up" \
  "$(manifest package.json '{"@corp/zzz-missing": "1.0.0"}')"
expect_warning no "M5 names with .. are rejected" \
  "$(manifest package.json '{"../../zzz-missing": "1.0.0"}')"
expect_warning yes "M5 hand-added missing PyPI requirement warns" \
  "$(manifest pyproject.toml $'[project]\ndependencies = [\n  "httpx>=0.27",\n  "zzz-missing-ext[extra]",\n]\n')"
expect_warning no "M5 bare quoted names in pyproject.toml are not looked up" \
  "$(manifest pyproject.toml $'keywords = ["zzz-missing-kw"]\n[tool.ruff.lint]\nselect = [\n  "zzz-missing-rule",\n]\n')"
expect_warning no "M5 tool settings in pyproject.toml are not dependencies" \
  "$(manifest pyproject.toml $'[project]\nrequires-python = ">=3.12"\n[tool.mypy]\nzzz-missing-key = "1.0"\n')"
expect_warning yes "M5 missing requirements-file line warns" \
  "$(manifest requirements-dev.txt $'pytest==9.2.0\nzzz-missing-req\n')"
expect_warning no "M5 requirements options, paths, and comments are not looked up" \
  "$(manifest requirements.txt $'-r zzz-missing.txt\n-e ./zzz-missing\n./zzz-missing\n# zzz-missing\n')"
expect_warning no "M5 requirements file with its own index is not looked up" \
  "$(manifest requirements.txt $'--extra-index-url https://example.invalid/simple\nzzz-missing-req==1.0\n')"
expect_warning yes "M5 hand-added missing go.mod require warns" \
  "$(manifest go.mod $'module example.com/app\n\ngo 1.25\n\nrequire (\n\tgolang.org/x/mod v0.44.0\n\texample.com/zzz-missing-mod v1.0.0 // indirect\n)\n')"
expect_warning yes "M5 single-line go.mod require warns" \
  "$(manifest go.mod $'module example.com/app\n\nrequire example.com/zzz-missing-mod v1.0.0\n')"
expect_warning yes "M5 go.mod tool block line warns" \
  "$(manifest go.mod $'module example.com/app\n\ntool (\n\texample.com/zzz-missing-mod/cmd/x\n)\n')"
expect_warning yes "M5 single-line go.mod tool warns" \
  "$(manifest go.mod $'module example.com/app\n\ntool example.com/zzz-missing-mod/cmd/x\n')"
expect_warning no "M5 go.mod module, replace, exclude, and retract lines are not looked up" \
  "$(manifest go.mod $'module example.com/zzz-missing-app\n\ngo 1.25\n\ntoolchain go1.25.1\n\nreplace example.com/zzz-missing-a v1.0.0 => ../a\n\nexclude (\n\texample.com/zzz-missing-b v1.0.0\n)\n\nexclude example.com/zzz-missing-c v1.0.0\n\nretract v1.0.0\n')"
extra_env=(GOPRIVATE=example.com)
expect_warning no "M5 go.mod require of a GOPRIVATE module is not looked up" \
  "$(manifest go.mod $'module example.com/app\n\nrequire example.com/zzz-missing-mod v1.0.0\n')"
extra_env=()
expect_warning yes "M5 lakefile.toml Reservoir require of a missing package warns" \
  "$(manifest lakefile.toml $'name = "app"\n\n[[require]]\nname = "zzz-missing-lean"\nscope = "zzz-owner"\nrev = "v4.37.1"\n')" "zzz-owner/zzz-missing-lean"
expect_warning yes "M5 lakefile.toml edit inside a require block warns" \
  "$(payload Edit "$(jq -nc --arg p "$repo/lakefile.toml" '{file_path: $p, old_string: "rev = \"v1\"", new_string: "name = \"zzz-missing-lean\"\nscope = \"zzz-owner\"\nrev = \"v1\""}')" "$repo")"
expect_warning no "M5 lakefile.toml package name, path, git, and unscoped requires are not looked up" \
  "$(manifest lakefile.toml $'name = "zzz-missing-app"\n\n[[require]]\nname = "zzz-missing-a"\npath = "../a"\n\n[[require]]\nname = "zzz-missing-b"\nscope = "zzz-owner"\ngit = "https://example.invalid/b"\n\n[[require]]\nname = "zzz-missing-c"\n\n[[lean_lib]]\nname = "zzz-missing-lib"\n')"
expect_warning yes "M5 lakefile.lean scoped require warns" \
  "$(manifest lakefile.lean $'import Lake\nopen Lake DSL\n\nrequire "zzz-owner" / "zzz-missing-lean" @ git "v4.37.1"\n\npackage app\n')"
expect_warning no "M5 lakefile.lean require from git, unscoped, or commented out is not looked up" \
  "$(manifest lakefile.lean $'import Lake\nopen Lake DSL\n-- require "zzz-owner" / "zzz-missing-x"\nrequire "zzz-owner" / "zzz-missing-y"\n  @ git "main"\n  from git "https://example.invalid/y"\nrequire zzz-missing-z from git "https://example.invalid/z"\n\npackage app\n')"
extra_env=(RESERVOIR_API_URL=https://reservoir.example.invalid/api/v1)
expect_warning no "M5 lakefile with a custom Reservoir API is not looked up" \
  "$(manifest lakefile.toml $'[[require]]\nname = "zzz-missing-lean"\nscope = "zzz-owner"\n')"
extra_env=()

exit "$status"
