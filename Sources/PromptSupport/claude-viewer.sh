# Sourced by the Claude hooks. A session Claude moved to its background service
# inherits the environment of whichever terminal started that service, not the
# one showing the session. Claude's session list names the job each interactive
# process displays, and the tmux session that process runs in.
# Sets viewer_pid and viewer_pane (lowercase), or fails when no terminal shows it.
banana_claude_viewer() {
  viewer_pid= viewer_pane=
  job=${CLAUDE_JOB_DIR##*/}
  [ -n "$job" ] || return 1
  for file in "${CLAUDE_JOB_DIR%/jobs/*}"/sessions/*.json; do
    viewer=$(/usr/bin/jq -r --arg job "$job" 'select(.parkedJobId == $job) | "\(.pid) \(.tmux // "")"' "$file" 2>/dev/null)
    case $viewer in *" banana-"*) ;; *) continue ;; esac
    # Skip entries left behind by a process that has ended.
    kill -0 "${viewer%% *}" 2>/dev/null || continue
    viewer_pid=${viewer%% *}
    viewer_pane=${viewer#* banana-}
    viewer_pane=${viewer_pane%%:*}
    return 0
  done
  return 1
}
