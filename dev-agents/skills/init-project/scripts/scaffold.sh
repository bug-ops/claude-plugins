#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks in single quotes are Markdown, not expansions
# Scaffold project infrastructure for the dev-agents plugin.
# Detects Rust, TypeScript, Python, Go, Luau/Lua, and Lean stacks, creates .local/ directories, knowledge base files,
# .gitignore entries, and a project verify skill.
# Usage: scaffold.sh [--force] [--formal]
#   --force regenerates the verify skill; knowledge-base files under .local/testing/ are never overwritten.
#   --formal is handled by scaffold-formal.sh and ignored here.
set -euo pipefail

FORCE=false
for arg in "$@"; do
  [[ $arg == --force ]] && FORCE=true
done

# --- Helpers ---

in_dir() { if [[ "$1" == "." ]]; then printf '%s' "$2"; else printf '%s/%s' "$1" "$2"; fi; }
cd_prefix() { if [[ "$1" != "." ]]; then printf 'cd %s && ' "$1"; fi; }
root_suffix() { if [[ "$1" != "." ]]; then printf ' (`%s/`)' "$1"; fi; }
dir_label() { basename "$(cd "$(in_dir "$1" "$2")" && pwd)"; }
json_flat() { tr '\n\r\t' '   ' < "$1"; }

json_name() {
  awk 'match($0, /"name"[[:space:]]*:[[:space:]]*"[^"]*"/) {
    s = substr($0, RSTART, RLENGTH); sub(/^"name"[[:space:]]*:[[:space:]]*"/, "", s); sub(/"$/, "", s); print s; exit
  }' "$1"
}

cargo_pkg_name() {
  awk '/^\[/ { p = ($0 ~ /^\[package\][[:space:]]*$/) }
    p && /^name[[:space:]]*=/ { sub(/^name[[:space:]]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print; exit }' "$1"
}

cargo_bin_names() {
  awk '/^\[/ { b = ($0 ~ /^\[\[bin\]\]/) }
    b && /^name[[:space:]]*=/ { sub(/^name[[:space:]]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print }' "$1"
}

# Prints directories under $1 matching glob $2 (`**` is treated as `*`).
expand_dirs() {
  local root=$1 pat=${2%/}
  pat=${pat//\*\*/*}
  (
    cd "$root" || exit 0
    for d in $pat; do
      if [[ -d "$d" ]]; then printf '%s\n' "${d#./}"; fi
    done
  )
}

split_words() { set -f; for w in $1; do printf '%s\n' "$w"; done; }

# First `name = "..."` in the [package] table of a Wally or pesde manifest.
toml_pkg_name() {
  awk '/^\[/ { p = ($0 ~ /^\[package\][[:space:]]*$/) }
    p && /^name[[:space:]]*=/ { sub(/^name[[:space:]]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print; exit }' "$1"
}

rockspec_name() { awk -F'"' '/^package[[:space:]]*=/ { print $2; exit }' "$1"; }

# Prints the first file in $1 matching glob $2, or nothing.
first_match() { local f; for f in "$1"/$2; do if [[ -f "$f" ]]; then printf '%s\n' "$f"; return 0; fi; done; return 0; }

# Python file-existence markers (the list lives in stack/SKILL.md).
python_marker() {
  local d=$1
  [[ -f "$d/pyproject.toml" || -f "$d/setup.py" || -f "$d/setup.cfg" || -f "$d/requirements.txt" || -f "$d/Pipfile" ]]
}

toml_has_table() { [[ -f "$1" ]] && grep -Eq "^\[$2(\]|\.)" "$1"; }

# `name` of the [project] (or legacy [tool.poetry]) table.
py_project_name() {
  awk -v q="'" '/^\[/ { p = ($0 ~ /^\[(project|tool\.poetry)\][[:space:]]*$/) }
    p && /^name[[:space:]]*=/ {
      v = $0; sub(/^name[[:space:]]*=[[:space:]]*/, "", v); sub(/[[:space:]]*#.*$/, "", v)
      gsub(/"/, "", v); gsub(q, "", v); gsub(/[[:space:]]/, "", v); print v; exit
    }' "$1"
}

# Member globs of [tool.uv.workspace], one per line.
py_workspace_members() {
  awk '/^\[/ { w = ($0 ~ /^\[tool\.uv\.workspace\][[:space:]]*$/); f = 0 }
    w && /^members[[:space:]]*=/ { f = 1 }
    f { print }
    f && /\]/ { exit }' "$1" \
    | sed 's/#.*//' | tr '\n' ' ' | sed 's/^[^[]*\[//; s/\].*$//' | tr ',' ' ' | tr -d "\"'"
}

# Console script names of [project.scripts] (or legacy [tool.poetry.scripts]).
py_scripts() {
  awk '/^\[/ { s = ($0 ~ /^\[(project\.scripts|tool\.poetry\.scripts)\][[:space:]]*$/); next }
    s && /^[[:space:]]*[A-Za-z0-9_."-]+[[:space:]]*=/ {
      n = $0; sub(/[[:space:]]*=.*$/, "", n); gsub(/[[:space:]"]/, "", n); print n
    }' "$1"
}

go_marker() { [[ -f "$1/go.mod" || -f "$1/go.work" ]]; }

# Last element of the `module` path, skipping a `/vN` major-version suffix.
go_module_name() {
  awk '/^module[[:space:]]/ {
      v = $2; gsub(/"/, "", v); sub(/\/v[0-9]+$/, "", v); sub(/.*\//, "", v); print v; exit
    }' "$1"
}

# Directories of the `use` directives of a go.work (block and single-line form), one per line.
go_work_uses() {
  awk '{ sub(/\/\/.*$/, "") }
    /^[[:space:]]*use[[:space:]]*\(/ { b = 1; next }
    b && /^[[:space:]]*\)/ { b = 0; next }
    b && NF { v = $1; gsub(/"/, "", v); print v; next }
    /^[[:space:]]*use[[:space:]]+[^(]/ { v = $2; gsub(/"/, "", v); print v }' "$1" \
    | sed 's|^\./||; s|/$||; s|^$|.|'
}

# Whether a .go file in directory $1 declares `package main`.
go_has_main() {
  local f
  for f in "$1"/*.go; do
    if [[ -f "$f" && "$f" != *_test.go ]] && grep -Eq '^package[[:space:]]+main([[:space:]]|$)' "$f"; then return 0; fi
  done
  return 1
}

lean_marker() { [[ -f "$1/lakefile.toml" || -f "$1/lakefile.lean" || -f "$1/lean-toolchain" ]]; }

# A Lake package one level down; a directory with trace.yaml is the lean-verify package (init-project --formal).
lean_sub_marker() { [[ ( -f "$1/lakefile.toml" || -f "$1/lakefile.lean" ) && ! -f "$1/trace.yaml" ]]; }

# Package name: top-level `name` of lakefile.toml, else the `package` declaration of lakefile.lean.
lean_pkg_name() {
  local toml lean
  toml=$(in_dir "$1" lakefile.toml)
  lean=$(in_dir "$1" lakefile.lean)
  if [[ -f "$toml" ]]; then
    awk '/^\[/ { exit } /^name[[:space:]]*=/ { sub(/^name[[:space:]]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print; exit }' "$toml"
  elif [[ -f "$lean" ]]; then
    awk '/^[[:space:]]*--/ { next } { for (i = 1; i < NF; i++) if ($i == "package") { v = $(i + 1); gsub(/[«»"]/, "", v); print v; exit } }' "$lean"
  fi
}

# Names of the `lean_exe` targets, one per line.
lean_exe_names() {
  local toml lean
  toml=$(in_dir "$1" lakefile.toml)
  lean=$(in_dir "$1" lakefile.lean)
  if [[ -f "$toml" ]]; then
    awk '/^\[/ { e = ($0 ~ /^\[\[lean_exe\]\]/) }
      e && /^name[[:space:]]*=/ { sub(/^name[[:space:]]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print }' "$toml"
  elif [[ -f "$lean" ]]; then
    awk '/^[[:space:]]*--/ { next } { for (i = 1; i < NF; i++) if ($i == "lean_exe") { v = $(i + 1); gsub(/[«»"]/, "", v); print v } }' "$lean"
  fi
}

# Whether the package configuration (or its manifest) names Mathlib.
lean_mathlib() {
  local f
  for f in lakefile.toml lakefile.lean lake-manifest.json; do
    f=$(in_dir "$1" "$f")
    if [[ -f "$f" ]] && grep -Eq '"mathlib"|require[[:space:]]+mathlib([[:space:]]|$)' "$f"; then return 0; fi
  done
  return 1
}

# Whether the package configuration sets option $2 (testDriver, lintDriver, builtinLint) or tags a driver.
lean_config_has() {
  local f
  for f in lakefile.toml lakefile.lean; do
    f=$(in_dir "$1" "$f")
    if [[ -f "$f" ]] && grep -Eq "$2" "$f"; then return 0; fi
  done
  return 1
}

luau_marker() {
  local d=$1
  [[ -f "$d/default.project.json" || -f "$d/wally.toml" || -f "$d/pesde.toml" || -f "$d/.luaurc" \
    || -f "$d/.luarc.json" || -f "$d/selene.toml" || -f "$d/stylua.toml" || -n "$(first_match "$d" '*.rockspec')" ]]
}

# --- Stack detection (root first, then one level down) ---

RUST_ROOTS=()
TS_ROOTS=()
PY_ROOTS=()
GO_ROOTS=()
LUAU_ROOTS=()
LEAN_ROOTS=()

if [[ -f Cargo.toml ]]; then
  RUST_ROOTS+=(.)
else
  for f in */Cargo.toml; do
    if [[ -f "$f" ]]; then RUST_ROOTS+=("${f%/Cargo.toml}"); fi
  done
fi

if [[ -f package.json || -f tsconfig.json ]]; then
  TS_ROOTS+=(.)
else
  for d in */ packages/*/; do
    d=${d%/}
    case "$d" in node_modules|target|dist|build|packages) continue ;; esac
    if [[ -f "$d/package.json" || -f "$d/tsconfig.json" ]]; then TS_ROOTS+=("$d"); fi
  done
fi

if python_marker .; then
  PY_ROOTS+=(.)
else
  for f in */pyproject.toml; do
    if [[ -f "$f" ]]; then PY_ROOTS+=("${f%/pyproject.toml}"); fi
  done
fi

if go_marker .; then
  GO_ROOTS+=(.)
else
  for f in */go.mod; do
    if [[ -f "$f" ]]; then GO_ROOTS+=("${f%/go.mod}"); fi
  done
fi

if luau_marker .; then
  LUAU_ROOTS+=(.)
else
  for d in */; do
    d=${d%/}
    case "$d" in node_modules|target|dist|build|Packages|DevPackages|ServerPackages|roblox_packages|lua_modules) continue ;; esac
    if luau_marker "$d"; then LUAU_ROOTS+=("$d"); fi
  done
fi

if lean_marker .; then
  LEAN_ROOTS+=(.)
else
  for d in */; do
    d=${d%/}
    if lean_sub_marker "$d"; then LEAN_ROOTS+=("$d"); fi
  done
fi

STACKS=""
[[ ${#RUST_ROOTS[@]} -gt 0 ]] && STACKS="rust"
[[ ${#TS_ROOTS[@]} -gt 0 ]] && STACKS="${STACKS:+$STACKS }typescript"
[[ ${#PY_ROOTS[@]} -gt 0 ]] && STACKS="${STACKS:+$STACKS }python"
[[ ${#GO_ROOTS[@]} -gt 0 ]] && STACKS="${STACKS:+$STACKS }go"
[[ ${#LUAU_ROOTS[@]} -gt 0 ]] && STACKS="${STACKS:+$STACKS }luau"
[[ ${#LEAN_ROOTS[@]} -gt 0 ]] && STACKS="${STACKS:+$STACKS }lean"

if [[ -z "$STACKS" ]]; then
  echo "ERROR: no Cargo.toml, package.json, tsconfig.json, Python marker (pyproject.toml, setup.py, setup.cfg, requirements.txt, Pipfile), go.mod, go.work, Luau/Lua marker (default.project.json, wally.toml, pesde.toml, .luaurc, .luarc.json, *.rockspec), or Lean marker (lakefile.toml, lakefile.lean, lean-toolchain) found at the repository root or one level down. Run from the repository root."
  exit 1
fi

if [[ "$FORCE" == true ]]; then
  echo "INFO: --force regenerates .claude/skills/verify/SKILL.md; knowledge-base files are kept."
elif [[ -d ".local" ]]; then
  echo "INFO: .local/ already exists; creating only what is missing."
fi

POLYGLOT=false
[[ "$STACKS" == *" "* ]] && POLYGLOT=true

# --- Unit enumeration (parallel arrays: root, dir relative to root, name) ---

RS_ROOT=(); RS_DIR=(); RS_NAME=()
TS_ROOT=(); TS_DIR=(); TS_NAME=()
PY_ROOT=(); PY_DIR=(); PY_NAME=()
GO_ROOT=(); GO_DIR=(); GO_NAME=()
LU_ROOT=(); LU_NAME=()
LN_ROOT=(); LN_NAME=()

add_rust_unit() {
  local name
  name=$(cargo_pkg_name "$3")
  RS_ROOT+=("$1"); RS_DIR+=("$2"); RS_NAME+=("${name:-$(dir_label "$1" "$2")}")
}

add_ts_unit() {
  local name=""
  if [[ -n "$3" ]]; then name=$(json_name "$3"); fi
  TS_ROOT+=("$1"); TS_DIR+=("$2"); TS_NAME+=("${name:-$(dir_label "$1" "$2")}")
}

collect_rust() {
  local root=$1 manifest members pat d
  manifest=$(in_dir "$root" Cargo.toml)
  if grep -q '^\[package\]' "$manifest"; then add_rust_unit "$root" . "$manifest"; fi
  if grep -q '^\[workspace\]' "$manifest"; then
    members=$(awk '/^members[[:space:]]*=/{f=1} f{print} f&&/\]/{exit}' "$manifest" \
      | sed 's/#.*//' | tr '\n' ' ' | sed 's/^[^[]*\[//; s/\].*$//' | tr ',' ' ' | tr -d "\"'")
    while IFS= read -r pat; do
      [[ -z "$pat" ]] && continue
      while IFS= read -r d; do
        if [[ -f "$(in_dir "$root" "$d")/Cargo.toml" ]]; then
          add_rust_unit "$root" "$d" "$(in_dir "$root" "$d")/Cargo.toml"
        fi
      done < <(expand_dirs "$root" "$pat")
    done < <(split_words "$members")
  fi
  return 0
}

ts_workspace_patterns() {
  local yaml pkg flat ws
  yaml=$(in_dir "$1" pnpm-workspace.yaml)
  pkg=$(in_dir "$1" package.json)
  if [[ -f "$yaml" ]]; then
    awk -v q="'" '
      function clean(v) { gsub(/"/, "", v); gsub(q, "", v); gsub(/^[[:space:]]+|[[:space:]]+$/, "", v); return v }
      /^packages:/ {
        inpk = 1
        if (match($0, /\[.*\]/)) {
          n = split(substr($0, RSTART + 1, RLENGTH - 2), a, ",")
          for (i = 1; i <= n; i++) { v = clean(a[i]); if (v != "") print v }
          inpk = 0
        }
        next
      }
      inpk && /^[^[:space:]#-]/ { inpk = 0 }
      inpk && /^[[:space:]]*-/ { v = $0; sub(/^[[:space:]]*-[[:space:]]*/, "", v); sub(/[[:space:]]+#.*$/, "", v); v = clean(v); if (v != "") print v }
    ' "$yaml"
    return 0
  fi
  [[ -f "$pkg" ]] || return 0
  flat=$(json_flat "$pkg")
  ws=$(printf '%s\n' "$flat" | sed -nE 's/.*"workspaces"[[:space:]]*:[[:space:]]*\[([^]]*)\].*/\1/p')
  if [[ -z "$ws" ]]; then
    ws=$(printf '%s\n' "$flat" | sed -nE 's/.*"workspaces"[[:space:]]*:[[:space:]]*\{[^}]*"packages"[[:space:]]*:[[:space:]]*\[([^]]*)\].*/\1/p')
  fi
  printf '%s\n' "$ws" | grep -o '"[^"]*"' | tr -d '"' || true
}

collect_ts() {
  local root=$1 pat d pkg found=false
  while IFS= read -r pat; do
    case "$pat" in ''|'!'*) continue ;; esac
    while IFS= read -r d; do
      pkg="$(in_dir "$root" "$d")/package.json"
      if [[ -f "$pkg" ]]; then add_ts_unit "$root" "$d" "$pkg"; found=true; fi
    done < <(expand_dirs "$root" "$pat")
  done < <(ts_workspace_patterns "$root")
  if [[ "$found" == false ]]; then
    pkg=$(in_dir "$root" package.json)
    if [[ -f "$pkg" ]]; then add_ts_unit "$root" . "$pkg"; else add_ts_unit "$root" . ""; fi
  fi
}

add_py_unit() {
  local name=""
  if [[ -n "$3" ]]; then name=$(py_project_name "$3"); fi
  PY_ROOT+=("$1"); PY_DIR+=("$2"); PY_NAME+=("${name:-$(dir_label "$1" "$2")}")
}

# Units: the root distribution ([project] or legacy [tool.poetry]) plus every uv workspace member.
collect_python() {
  local root=$1 manifest pat d found=false
  manifest=$(in_dir "$root" pyproject.toml)
  if [[ -f "$manifest" ]]; then
    if toml_has_table "$manifest" 'project' || toml_has_table "$manifest" 'tool\.poetry'; then
      add_py_unit "$root" . "$manifest"; found=true
    fi
    while IFS= read -r pat; do
      [[ -z "$pat" ]] && continue
      while IFS= read -r d; do
        if [[ -f "$(in_dir "$root" "$d")/pyproject.toml" ]]; then
          add_py_unit "$root" "$d" "$(in_dir "$root" "$d")/pyproject.toml"; found=true
        fi
      done < <(expand_dirs "$root" "$pat")
    done < <(split_words "$(py_workspace_members "$manifest")")
  fi
  if [[ "$found" == false ]]; then add_py_unit "$root" . ""; fi
  return 0
}

add_go_unit() {
  local name=""
  if [[ -f "$(in_dir "$1" "$2")/go.mod" ]]; then name=$(go_module_name "$(in_dir "$1" "$2")/go.mod"); fi
  GO_ROOT+=("$1"); GO_DIR+=("$2"); GO_NAME+=("${name:-$(dir_label "$1" "$2")}")
}

# Units: every go.work `use` directory that holds a go.mod, else the root module.
collect_go() {
  local root=$1 work d found=false
  work=$(in_dir "$root" go.work)
  if [[ -f "$work" ]]; then
    while IFS= read -r d; do
      if [[ -n "$d" && -f "$(in_dir "$root" "$d")/go.mod" ]]; then add_go_unit "$root" "$d"; found=true; fi
    done < <(go_work_uses "$work")
  fi
  if [[ "$found" == false ]]; then add_go_unit "$root" .; fi
  return 0
}

# One unit per Luau/Lua root: Wally/pesde package name, rockspec package, Rojo project name, or the directory.
collect_luau() {
  local root=$1 name="" f
  for f in wally.toml pesde.toml; do
    if [[ -z "$name" && -f "$(in_dir "$root" "$f")" ]]; then name=$(toml_pkg_name "$(in_dir "$root" "$f")"); fi
  done
  f=$(first_match "$root" '*.rockspec')
  if [[ -z "$name" && -n "$f" ]]; then name=$(rockspec_name "$f"); fi
  if [[ -z "$name" && -f "$(in_dir "$root" default.project.json)" ]]; then name=$(json_name "$(in_dir "$root" default.project.json)"); fi
  LU_ROOT+=("$root"); LU_NAME+=("${name:-$(dir_label "$root" .)}")
}

for r in ${RUST_ROOTS[@]+"${RUST_ROOTS[@]}"}; do collect_rust "$r"; done
for r in ${TS_ROOTS[@]+"${TS_ROOTS[@]}"}; do collect_ts "$r"; done
for r in ${PY_ROOTS[@]+"${PY_ROOTS[@]}"}; do collect_python "$r"; done
for r in ${GO_ROOTS[@]+"${GO_ROOTS[@]}"}; do collect_go "$r"; done
for r in ${LUAU_ROOTS[@]+"${LUAU_ROOTS[@]}"}; do collect_luau "$r"; done
for r in ${LEAN_ROOTS[@]+"${LEAN_ROOTS[@]}"}; do
  n=$(lean_pkg_name "$r")
  LN_ROOT+=("$r"); LN_NAME+=("${n:-$(dir_label "$r" .)}")
done

echo "Detected stacks: $STACKS"
[[ ${#RS_NAME[@]} -gt 0 ]] && echo "Rust units: ${RS_NAME[*]}"
[[ ${#TS_NAME[@]} -gt 0 ]] && echo "TypeScript units: ${TS_NAME[*]}"
[[ ${#PY_NAME[@]} -gt 0 ]] && echo "Python units: ${PY_NAME[*]}"
[[ ${#GO_NAME[@]} -gt 0 ]] && echo "Go units: ${GO_NAME[*]}"
[[ ${#LU_NAME[@]} -gt 0 ]] && echo "Luau/Lua units: ${LU_NAME[*]}"
[[ ${#LN_NAME[@]} -gt 0 ]] && echo "Lean units: ${LN_NAME[*]}"

# --- Create directories ---

dirs=(
  # Agent communication (agent-handoff)
  .local/handoff
  # Testing infrastructure (live-tester, continuous-improvement)
  .local/testing/debug
  .local/testing/data
  .local/testing/journal
  .local/testing/playbooks
  .local/testing/scripts
  .local/testing/sessions
)

for d in "${dirs[@]}"; do
  mkdir -p "$d"
done
echo "Directories created."

# Knowledge-base files accumulate history: never overwritten, even with --force.
write_if_missing() {
  local path="$1"
  if [[ -f "$path" ]]; then
    echo "SKIP: $path (exists)"
    cat > /dev/null
    return 0
  fi
  cat > "$path"
  echo "CREATED: $path"
}

# --- coverage-status.md (one section per unit) ---

coverage_section() {
  cat <<SECTION

## $1

| Component | Status | Last session | Version | Issues | Result |
|---|---|---|---|---|---|

---
SECTION
}

{
cat <<'HEADER'
# Component Coverage Status

**Permanent artifact. Never delete or archive.**
Last updated: (not yet started)

Status legend:
- **Tested** — all primary scenarios verified live; no known gaps
- **Partial** — at least one happy-path verified; edge cases remain
- **Untested** — never live-tested, or reset after significant code change
- **Blocked** — cannot test due to missing dependency, infra, or API key

---
HEADER

i=0
while [[ $i -lt ${#RS_NAME[@]} ]]; do
  if [[ "$POLYGLOT" == true ]]; then coverage_section "${RS_NAME[$i]} (rust)"; else coverage_section "${RS_NAME[$i]}"; fi
  i=$((i + 1))
done
i=0
while [[ $i -lt ${#TS_NAME[@]} ]]; do
  if [[ "$POLYGLOT" == true ]]; then coverage_section "${TS_NAME[$i]} (typescript)"; else coverage_section "${TS_NAME[$i]}"; fi
  i=$((i + 1))
done
i=0
while [[ $i -lt ${#PY_NAME[@]} ]]; do
  if [[ "$POLYGLOT" == true ]]; then coverage_section "${PY_NAME[$i]} (python)"; else coverage_section "${PY_NAME[$i]}"; fi
  i=$((i + 1))
done
i=0
while [[ $i -lt ${#GO_NAME[@]} ]]; do
  if [[ "$POLYGLOT" == true ]]; then coverage_section "${GO_NAME[$i]} (go)"; else coverage_section "${GO_NAME[$i]}"; fi
  i=$((i + 1))
done
i=0
while [[ $i -lt ${#LU_NAME[@]} ]]; do
  if [[ "$POLYGLOT" == true ]]; then coverage_section "${LU_NAME[$i]} (luau)"; else coverage_section "${LU_NAME[$i]}"; fi
  i=$((i + 1))
done
i=0
while [[ $i -lt ${#LN_NAME[@]} ]]; do
  if [[ "$POLYGLOT" == true ]]; then coverage_section "${LN_NAME[$i]} (lean)"; else coverage_section "${LN_NAME[$i]}"; fi
  i=$((i + 1))
done
} | write_if_missing ".local/testing/coverage-status.md"

# --- process-notes.md ---

write_if_missing ".local/testing/process-notes.md" <<'EOF'
# Testing Process Notes

Evolving log of testing methodology: what works, what doesn't, ideas to try.

## Effective Techniques

(None yet — populate after first CI cycle)

## Failed / Low-Value Approaches

(None yet — document approaches that didn't work so they aren't repeated)
EOF

# --- regressions.md ---

write_if_missing ".local/testing/regressions.md" <<'EOF'
# Regression Scenarios

Minimal reproduction prompts for previously found bugs.
Re-run after every significant change to catch regressions.

## How to use

1. Start the project with test configuration
2. Run each scenario below in order
3. Compare actual behavior with expected
4. If regression detected — create issue, link back to original bug

## Catalog

<!-- Template:
### [REG-NNN] Title (original issue #NNN)
**Prompt**: `exact prompt or command`
**Steps**: Additional setup/context if needed
**Expected**: Correct behavior description
**Last verified**: YYYY-MM-DD, vX.Y.Z
**Status**: Pass / Fail / Skipped
-->
EOF

# --- playbooks/competitive-parity.md ---

write_if_missing ".local/testing/playbooks/competitive-parity.md" <<'EOF'
# Competitive Parity Monitoring

Living document tracking feature and protocol parity against reference projects.
Update after every parity scan.

---

## Reference Projects — Last Checked

| Project | Stack | Key features to watch | Last checked | Version |
|---|---|---|---|---|

---

## Known Gaps

| Feature | Project(s) with it | Research backing | Status | Issue | Priority |
|---|---|---|---|---|---|
EOF

# --- .gitignore ---

if [[ -f ".gitignore" ]]; then
  if ! grep -q '\.local/' .gitignore 2>/dev/null; then
    printf '\n# Working directory (agent handoffs, specs, testing)\n.local/\n' >> .gitignore
    echo "UPDATED: .gitignore (added .local/)"
  else
    echo "SKIP: .gitignore (already has .local/)"
  fi
else
  printf '# Working directory (agent handoffs, specs, testing)\n.local/\n' > .gitignore
  echo "CREATED: .gitignore"
fi

if ! grep -q 'agent-memory-local' .gitignore 2>/dev/null; then
  printf '\n# Local agent memory (dev-agents analysts, memory: local)\n.claude/agent-memory-local/\n' >> .gitignore
  echo "UPDATED: .gitignore (added .claude/agent-memory-local/)"
fi

# --- .claude/rules directory ---

mkdir -p .claude/rules
echo "Ensured .claude/rules/ exists."

# --- Verify skill: Rust section ---

verify_rust() {
  local root=$1 cdp i udir manifest f b bins="" seen=" "
  cdp=$(cd_prefix "$root")
  i=0
  while [[ $i -lt ${#RS_NAME[@]} ]]; do
    if [[ "${RS_ROOT[$i]}" == "$root" ]]; then
      udir=$(in_dir "$root" "${RS_DIR[$i]}")
      manifest="$udir/Cargo.toml"
      if [[ -f "$udir/src/main.rs" ]]; then bins="$bins${RS_NAME[$i]}"$'\n'; fi
      for f in "$udir"/src/bin/*.rs "$udir"/src/bin/*/main.rs; do
        if [[ -f "$f" ]]; then
          f=${f%/main.rs}; f=${f%.rs}; bins="$bins$(basename "$f")"$'\n'
        fi
      done
      bins="$bins$(cargo_bin_names "$manifest")"$'\n'
    fi
    i=$((i + 1))
  done

  printf '## Rust%s\n\n' "$(root_suffix "$root")"
  cat <<EOF
### Build

\`\`\`bash
${cdp}cargo build --workspace --all-features
\`\`\`

### Lint

\`\`\`bash
${cdp}cargo clippy --workspace --all-targets --all-features -- -D warnings
\`\`\`

### Test

\`\`\`bash
${cdp}cargo nextest run --workspace --all-features || cargo test --workspace --all-features
\`\`\`

### Run

EOF
  local count=0
  while IFS= read -r b; do
    [[ -z "$b" || "$seen" == *" $b "* ]] && continue
    seen="$seen$b "
    count=$((count + 1))
    cat <<EOF
\`\`\`bash
${cdp}cargo run --bin ${b} -- --help   # replace --help with the flow under verification
\`\`\`

EOF
  done <<< "$bins"
  if [[ $count -eq 0 ]]; then
    printf 'No binary targets detected. Verify through the test suite and doc-tests (`cargo test --doc`), or add the run command for your integration entry point here.\n\n'
  fi
}

# --- Verify skill: TypeScript section ---

ts_pm() {
  local root=$1 pkg pm=""
  pkg=$(in_dir "$root" package.json)
  if [[ -f "$pkg" ]]; then
    pm=$(awk 'match($0, /"packageManager"[[:space:]]*:[[:space:]]*"[a-z]+/) { s = substr($0, RSTART, RLENGTH); sub(/.*"/, "", s); print s; exit }' "$pkg")
  fi
  if [[ -z "$pm" ]]; then
    if [[ -f "$(in_dir "$root" pnpm-lock.yaml)" || -f "$(in_dir "$root" pnpm-workspace.yaml)" ]]; then pm=pnpm
    elif [[ -f "$(in_dir "$root" yarn.lock)" ]]; then pm=yarn
    elif [[ -f "$(in_dir "$root" bun.lock)" || -f "$(in_dir "$root" bun.lockb)" ]]; then pm=bun
    else pm=npm
    fi
  fi
  if [[ "$pm" == yarn && -f "$(in_dir "$root" .yarnrc.yml)" ]]; then pm=yarn-berry; fi
  printf '%s\n' "$pm"
}

ts_mode() {
  local root=$1 pkg i
  pkg=$(in_dir "$root" package.json)
  if [[ -f "$(in_dir "$root" tsconfig.json)" ]]; then echo typescript; return 0; fi
  if [[ -f "$pkg" ]] && grep -q '"typescript"[[:space:]]*:' "$pkg"; then echo typescript; return 0; fi
  i=0
  while [[ $i -lt ${#TS_NAME[@]} ]]; do
    if [[ "${TS_ROOT[$i]}" == "$root" && -f "$(in_dir "$root" "${TS_DIR[$i]}")/tsconfig.json" ]]; then
      echo typescript; return 0
    fi
    i=$((i + 1))
  done
  echo javascript
}

has_script() {
  local scripts re="\"$2\"[[:space:]]*:"
  [[ -f "$1" ]] || return 1
  scripts=$(json_flat "$1" | sed -nE 's/.*"scripts"[[:space:]]*:[[:space:]]*\{([^}]*)\}.*/\1/p')
  [[ $scripts =~ $re ]]
}

ts_bins() {
  local flat single
  flat=$(json_flat "$1")
  single=$(printf '%s\n' "$flat" | sed -nE 's/.*"bin"[[:space:]]*:[[:space:]]*"([^"]*)".*/\1/p')
  if [[ -n "$single" ]]; then printf '%s\n' "$single"; return 0; fi
  printf '%s\n' "$flat" | sed -nE 's/.*"bin"[[:space:]]*:[[:space:]]*\{([^}]*)\}.*/\1/p' \
    | grep -o ':[[:space:]]*"[^"]*"' | sed -E 's/^:[[:space:]]*"//; s/"$//' || true
}

pm_install() {
  case "$1" in
    npm) if [[ -f "$(in_dir "$2" package-lock.json)" ]]; then echo "npm ci"; else echo "npm install"; fi ;;
    pnpm) echo "pnpm install --frozen-lockfile" ;;
    yarn) echo "yarn install --frozen-lockfile" ;;
    yarn-berry) echo "yarn install --immutable" ;;
    bun) echo "bun install --frozen-lockfile" ;;
  esac
}

pm_run() { case "$1" in yarn|yarn-berry) echo "yarn run $2" ;; *) echo "$1 run $2" ;; esac; }

pm_exec() {
  case "$1" in
    npm) echo "npx" ;;
    pnpm) echo "pnpm exec" ;;
    yarn|yarn-berry) echo "yarn" ;;
    bun) echo "bunx" ;;
  esac
}

pm_recursive() {
  case "$1" in
    npm) echo "npm run $2 --workspaces --if-present" ;;
    pnpm) echo "pnpm -r run $2" ;;
    yarn) echo "yarn workspaces run $2" ;;
    yarn-berry) echo "yarn workspaces foreach --all run $2" ;;
    bun) echo "bun run --filter '*' $2" ;;
  esac
}

code_block() { printf '```bash\n%s%s\n```\n\n' "$1" "$2"; }

verify_ts() {
  local root=$1 pkg pm mode cdp label ws=false i udir p count=0
  pkg=$(in_dir "$root" package.json)
  pm=$(ts_pm "$root")
  mode=$(ts_mode "$root")
  cdp=$(cd_prefix "$root")
  if [[ -n "$(ts_workspace_patterns "$root")" ]]; then ws=true; fi
  if [[ "$mode" == typescript ]]; then label=TypeScript; else label=JavaScript; fi

  printf '## %s%s\n\n' "$label" "$(root_suffix "$root")"
  printf 'Package manager: `%s`. Prefer the `package.json` scripts; they encode the CI setup.\n\n' "${pm%-berry}"

  printf '### Install\n\n'
  code_block "$cdp" "$(pm_install "$pm" "$root")"

  printf '### Build\n\n'
  if has_script "$pkg" build; then code_block "$cdp" "$(pm_run "$pm" build)"
  elif [[ "$ws" == true ]]; then code_block "$cdp" "$(pm_recursive "$pm" build)"
  else printf 'No build script detected; the package runs from source or through its framework dev server.\n\n'
  fi

  if [[ "$mode" == typescript ]]; then
    printf '### Type check\n\n'
    if has_script "$pkg" typecheck; then code_block "$cdp" "$(pm_run "$pm" typecheck)"
    elif has_script "$pkg" type-check; then code_block "$cdp" "$(pm_run "$pm" type-check)"
    else code_block "$cdp" "$(pm_exec "$pm") tsc --noEmit"
    fi
  fi

  printf '### Test\n\n'
  if has_script "$pkg" test; then code_block "$cdp" "$(pm_run "$pm" test)"
  elif [[ "$ws" == true ]]; then code_block "$cdp" "$(pm_recursive "$pm" test)"
  else printf 'No test script detected. Add the configured runner (`vitest run`, `node --test`) here.\n\n'
  fi

  printf '### Run\n\n'
  i=0
  while [[ $i -lt ${#TS_NAME[@]} ]]; do
    if [[ "${TS_ROOT[$i]}" == "$root" ]]; then
      udir=$(in_dir "$root" "${TS_DIR[$i]}")
      if [[ -f "$udir/package.json" ]]; then
        while IFS= read -r p; do
          [[ -z "$p" ]] && continue
          count=$((count + 1))
          code_block "$cdp" "node $(in_dir "${TS_DIR[$i]}" "${p#./}") --help   # build first; replace --help with the flow under verification"
        done < <(ts_bins "$udir/package.json")
      fi
    fi
    i=$((i + 1))
  done
  if [[ $count -eq 0 ]]; then
    if has_script "$pkg" start; then code_block "$cdp" "$(pm_run "$pm" start)"
    elif has_script "$pkg" dev; then code_block "$cdp" "$(pm_run "$pm" dev)   # dev server; drive it with curl or the e2e suite"
    else printf 'No `bin` entry or start/dev script detected. Add the run command for your entry point here, or verify through the test suite.\n\n'
    fi
  fi
}

# --- Verify skill: Python section ---

py_pm() {
  local root=$1 m
  m=$(in_dir "$root" pyproject.toml)
  if [[ -f "$(in_dir "$root" uv.lock)" ]]; then echo uv
  elif [[ -f "$(in_dir "$root" poetry.lock)" ]]; then echo poetry
  elif [[ -f "$(in_dir "$root" pdm.lock)" ]]; then echo pdm
  elif [[ -f "$(in_dir "$root" Pipfile.lock)" || -f "$(in_dir "$root" Pipfile)" ]]; then echo pipenv
  elif toml_has_table "$m" 'tool\.hatch\.envs'; then echo hatch
  elif toml_has_table "$m" 'tool\.uv'; then echo uv
  elif toml_has_table "$m" 'tool\.poetry'; then echo poetry
  elif toml_has_table "$m" 'tool\.pdm'; then echo pdm
  else echo pip
  fi
}

# The configured type checker's command, or nothing (gradual mode).
py_checker() {
  local root=$1 m
  m=$(in_dir "$root" pyproject.toml)
  if toml_has_table "$m" 'tool\.basedpyright'; then echo basedpyright
  elif [[ -f "$(in_dir "$root" pyrightconfig.json)" ]] || toml_has_table "$m" 'tool\.pyright'; then
    if [[ -f "$m" ]] && grep -q 'basedpyright' "$m"; then echo basedpyright; else echo pyright; fi
  elif [[ -f "$(in_dir "$root" mypy.ini)" ]] || toml_has_table "$m" 'tool\.mypy'; then echo mypy
  elif [[ -f "$(in_dir "$root" ty.toml)" ]] || toml_has_table "$m" 'tool\.ty'; then echo "ty check"
  elif [[ -f "$(in_dir "$root" pyrefly.toml)" ]] || toml_has_table "$m" 'tool\.pyrefly'; then echo "pyrefly check"
  fi
  return 0
}

# $1 manager, $2 command, $3 extra `uv run` flags.
py_cmd() {
  case "$1" in
    uv) echo "uv run${3:+ $3} $2" ;;
    pip) echo ".venv/bin/$2" ;;
    *) echo "$1 run $2" ;;
  esac
}

py_install() {
  local pm=$1 root=$2 ws=$3
  case "$pm" in
    uv)
      if [[ -f "$(in_dir "$root" uv.lock)" ]]; then
        if [[ "$ws" == true ]]; then echo "uv sync --locked --all-packages"; else echo "uv sync --locked"; fi
      elif [[ "$ws" == true ]]; then echo "uv sync --all-packages"
      else echo "uv sync"
      fi ;;
    poetry) echo "poetry sync" ;;
    pdm) echo "pdm sync --clean" ;;
    pipenv) echo "pipenv sync --dev" ;;
    hatch) echo "hatch env create" ;;
    pip)
      if [[ -f "$(in_dir "$root" requirements.txt)" ]]; then echo "python3 -m venv .venv && .venv/bin/pip install -r requirements.txt"
      else echo "python3 -m venv .venv && .venv/bin/pip install -e ."
      fi ;;
  esac
}

verify_python() {
  local root=$1 m pm checker cdp ws=false flags="" i udir s pkg count=0
  m=$(in_dir "$root" pyproject.toml)
  pm=$(py_pm "$root")
  checker=$(py_checker "$root")
  cdp=$(cd_prefix "$root")
  if [[ -f "$m" && -n "$(py_workspace_members "$m")" ]]; then ws=true; fi
  if [[ "$ws" == true && "$pm" == uv ]]; then flags="--all-packages"; fi

  printf '## Python%s\n\n' "$(root_suffix "$root")"
  if [[ -n "$checker" ]]; then
    printf 'Package manager: `%s`. Type checker: `%s` (typed mode). Prefer the project task runner (`justfile`, `Makefile`, `noxfile.py`) when it has one; it encodes the CI setup.\n\n' "$pm" "${checker%% *}"
  else
    printf 'Package manager: `%s`. Type checker: none configured (gradual mode). Prefer the project task runner (`justfile`, `Makefile`, `noxfile.py`) when it has one; it encodes the CI setup.\n\n' "$pm"
  fi

  printf '### Install\n\n'
  code_block "$cdp" "$(py_install "$pm" "$root" "$ws")"

  printf '### Type check\n\n'
  if [[ -n "$checker" ]]; then
    code_block "$cdp" "$(py_cmd "$pm" "$checker" "$flags")"
  else
    printf 'No type checker is configured, so nothing gates types yet. Until one is, type-check the files you changed with the first installed of `basedpyright`, `pyright`, `ty check`, `pyrefly check`:\n\n'
    code_block "$cdp" "$(py_cmd "$pm" "basedpyright <changed files>" "$flags")"
  fi

  printf '### Lint\n\n'
  if toml_has_table "$m" 'tool\.ruff' || [[ -f "$(in_dir "$root" ruff.toml)" || -f "$(in_dir "$root" .ruff.toml)" ]]; then
    code_block "$cdp" "$(py_cmd "$pm" "ruff check" "$flags")
$(py_cmd "$pm" "ruff format --check" "$flags")"
  elif [[ -f "$(in_dir "$root" .flake8)" ]]; then
    code_block "$cdp" "$(py_cmd "$pm" "flake8" "$flags")"
  else
    printf 'No linter configuration detected. Add the project lint command here (`ruff check`, `ruff format --check`).\n\n'
  fi

  printf '### Test\n\n'
  if [[ -d "$(in_dir "$root" tests)" || -f "$(in_dir "$root" pytest.ini)" || -f "$(in_dir "$root" conftest.py)" ]] || toml_has_table "$m" 'tool\.pytest'; then
    code_block "$cdp" "$(py_cmd "$pm" "pytest" "$flags")"
  else
    printf 'No pytest setup detected. Add the test command here (`pytest`, `python -m unittest`).\n\n'
  fi

  if toml_has_table "$m" 'build-system'; then
    printf '### Build\n\n'
    case "$pm" in
      uv) if [[ "$ws" == true ]]; then code_block "$cdp" "uv build --all-packages"; else code_block "$cdp" "uv build"; fi ;;
      poetry|pdm|hatch) code_block "$cdp" "$pm build" ;;
      *) code_block "$cdp" "python3 -m build" ;;
    esac
  fi

  printf '### Run\n\n'
  i=0
  while [[ $i -lt ${#PY_NAME[@]} ]]; do
    if [[ "${PY_ROOT[$i]}" == "$root" ]]; then
      udir=$(in_dir "$root" "${PY_DIR[$i]}")
      if [[ -f "$udir/pyproject.toml" ]]; then
        while IFS= read -r s; do
          [[ -z "$s" ]] && continue
          count=$((count + 1))
          if [[ "$pm" == uv && "${PY_DIR[$i]}" != "." ]]; then flags="--package ${PY_NAME[$i]}"; else flags=""; fi
          code_block "$cdp" "$(py_cmd "$pm" "$s --help" "$flags")   # replace --help with the flow under verification"
        done < <(py_scripts "$udir/pyproject.toml")
      fi
    fi
    i=$((i + 1))
  done
  if [[ $count -eq 0 ]]; then
    if [[ -f "$(in_dir "$root" manage.py)" ]]; then
      code_block "$cdp" "$(py_cmd "$pm" "python manage.py check" "")   # Django; start the server only for an end-to-end flow"
    else
      pkg=""
      for s in "$(in_dir "$root" src)"/*/__main__.py "$root"/*/__main__.py; do
        if [[ -f "$s" ]]; then pkg=$(basename "$(dirname "$s")"); break; fi
      done
      if [[ -n "$pkg" ]]; then
        code_block "$cdp" "$(py_cmd "$pm" "python -m $pkg --help" "")   # replace --help with the flow under verification"
      else
        printf 'No `[project.scripts]` entry, `manage.py`, or `__main__.py` detected. Add the run command for your entry point here (a server command such as `uvicorn <package>.main:app`, or `python -m <package>`), or verify through the test suite.\n\n'
      fi
    fi
  fi
}

# --- Verify skill: Go section ---

go_unit_path() {
  if [[ "$2" == "." ]]; then printf '%s' "$1"; else in_dir "$1" "$2"; fi
}

# The golangci-lint configuration of the unit, else of the workspace root, or nothing.
go_lint_config() {
  local d f
  for d in "$1" "$2"; do
    for f in .golangci.yml .golangci.yaml .golangci.toml .golangci.json; do
      if [[ -f "$(in_dir "$d" "$f")" ]]; then in_dir "$d" "$f"; return 0; fi
    done
  done
  return 0
}

# Whether go.mod $1 pins golangci-lint with a `tool` directive (single-line or block).
go_tool_lint() {
  [[ -f "$1" ]] && awk '/^tool[[:space:]]*\(/ { b = 1; next }
    b && /^[[:space:]]*\)/ { b = 0; next }
    (b || /^tool[[:space:]]/) && /golangci-lint/ { found = 1; exit }
    END { exit !found }' "$1"
}

verify_go() {
  local root=$1 i u udir cdp cfg lint d n count units=()
  i=0
  while [[ $i -lt ${#GO_NAME[@]} ]]; do
    if [[ "${GO_ROOT[$i]}" == "$root" ]]; then units+=("$i"); fi
    i=$((i + 1))
  done

  printf '## Go%s\n\n' "$(root_suffix "$root")"
  if [[ -f "$(in_dir "$root" go.work)" ]]; then
    printf 'Workspace: `go.work`; each module below is checked from its own directory. '
  fi
  printf 'Prefer the project task runner (`Makefile`, `justfile`, `Taskfile.yml`, `magefile.go`) when it has one; it encodes the CI setup.\n\n'

  printf '### Build\n\n'
  for u in "${units[@]}"; do code_block "$(cd_prefix "$(go_unit_path "$root" "${GO_DIR[$u]}")")" "go build ./..."; done

  printf '### Vet\n\n'
  for u in "${units[@]}"; do code_block "$(cd_prefix "$(go_unit_path "$root" "${GO_DIR[$u]}")")" "go vet ./..."; done

  printf '### Lint\n\n'
  for u in "${units[@]}"; do
    udir=$(go_unit_path "$root" "${GO_DIR[$u]}")
    cdp=$(cd_prefix "$udir")
    cfg=$(go_lint_config "$udir" "$root")
    if [[ -n "$cfg" ]]; then
      if go_tool_lint "$udir/go.mod" || go_tool_lint "$(in_dir "$root" go.mod)"; then lint="go tool golangci-lint"; else lint="golangci-lint"; fi
      code_block "$cdp" "$lint run"
    else
      printf 'No golangci-lint configuration (`.golangci.yml`) for `%s`, so only `go vet` gates it. Add the Lint Baseline of the Go stack profile (`stack/references/go/init.md`), then put `golangci-lint run` here.\n\n' "${GO_NAME[$u]}"
    fi
  done

  printf '### Format\n\n'
  for u in "${units[@]}"; do
    udir=$(go_unit_path "$root" "${GO_DIR[$u]}")
    cdp=$(cd_prefix "$udir")
    cfg=$(go_lint_config "$udir" "$root")
    if [[ -n "$cfg" ]] && grep -Eq '^(formatters:|\[formatters)|"formatters"[[:space:]]*:' "$cfg"; then
      if go_tool_lint "$udir/go.mod" || go_tool_lint "$(in_dir "$root" go.mod)"; then lint="go tool golangci-lint"; else lint="golangci-lint"; fi
      code_block "$cdp" "$lint fmt --diff"
    else
      code_block "$cdp" 'test -z "$(gofmt -l .)"'
    fi
  done

  printf '### Test\n\n'
  for u in "${units[@]}"; do code_block "$(cd_prefix "$(go_unit_path "$root" "${GO_DIR[$u]}")")" "go test -race ./..."; done

  printf '### Run\n\n'
  for u in "${units[@]}"; do
    udir=$(go_unit_path "$root" "${GO_DIR[$u]}")
    cdp=$(cd_prefix "$udir")
    count=0
    for d in "$udir"/cmd/*/; do
      d=${d%/}
      if [[ -d "$d" ]] && go_has_main "$d"; then
        n=$(basename "$d")
        count=$((count + 1))
        code_block "$cdp" "go run ./cmd/${n} --help   # replace --help with the flow under verification"
      fi
    done
    if [[ $count -eq 0 ]]; then
      if go_has_main "$udir"; then
        code_block "$cdp" "go run . --help   # replace --help with the flow under verification"
      else
        printf 'No `main` package in `%s` (library). Verify through the test suite and `Example` functions, or add the run command for your integration entry point here.\n\n' "${GO_NAME[$u]}"
      fi
    fi
  done
}

# --- Verify skill: Luau/Lua section ---

luau_mode() {
  local root=$1 pesde
  pesde=$(in_dir "$root" pesde.toml)
  if [[ -f "$(in_dir "$root" wally.toml)" || -n "$(first_match "$root" '*.project.json')" ]]; then echo roblox; return 0; fi
  if [[ -f "$pesde" ]] && grep -q 'environment[[:space:]]*=[[:space:]]*"roblox"' "$pesde"; then echo roblox; return 0; fi
  if [[ -f "$pesde" || -f "$(in_dir "$root" .luaurc)" || -f "$(in_dir "$root" .config.luau)" ]]; then echo luau; return 0; fi
  echo lua
}

verify_luau() {
  local root=$1 mode cdp project rockspec
  mode=$(luau_mode "$root")
  cdp=$(cd_prefix "$root")
  case "$mode" in
    roblox) printf '## Luau — Roblox%s\n\n' "$(root_suffix "$root")" ;;
    luau) printf '## Luau — standalone%s\n\n' "$(root_suffix "$root")" ;;
    lua) printf '## Lua%s\n\n' "$(root_suffix "$root")" ;;
  esac

  printf '### Install\n\n'
  if [[ -f "$(in_dir "$root" rokit.toml)" || -f "$(in_dir "$root" aftman.toml)" || -f "$(in_dir "$root" foreman.toml)" ]]; then code_block "$cdp" "rokit install"; fi
  if [[ -f "$(in_dir "$root" wally.toml)" ]]; then code_block "$cdp" "wally install"; fi
  if [[ -f "$(in_dir "$root" pesde.toml)" ]]; then code_block "$cdp" "pesde install"; fi
  rockspec=$(first_match "$root" '*.rockspec')
  if [[ -n "$rockspec" ]]; then code_block "$cdp" "luarocks make $(basename "$rockspec")"; fi
  if [[ -z "$rockspec" && ! -f "$(in_dir "$root" rokit.toml)" && ! -f "$(in_dir "$root" aftman.toml)" && ! -f "$(in_dir "$root" foreman.toml)" \
    && ! -f "$(in_dir "$root" wally.toml)" && ! -f "$(in_dir "$root" pesde.toml)" ]]; then
    printf 'No toolchain or package manifest detected; install the tools the project uses (pin them in `rokit.toml`).\n\n'
  fi

  printf '### Check\n\n'
  if [[ "$mode" == roblox ]]; then
    project=$(first_match "$root" 'default.project.json')
    [[ -z "$project" ]] && project=$(first_match "$root" '*.project.json')
    project=$(basename "${project:-default.project.json}")
    code_block "$cdp" "rojo sourcemap ${project} -o sourcemap.json
curl -fsSL -o globalTypes.d.luau https://luau-lsp.pages.dev/type-definitions/globalTypes.None.d.luau
luau-lsp analyze --platform=roblox --definitions:@roblox=globalTypes.d.luau --sourcemap=sourcemap.json src
selene src
stylua --check src"
    printf '### Build\n\n'
    code_block "$cdp" "rojo build ${project} -o build.rbxl"
  elif [[ "$mode" == luau ]]; then
    code_block "$cdp" "luau-lsp analyze --platform=standard src
selene src
stylua --check src"
  else
    code_block "$cdp" "selene .
stylua --check .
luarocks lint *.rockspec   # when a rockspec exists"
  fi

  printf '### Test\n\n'
  case "$mode" in
    roblox) printf 'In-engine tests (Jest Roblox) run in a built test place through Open Cloud Luau Execution (`rbxcloud luau execute`) or in Studio; engine-independent modules through `lune run <runner>`. Record the project'"'"'s runner command here.\n\n' ;;
    luau) printf 'Add the project'"'"'s test runner here, e.g. `lune run <runner>`.\n\n' ;;
    lua) if [[ -f "$(in_dir "$root" .busted)" ]]; then code_block "$cdp" "busted"; else printf 'Add the configured runner (`busted`) here.\n\n'; fi ;;
  esac

  printf '### Run\n\n'
  case "$mode" in
    roblox) printf 'No headless run of the full game. Humans: `rojo serve` and a Studio playtest. Agents: server-side probe scripts through Open Cloud Luau Execution against a test experience (never production).\n\n' ;;
    luau) printf 'Run each tool or entry script with `lune run <script>`; list them here.\n\n' ;;
    lua) printf 'Run the entry point with `lua <entry>.lua` (or the installed rock binary); list it here.\n\n' ;;
  esac
}

# --- Verify skill: Lean section ---

verify_lean() {
  local root=$1 cdp name exes e
  cdp=$(cd_prefix "$root")
  name=$(lean_pkg_name "$root")
  name=${name:-$(dir_label "$root" .)}
  if lean_mathlib "$root"; then
    printf '## Lean — Mathlib%s\n\n' "$(root_suffix "$root")"
  else
    printf '## Lean%s\n\n' "$(root_suffix "$root")"
  fi
  printf 'The toolchain is pinned in `lean-toolchain`; elan installs it on first use. Prefer the commands of the CI workflow (usually `leanprover/lean-action` and its inputs) when they differ.\n\n'

  if lean_mathlib "$root"; then
    printf '### Install\n\n'
    code_block "$cdp" "lake exe cache get   # Mathlib cache: after every lake update, before building"
  fi

  printf '### Build\n\n'
  code_block "$cdp" "lake build --wfail"

  printf '### Lint\n\n'
  if lean_config_has "$root" 'lintDriver|builtinLint|@\[lint_driver\]'; then
    code_block "$cdp" "lake lint"
  else
    printf 'No lint driver and no `builtinLint` for `%s`. Add the Lakefile Baseline of the Lean stack profile (`stack/references/lean/init.md`), then put `lake lint` here.\n\n' "$name"
  fi

  printf '### Check\n\n'
  printf 'Axiom audit: a check file under `.local/` with one `#print axioms <theorem>` line per public theorem, run with `lake lean <file>` (never `lake env lean`); each must depend on nothing beyond `propext`, `Classical.choice`, and `Quot.sound`.\n\n'

  printf '### Test\n\n'
  if lean_config_has "$root" 'testDriver|@\[test_driver\]'; then
    code_block "$cdp" "lake test"
  else
    printf 'No test driver for `%s`; `lake test` fails without one. Add a test library (`testDriver`, see the Lakefile Baseline), then put `lake test` here.\n\n' "$name"
  fi

  printf '### Run\n\n'
  exes=$(lean_exe_names "$root")
  if [[ -n "$exes" ]]; then
    while IFS= read -r e; do
      [[ -n "$e" ]] && code_block "$cdp" "LEAN_ABORT_ON_PANIC=1 lake exe ${e} --help   # replace --help with the flow under verification"
    done <<<"$exes"
  else
    printf 'No `lean_exe` in `%s` (library or proof development). Verify through the build, the tests, and the axiom audit.\n\n' "$name"
  fi
}

# --- .claude/skills/verify/SKILL.md (project verify skill) ---

PROJECT_NAME=""
if [[ -f Cargo.toml ]]; then PROJECT_NAME=$(cargo_pkg_name Cargo.toml); fi
if [[ -z "$PROJECT_NAME" && -f package.json ]]; then PROJECT_NAME=$(json_name package.json); fi
if [[ -z "$PROJECT_NAME" && -f pyproject.toml ]]; then PROJECT_NAME=$(py_project_name pyproject.toml); fi
if [[ -z "$PROJECT_NAME" && -f go.mod ]]; then PROJECT_NAME=$(go_module_name go.mod); fi
if [[ -z "$PROJECT_NAME" && ${#LU_NAME[@]} -gt 0 && "${LU_ROOT[0]}" == "." ]]; then PROJECT_NAME=${LU_NAME[0]}; fi
if [[ -z "$PROJECT_NAME" && ${#LN_NAME[@]} -gt 0 && "${LN_ROOT[0]}" == "." ]]; then PROJECT_NAME=${LN_NAME[0]}; fi
PROJECT_NAME="${PROJECT_NAME:-$(basename "$PWD")}"

mkdir -p .claude/skills/verify
if [[ -f .claude/skills/verify/SKILL.md ]] && [[ "$FORCE" == false ]]; then
  echo "SKIP: .claude/skills/verify/SKILL.md (exists)"
else
{
cat <<HEADER
---
name: verify
description: Build, run, and drive ${PROJECT_NAME} to verify a change end to end. Use when asked to verify a change, run the project, smoke-test a feature, or check that the project still works.
---

# Verify ${PROJECT_NAME}

Stacks: ${STACKS}

The handle is direct invocation of the built entry points (binaries, CLIs, servers); the evidence is stdout, stderr, exit codes, and logs. Update this file whenever a step below steers you wrong — it is the project's shared build/run/test recipe (live-tester and the bundled /verify skill both read it).

## Before a commit

Claude Code runs this skill before committing. For that check, run the Build, Vet, Lint, Format, Type check, Check, and Test steps of each section below; skip Install and Run, and never start a long-running server. Skip the check entirely when the project's full check suite already passed on the exact diff being committed.

HEADER
for r in ${RUST_ROOTS[@]+"${RUST_ROOTS[@]}"}; do verify_rust "$r"; done
for r in ${TS_ROOTS[@]+"${TS_ROOTS[@]}"}; do verify_ts "$r"; done
for r in ${PY_ROOTS[@]+"${PY_ROOTS[@]}"}; do verify_python "$r"; done
for r in ${GO_ROOTS[@]+"${GO_ROOTS[@]}"}; do verify_go "$r"; done
for r in ${LUAU_ROOTS[@]+"${LUAU_ROOTS[@]}"}; do verify_luau "$r"; done
for r in ${LEAN_ROOTS[@]+"${LEAN_ROOTS[@]}"}; do verify_lean "$r"; done
cat <<'FOOTER'
## Evidence

- Capture exit code, stdout/stderr, and the log lines that prove the behavior
- Exercise the changed path with a boundary or error input, not only the happy path
- Point destructive commands at a temp directory or a dry-run flag

## Gotchas

- (record traps you hit: required env vars, ports, fixtures, slow first builds)
FOOTER
} > .claude/skills/verify/SKILL.md
echo "CREATED: .claude/skills/verify/SKILL.md"
fi

echo ""
echo "Scaffold complete. Stacks: ${STACKS}. $(( ${#RS_NAME[@]} + ${#TS_NAME[@]} + ${#PY_NAME[@]} + ${#GO_NAME[@]} + ${#LU_NAME[@]} + ${#LN_NAME[@]} )) unit(s) detected."
echo ""
echo "Structure created:"
echo "  .local/handoff/          — agent communication (agent-handoff)"
echo "  .local/testing/          — CI cycle knowledge base (continuous-improvement)"
echo "    debug/  data/  journal/  playbooks/  scripts/  sessions/"
echo "    coverage-status.md  process-notes.md  regressions.md"
echo "  .claude/skills/verify/   — project build/run/test recipe"
