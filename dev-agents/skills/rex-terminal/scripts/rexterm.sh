#!/bin/sh
# rexterm.sh: drive an interactive program in a real terminal for dev-agents live testing.
#
#   rexterm.sh bin                                      print the rex CLI path (exit 127 if none)
#   rexterm.sh session LABEL                            create a session, print its ID
#   rexterm.sh spawn SESSION LABEL COLSxROWS DIR -- CMD...
#                                                       start CMD in a new background tab with a
#                                                       fixed size that stays open after exit;
#                                                       print the block ID
#   rexterm.sh wait TARGET REGEX [SECONDS]              poll the screen until REGEX (grep -E) matches
#   rexterm.sh settle TARGET [QUIET_MS] [SECONDS]       poll until the screen stops changing
#
# TARGET is a Rex block ID (block:...) or tmux:<target> for the tmux fallback.
# wait and settle print the last screen; exit 0 on success, 1 on timeout, 3 when the target is gone.
set -u

die() { printf 'rexterm: %s\n' "$*" >&2; exit 2; }

rex_bin() {
  if [ -n "${REX_BIN_DIR:-}" ] && [ -x "$REX_BIN_DIR/rex" ]; then printf '%s\n' "$REX_BIN_DIR/rex"; return 0; fi
  if command -v rex >/dev/null 2>&1; then command -v rex; return 0; fi
  for p in "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" \
           "$HOME/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"; do
    if [ -x "$p" ]; then printf '%s\n' "$p"; return 0; fi
  done
  return 127
}

REX=""
need_rex() {
  REX=$(rex_bin) || { printf 'rexterm: rex CLI not found\n' >&2; exit 127; }
  command -v jq >/dev/null 2>&1 || die "jq is required"
}

screen() {
  case $1 in
    tmux:*) tmux capture-pane -p -J -t "${1#tmux:}" 2>/dev/null ;;
    *) "$REX" capture -b "$1" --trim --unwrap 2>/dev/null ;;
  esac
}

now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time*1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }

cmd=${1:-}; [ $# -gt 0 ] && shift
case $cmd in
  bin)
    rex_bin || { printf 'rexterm: rex CLI not found\n' >&2; exit 127; } ;;

  session)
    [ $# -eq 1 ] || die "usage: session LABEL"
    need_rex
    "$REX" new "$1" --json | jq -er '.session_id' ;;

  spawn)
    [ $# -ge 6 ] && [ -n "$1" ] && [ "$5" = "--" ] || die "usage: spawn SESSION LABEL COLSxROWS DIR -- CMD..."
    need_rex
    session=$1 label=$2 size=$3 dir=$4; shift 5
    cols=${size%%x*} rows=${size#*x}
    case "$size" in *x*) ;; *) die "size must be COLSxROWS, e.g. 120x40" ;; esac
    case "$cols$rows" in *[!0-9]*|'') die "size must be COLSxROWS, e.g. 120x40" ;; esac
    command_json='[]'
    for a in "$@"; do command_json=$(jq -nc --argjson c "$command_json" --arg a "$a" '$c + [$a]') || exit 2; done
    # Default shell options keep the exit status; shell "none" with a login shell loses it on macOS.
    args=$(jq -nc --arg label "$label" --arg dir "$dir" --argjson cols "$cols" --argjson rows "$rows" \
      --argjson command "$command_json" \
      '{window_label: $label, focus: false, layout: {block: {flavor: "com.superlogical.terminal.shell",
        label: $label, options: {command: $command, cwd: $dir,
        size: {columns: $cols, rows: $rows}, exit: {on_completion: false}}}}}') || exit 2
    "$REX" api call -s "$session" session.new_window "$args" | jq -er '.block_ids[0]' ;;

  wait)
    [ $# -ge 2 ] && [ -n "$1" ] || die "usage: wait TARGET REGEX [SECONDS]"
    case $1 in tmux:*) ;; *) need_rex ;; esac
    target=$1 regex=$2 deadline=$(( $(date +%s) + ${3:-30} ))
    while :; do
      out=$(screen "$target") || { printf 'rexterm: target %s is gone\n' "$target" >&2; exit 3; }
      if printf '%s\n' "$out" | grep -Eq -- "$regex"; then printf '%s\n' "$out"; exit 0; fi
      if [ "$(date +%s)" -ge "$deadline" ]; then
        printf '%s\n' "$out"; printf 'rexterm: timed out waiting for /%s/\n' "$regex" >&2; exit 1
      fi
      sleep 0.2
    done ;;

  settle)
    [ $# -ge 1 ] && [ -n "$1" ] || die "usage: settle TARGET [QUIET_MS] [SECONDS]"
    case $1 in tmux:*) ;; *) need_rex ;; esac
    target=$1 quiet=${2:-500} deadline=$(( $(date +%s) + ${3:-30} ))
    last="" since=$(now_ms)
    while :; do
      out=$(screen "$target") || { printf 'rexterm: target %s is gone\n' "$target" >&2; exit 3; }
      t=$(now_ms)
      if [ "$out" != "$last" ]; then last=$out since=$t
      elif [ $(( t - since )) -ge "$quiet" ]; then printf '%s\n' "$out"; exit 0; fi
      if [ "$(date +%s)" -ge "$deadline" ]; then
        printf '%s\n' "$out"; printf 'rexterm: screen still changing after %ss\n' "${3:-30}" >&2; exit 1
      fi
      sleep 0.1
    done ;;

  *) die "usage: rexterm.sh bin|session|spawn|wait|settle (see the header of this script)" ;;
esac
