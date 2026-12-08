# Executed as the foreground job. exec keeps its PID when the agent takes over,
# so the usage file name matches the terminal's foreground process group.
binary=$1
shift
case " $* " in
  *" --help "*|*" --version "*|*" -h "*|*" -v "*|*" -p "*|*" --single "*) exec "$binary" "$@" ;;
esac
case "${1:-}" in
  about|agent|agent-host|ah|automations|bedrock|clone|cloud|completions|dashboard|doctor|du|disk-usage|env|export|generate-rule|rule|help|inspect|leader|login|logout|mcp|memory|models|persist|plugin|sessions|setup|team|trace|update|usage|version|v|whoami|worker|worktree|wrap)
    exec "$binary" "$@" ;;
esac
[ -n "$BANANA_LIMITS_BASE" ] && [ -x /usr/bin/jq ] && [ -r "${0%/*}/cursor-usage.sh" ] || exec "$binary" "$@"
# macOS has no realpath(1). Follow the symlink chain, then the physical directory.
resolved=$binary
hops=0
while [ -L "$resolved" ] && [ "$hops" -lt 8 ]; do
  hops=$((hops + 1))
  link=$(readlink "$resolved") || break
  case "$link" in
    /*) resolved=$link ;;
    *) resolved="$(dirname "$resolved")/$link" ;;
  esac
done
resolved_dir=$(CDPATH= cd "$(dirname "$resolved")" 2>/dev/null && pwd -P) || resolved_dir=$(dirname "$resolved")
resolved=$resolved_dir/$(basename "$resolved")
case "$resolved" in
  */.grok/*) ;;
  *) exec "$binary" "$@" ;;
esac
export BANANA_CURSOR_LIMITS="$BANANA_LIMITS_BASE-$$"
export BANANA_CURSOR_BINARY="$binary"
collector="${0%/*}/cursor-usage.sh"
cache="${BANANA_LIMITS_BASE%/*}/cursor-usage-cache"
if [ -f "$cache" ]; then
  now=$(date +%s)
  modified=$(stat -f %m "$cache" 2>/dev/null || echo 0)
  if [ $((now - modified)) -lt 120 ]; then
    # Copy beside the snapshot, then rename, so the app never reads half a file.
    (umask 077 && cp "$cache" "$BANANA_CURSOR_LIMITS.$$" && mv -f "$BANANA_CURSOR_LIMITS.$$" "$BANANA_CURSOR_LIMITS") ||
      rm -f "$BANANA_CURSOR_LIMITS.$$"
  fi
fi
interval=${BANANA_CURSOR_USAGE_INTERVAL:-30}
case $interval in
  ''|*[!0-9]*) interval=30 ;;
esac
[ "$interval" -ge 1 ] || interval=30
parent=$$
(
  trap 'rm -f "$BANANA_CURSOR_LIMITS"; exit 0' HUP INT TERM
  while kill -0 "$parent" 2>/dev/null; do
    /bin/sh "$collector" </dev/null
    ticks=0
    while [ "$ticks" -lt "$interval" ] && kill -0 "$parent" 2>/dev/null; do
      sleep 1
      ticks=$((ticks + 1))
    done
  done
  rm -f "$BANANA_CURSOR_LIMITS"
) >/dev/null 2>&1 &
# The poller stops on its own once this PID, now the agent's, exits.
exec "$binary" "$@"
