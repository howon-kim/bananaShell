# Store only the four quota fields, never the raw status-line input.
umask 077
# A background session's inherited path belongs to another terminal's Claude.
if [ "${CLAUDE_CODE_SESSION_KIND:-}" = bg ]; then
  . "${0%/*}/claude-viewer.sh"
  banana_claude_viewer || exit 0
  BANANA_CLAUDE_LIMITS="${BANANA_CLAUDE_LIMITS%/*}/limits-$(printf %s "$viewer_pane" | tr a-f A-F)-$viewer_pid"
fi
tmp=$(mktemp "${BANANA_CLAUDE_LIMITS:?}.XXXXXX") || exit 1
trap 'rm -f "$tmp"' EXIT
/usr/bin/jq -c 'def window: {used_percentage, resets_at}; .rate_limits | {five_hour: (.five_hour | window), seven_day: (.seven_day | window)}' > "$tmp" &&
  mv -f "$tmp" "$BANANA_CLAUDE_LIMITS"
