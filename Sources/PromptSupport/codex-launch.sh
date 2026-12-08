# Executed as the foreground job. exec keeps its PID when Codex takes over.
# A notify program for this launch announces each finished turn; the user's
# own Codex configuration is never rewritten.
binary=$1
shift
script="${0%/*}/agent-completed.sh"
case " $* " in
  *" --help "*|*" -h "*|*" --version "*|*" -V "*|*"notify="*) exec "$binary" "$@" ;;
esac
# Subcommands that run no interactive session, or replace the TUI.
case "${1:-}" in
  exec|e|review|login|logout|mcp|mcp-server|app-server|completion|sandbox|debug|apply|a|cloud|features|help)
    exec "$binary" "$@" ;;
esac
[ -n "$BANANA_LIMITS_BASE" ] && [ -x /usr/bin/jq ] && [ -r "$script" ] || exec "$binary" "$@"
# Keep a notify program the user already set: an override would replace it.
config="${CODEX_HOME:-$HOME/.codex}/config.toml"
if [ -r "$config" ] && grep -Eq '^[[:space:]]*notify[[:space:]]*=' "$config"; then exec "$binary" "$@"; fi
case $script in *'"'*|*'\'*) exec "$binary" "$@" ;; esac
exec "$binary" -c "notify=[\"/bin/sh\", \"$script\", \"codex\"]" "$@"
