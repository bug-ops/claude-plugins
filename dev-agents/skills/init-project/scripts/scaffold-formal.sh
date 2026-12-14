#!/usr/bin/env bash
# Creates the formal/ Lean package of lean-verify (init-project --formal) and its CI workflow.
# Never overwrites a file, except the vendored gate scripts under --force.
# Usage: scaffold-formal.sh [--force] [--package Name]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
skill="$here/../../lean-verify"
tpl="$skill/templates"
force=false
pkg=""

while (($#)); do
  case $1 in
    --force) force=true; shift ;;
    --formal) shift ;;
    --package) pkg=${2:?}; shift 2 ;;
    *) echo "scaffold-formal: unknown argument: $1" >&2; exit 2 ;;
  esac
done

[[ -d $tpl ]] || { echo "ERROR: lean-verify templates not found at $tpl" >&2; exit 1; }

if [[ -z $pkg ]]; then
  base=$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")
  pkg=$(printf '%s' "$base" | awk -F'[-_. ]+' '{ for (i = 1; i <= NF; i++) printf "%s", toupper(substr($i, 1, 1)) substr($i, 2) }')
fi
if ! [[ $pkg =~ ^[A-Z][A-Za-z0-9]*$ ]]; then
  echo "ERROR: '$pkg' is not a valid Lean package name; pass --package Name (UpperCamelCase)" >&2
  exit 1
fi
lower=$(printf '%s' "$pkg" | tr '[:upper:]' '[:lower:]')

render() {
  local src=$1 dst=$2
  if [[ -e $dst ]]; then
    echo "SKIP: $dst exists"
    return
  fi
  mkdir -p "$(dirname "$dst")"
  sed -e "s/{{Pkg}}/$pkg/g" -e "s/{{pkg}}/$lower/g" "$tpl/$src" >"$dst"
  echo "CREATED: $dst"
}

render lean-toolchain formal/lean-toolchain
render lakefile.toml.tmpl formal/lakefile.toml
render gitignore.tmpl formal/.gitignore
render Root.lean.tmpl "formal/$pkg.lean"
render Model.lean.tmpl "formal/$pkg/Model.lean"
render Oracle.lean.tmpl formal/Oracle.lean
render trace.yaml.tmpl formal/trace.yaml

mkdir -p formal/scripts
for script in check-gate.sh trace-check.py; do
  if [[ -e formal/scripts/$script && $force != true ]]; then
    echo "SKIP: formal/scripts/$script exists (--force refreshes the vendored gate)"
  else
    cp "$skill/scripts/$script" "formal/scripts/$script"
    chmod +x "formal/scripts/$script"
    echo "CREATED: formal/scripts/$script"
  fi
done

workflow=.github/workflows/formal.yml
if [[ -e $workflow ]]; then
  echo "SKIP: $workflow exists"
else
  mkdir -p .github/workflows
  cat "$tpl/formal-ci.yml.tmpl" >"$workflow"
  [[ -f Cargo.toml ]] && cat "$tpl/formal-ci-diff.yml.tmpl" >>"$workflow"
  echo "CREATED: $workflow"
fi

echo "Lean package: $pkg (formal/), toolchain $(cat formal/lean-toolchain)"
