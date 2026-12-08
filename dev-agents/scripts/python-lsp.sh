#!/usr/bin/env bash
# Starts a Python language server over stdio; stdout carries only LSP messages.
# Server: the type checker the project configures (basedpyright, pyright, ty, pyrefly), so the
# diagnostics match the project's type-check gate; otherwise the first one installed.
# DEV_AGENTS_PYTHON_LSP=basedpyright|pyright|ty|pyrefly overrides the choice.
# The project's virtual environment goes first on PATH: imports resolve against it, and a
# checker pinned as a dev dependency wins over a global install.
set -euo pipefail

root=${CLAUDE_PROJECT_DIR:-$PWD}
cd "$root"

for venv in .venv venv; do
  for bin in bin Scripts; do
    if [[ -x "$root/$venv/$bin/python" || -x "$root/$venv/$bin/python.exe" ]]; then
      export VIRTUAL_ENV="$root/$venv"
      PATH="$root/$venv/$bin:$PATH"
      break 2
    fi
  done
done

has_table() { [[ -f pyproject.toml ]] && grep -Eq "^\[tool\.$1[].]" pyproject.toml; }

configured() {
  if has_table basedpyright; then
    echo basedpyright
  elif [[ -f pyrightconfig.json ]] || has_table pyright; then
    echo pyright
  elif [[ -f ty.toml ]] || has_table ty; then
    echo ty
  elif [[ -f pyrefly.toml ]] || has_table pyrefly; then
    echo pyrefly
  fi
}

wanted=${DEV_AGENTS_PYTHON_LSP:-$(configured)}
case $wanted in
  pyright) order="pyright basedpyright ty pyrefly" ;;
  ty) order="ty basedpyright pyright pyrefly" ;;
  pyrefly) order="pyrefly basedpyright pyright ty" ;;
  *) order="basedpyright pyright ty pyrefly" ;;
esac

launch() {
  if [[ -n $wanted && $1 != "$wanted" ]]; then
    echo "dev-agents: $wanted is not installed, using $1; its diagnostics can differ from the project's type-check gate" >&2
  fi
  shift
  exec "$@"
}

for server in $order; do
  case $server in
    basedpyright) if command -v basedpyright-langserver >/dev/null 2>&1; then launch "$server" basedpyright-langserver --stdio; fi ;;
    pyright) if command -v pyright-langserver >/dev/null 2>&1; then launch "$server" pyright-langserver --stdio; fi ;;
    ty) if command -v ty >/dev/null 2>&1; then launch "$server" ty server; fi ;;
    pyrefly) if command -v pyrefly >/dev/null 2>&1; then launch "$server" pyrefly lsp; fi ;;
  esac
done

echo "dev-agents: no Python language server found; install one: uv tool install basedpyright (or pyright, ty, pyrefly)" >&2
exit 127
