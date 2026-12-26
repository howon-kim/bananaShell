# Store only the four quota fields and when they last changed, never the raw status-line input.
umask 077
# A background session's inherited path belongs to another terminal's Claude.
if [ "${CLAUDE_CODE_SESSION_KIND:-}" = bg ]; then
  . "${0%/*}/claude-viewer.sh"
  banana_claude_viewer || exit 0
  BANANA_CLAUDE_LIMITS="${BANANA_CLAUDE_LIMITS%/*}/limits-$(printf %s "$viewer_pane" | tr a-f A-F)-$viewer_pid"
fi
tmp=$(mktemp "${BANANA_CLAUDE_LIMITS:?}.XXXXXX") || exit 1
trap 'rm -f "$tmp"' EXIT
old=$(/usr/bin/jq -c 'objects' "$BANANA_CLAUDE_LIMITS" 2>/dev/null)
# An idle Claude sends its old numbers again, or drops a window that ended: neither
# is news. Numbers stored before updated_at existed stay undated until they change.
/usr/bin/jq -c --argjson old "${old:-null}" '
  def window: {used_percentage, resets_at};
  .rate_limits | {five_hour: (.five_hour | window), seven_day: (.seven_day | window)}
  | . as $new
  | (any(("five_hour", "seven_day") as $w | ("used_percentage", "resets_at") as $f | [$new[$w][$f], $old[$w][$f]];
         .[0] != null and .[0] != .[1])) as $changed
  | (if $changed then now else $old.updated_at end) as $at
  | if $at then . + {updated_at: $at} else . end' > "$tmp" &&
  mv -f "$tmp" "$BANANA_CLAUDE_LIMITS"
