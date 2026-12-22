# A Stop event means Claude finished a response, not that the CLI exited.
# Persist routing metadata plus a short plain-text preview of the final reply
# (owner-only file, consumed and deleted by the app within a second).
umask 077
[ -n "$BANANA_LIMITS_BASE" ] || exit 0
payload=$(cat)
printf '%s' "$payload" | /usr/bin/jq -e '.hook_event_name == "Stop" and ((.session_crons // []) | length == 0)' >/dev/null 2>&1 || exit 0
# With background work still running, the reply only raises the group's count, without an alert.
quiet=$(printf '%s' "$payload" | /usr/bin/jq '(.background_tasks // []) | length > 0' 2>/dev/null)
[ "$quiet" = true ] || quiet=false
pane=${BANANA_LIMITS_BASE##*/limits-}
# A background session belongs to the terminal showing it. With none, there is nothing to open.
if [ "${CLAUDE_CODE_SESSION_KIND:-}" = bg ]; then
  . "${0%/*}/claude-viewer.sh"
  banana_claude_viewer || exit 0
  pane=$viewer_pane
fi
directory="${BANANA_LIMITS_BASE%/*}/completions"
mkdir -p "$directory" || exit 0
tmp=$(mktemp "$directory/.pending.XXXXXX") || exit 0
trap 'rm -f "$tmp"' EXIT
source=claude
[ "${BANANA_COMPLETION_SOURCE:-}" = test ] && source=test
# Strip code fences and markdown markers, collapse whitespace, keep 200 characters.
summary=$(printf '%s' "$payload" | /usr/bin/jq -r '(.last_assistant_message // "") | strings
  | gsub("```[^\n]*"; " ") | gsub("[`*_#>|]+"; "") | gsub("\\[(?<t>[^\\]]*)\\]\\([^)]*\\)"; "\(.t)")
  | gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ") | .[:200]' 2>/dev/null)
/usr/bin/jq -nc --arg source "$source" --arg pane "$pane" --arg summary "$summary" --argjson timestamp "$(date +%s)" --argjson quiet "$quiet" \
  '{pane: $pane, timestamp: $timestamp, source: $source} + (if $summary == "" then {} else {summary: $summary} end) + (if $quiet then {quiet: true} else {} end)' > "$tmp" && mv "$tmp" "$tmp.json"
exit 0
