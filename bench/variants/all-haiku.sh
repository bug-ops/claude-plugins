# Every agent on Haiku, so the single arm (`--agent dev-agents:developer`, which takes the agent's own
# `model:`) runs on Haiku too. The lead's model still comes from the bench config's settings.json.
for f in "$1"/agents/*.md; do
  set_model "$1" "$(sed -n 's/^name: //p' "$f" | head -n1)" claude-haiku-5-5
done
