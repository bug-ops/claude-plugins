# Sourced by bench/run.sh before a variant script; never run directly. Portable to BSD and GNU tools.
# set_model <plugin-copy> <agent name> <model id>: rewrites the agent's first `model:` frontmatter line.
set_model() {
  local f
  f=$(grep -l -m1 "^name: $2\$" "$1"/agents/*.md) || { echo "variant: no agent named $2" >&2; return 1; }
  awk -v m="$3" '!done && /^model: / { print "model: " m; done = 1; next } { print }' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
  grep -q "^model: $3\$" "$f" || { echo "variant: model of $2 not set" >&2; return 1; }
}

# set_line <plugin-copy> <file relative to the copy> <exact line> <replacement>: replaces one whole line.
set_line() {
  local f=$1/$2
  grep -qxF "$3" "$f" || { echo "variant: '$3' not found in $2" >&2; return 1; }
  awk -v old="$3" -v new="$4" '$0 == old { print new; next } { print }' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}
