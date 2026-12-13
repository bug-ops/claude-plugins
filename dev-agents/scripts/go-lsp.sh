#!/usr/bin/env bash
# Starts gopls over stdio; stdout carries only LSP messages.
# A gopls pinned with the `tool` directive of the root go.mod wins; otherwise gopls on PATH,
# then in GOBIN and GOPATH/bin, where `go install` puts it but PATH often does not reach.
set -euo pipefail

cd "${CLAUDE_PROJECT_DIR:-$PWD}"

# A module path without a version appears only in a `tool` line or block.
if [[ -f go.mod ]] && command -v go >/dev/null 2>&1 &&
  grep -Eq '^[[:space:]]*(tool[[:space:]]+)?golang\.org/x/tools/gopls[[:space:]]*$' go.mod; then
  exec go tool gopls
fi

if command -v gopls >/dev/null 2>&1; then
  exec gopls
fi

if command -v go >/dev/null 2>&1; then
  for dir in "$(go env GOBIN 2>/dev/null)" "$(go env GOPATH 2>/dev/null | cut -d: -f1)/bin"; do
    if [[ -n "$dir" && -x "$dir/gopls" ]]; then
      exec "$dir/gopls"
    fi
  done
fi

echo "dev-agents: gopls not installed; run: go install golang.org/x/tools/gopls@latest" >&2
exit 1
