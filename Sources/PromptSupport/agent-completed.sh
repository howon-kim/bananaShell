# Announces a finished reply from a coding agent other than Claude, like
# claude-completed.sh: an owner-only event file the app reads within a second.
#   agent-completed.sh grok FOLDER  Grok Build Stop hook, its event on stdin
#   agent-completed.sh codex JSON   Codex notify program, its event as an argument
umask 077
pane=
case ${1:-} in
  grok)
    # Grok can run hooks in a background service shared by every terminal, so
    # its environment does not say which terminal this is. The app finds the
    # terminal from the session ID; the hook file names the folder to write to.
    case ${2:-} in /*/completions) directory=$2 ;; *) exit 0 ;; esac
    payload=$(cat)
    accept='.hook_event_name == "Stop"
      and ((.reason // "") | IN("channel_closed", "shutdown") | not)
      and ((.backgroundTasks // .background_tasks // []) | length == 0)
      and ((.sessionCrons // .session_crons // []) | length == 0)
      and ((.sessionId // .session_id // "") | test("^[A-Za-z0-9-]{1,100}$"))'
    message='.last_assistant_message // .lastAssistantMessage // ""'
    route='{session: (.sessionId // .session_id)}'
    ;;
  codex)
    # Codex runs its notify program itself, inside the terminal.
    [ -n "$BANANA_LIMITS_BASE" ] || exit 0
    payload=${2:-}
    directory="${BANANA_LIMITS_BASE%/*}/completions"
    accept='.type == "agent-turn-complete"'
    message='."last-assistant-message" // ""'
    pane=${BANANA_LIMITS_BASE##*/limits-}
    route='{pane: $pane}'
    ;;
  *) exit 0 ;;
esac
[ -x /usr/bin/jq ] || exit 0
printf '%s' "$payload" | /usr/bin/jq -e "$accept" >/dev/null 2>&1 || exit 0
mkdir -p "$directory" || exit 0
tmp=$(mktemp "$directory/.pending.XXXXXX") || exit 0
trap 'rm -f "$tmp"' EXIT
# Strip code fences and markdown markers, collapse whitespace, keep 200 characters.
summary=$(printf '%s' "$payload" | /usr/bin/jq -r "($message) | strings"'
  | gsub("```[^\n]*"; " ") | gsub("[`*_#>|]+"; "") | gsub("\\[(?<t>[^\\]]*)\\]\\([^)]*\\)"; "\(.t)")
  | gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ") | .[:200]' 2>/dev/null)
printf '%s' "$payload" | /usr/bin/jq -c --arg source "$1" --arg pane "$pane" --arg summary "$summary" --argjson timestamp "$(date +%s)" \
  "$route"' + {timestamp: $timestamp, source: $source} + (if $summary == "" then {} else {summary: $summary} end)' > "$tmp" &&
  mv "$tmp" "$tmp.json"
exit 0
