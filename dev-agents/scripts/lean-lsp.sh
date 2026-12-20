#!/usr/bin/env bash
# Starts the Lean language server (`lake serve`) over stdio; stdout carries only LSP messages.
# lake serve needs the package directory as its cwd: from a directory without a lakefile it falls
# back to plain `lean --server`, which resolves no package imports. So start from the project root
# when it has a lakefile, else from the only directory one level down that has one (formal/).
set -euo pipefail

cd "${CLAUDE_PROJECT_DIR:-$PWD}"

has_lakefile() { [[ -f "$1/lakefile.toml" || -f "$1/lakefile.lean" ]]; }

if ! has_lakefile .; then
  dirs=()
  for d in */; do
    d=${d%/}
    [[ $d == .lake ]] && continue
    if has_lakefile "$d"; then dirs+=("$d"); fi
  done
  if ((${#dirs[@]} == 1)); then
    cd "${dirs[0]}"
  elif ((${#dirs[@]} > 1)); then
    echo "dev-agents: several Lean packages (${dirs[*]}); starting lake serve from the root, which resolves none of their imports" >&2
  fi
fi

if command -v lake >/dev/null 2>&1; then
  exec lake serve
fi
if [[ -x "$HOME/.elan/bin/lake" ]]; then
  exec "$HOME/.elan/bin/lake" serve
fi

echo "dev-agents: lake not installed; install elan: https://github.com/leanprover/elan" >&2
exit 1
