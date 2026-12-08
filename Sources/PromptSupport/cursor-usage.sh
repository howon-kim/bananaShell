# Store plan usage in the same snapshot Claude's collector writes.
umask 077
[ -n "$BANANA_CURSOR_LIMITS" ] && [ -x "$BANANA_CURSOR_BINARY" ] && [ -x /usr/bin/jq ] || exit 0
json=$("$BANANA_CURSOR_BINARY" usage --json 2>/dev/null) || exit 0
tmp=$(mktemp "${BANANA_CURSOR_LIMITS}.XXXXXX") || exit 0
cache="${BANANA_CURSOR_LIMITS%/*}/cursor-usage-cache"
trap 'rm -f "$tmp" "$cache.$$"' EXIT
printf '%s' "$json" | /usr/bin/jq -c '
  def epoch:
    if (.resetsAt | type) == "string" then
      try (.resetsAt | sub("\\.[0-9]+"; "") | fromdateiso8601) catch 0
    else 0 end;
  select(.status == "ok" and (.usedPercent | type) == "number" and .usedPercent >= 0 and .usedPercent <= 100)
  | epoch as $epoch
  | ({used_percentage: .usedPercent} + (if $epoch > 0 then {resets_at: $epoch} else {} end)) as $window
  | if ((.period | tostring) | test("^(five_hour|5-hour|5h)$")) then {five_hour: $window} else {seven_day: $window} end
' > "$tmp" 2>/dev/null && [ -s "$tmp" ] || exit 0
# Replace both files whole, the cache first: a reader never sees a partial
# file, and once the snapshot appears the next launch can already copy it.
cp "$tmp" "$cache.$$" && mv -f "$cache.$$" "$cache"
mv -f "$tmp" "$BANANA_CURSOR_LIMITS"
exit 0
