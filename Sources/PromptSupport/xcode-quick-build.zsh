# Loaded by bananaShell after the user's .zshrc.
if command -v xb >/dev/null 2>&1; then return 0; fi

typeset -g _banana_xcode_script="${${(%):-%x}:a:h}/xcode-open-workspaces.applescript"

function _banana_xcode_query {
  /usr/bin/osascript "$_banana_xcode_script" "$@"
}

function _banana_xcode_device_snapshot {
  /usr/bin/osascript -l JavaScript "${_banana_xcode_script:h}/xcode-devices.js"
}

function xb {
  emulate -L zsh
  local mode=${1:-menu}
  case $mode in
    -h|--help)
      cat <<'HELP'
Usage: xb                         Manage open Xcode projects in this terminal
       xb list                    List open Xcode projects and workspaces
       xb devices                 Show booted simulators and physical Xcode devices
       xb run NUMBER|PATH         Run one open project in Xcode
       xb build NUMBER|PATH|all   Build the selected project or every open project
       xb here [-project PATH | -workspace PATH] [-scheme NAME]
          [-configuration NAME] [-destination SPEC] [-derivedDataPath PATH]
          [--cache] [--timing] [--update-packages]

Open projects use the scheme and destination selected in their Xcode windows.
Use ↑/↓ to select, Enter to run, b to build, a to build all, d for devices, r to refresh, or q to quit.

xb here builds the nearest Xcode workspace or project using xcodebuild.
  --cache            Enable Xcode compilation caching (Xcode 26+).
  --timing           Include Xcode's timing summary for individual build tasks.
  --update-packages  Allow Xcode to check remote Swift package updates.
HELP
      return ;;
    here) shift; _banana_xcode_build_here "$@"; return $? ;;
    devices) _banana_xcode_show_devices; return $? ;;
    -*) _banana_xcode_build_here "$@"; return $? ;;
    menu|list) ;;
    run|build)
      if (( $# != 2 )); then
        print -ru2 -- "xb: Choose a project for xb $mode. Run xb --help for usage."
        return 2
      fi ;;
    *) print -ru2 -- "xb: Unknown command $mode. Run xb --help for usage."; return 2 ;;
  esac
  if [[ $mode == menu && ( ! -t 0 || ! -t 1 || $TERM == dumb ) ]]; then mode=list; fi

  local payload workspace name choice action selected_workspace index failures target_index refresh=1
  local -a fields workspaces targets reply
  local -A names schemes destinations results
  while true; do
    if (( refresh )); then
      payload=$(_banana_xcode_query list) || return $?
      workspaces=() names=() schemes=() destinations=()
      if [[ -n $payload ]]; then
        payload=${payload%$'\0'}
        fields=("${(@0)payload}")
        if (( ${#fields} % 4 )); then
          print -ru2 -- 'xb: Could not read the open Xcode projects.'
          return 2
        fi
        for (( index = 1; index <= ${#fields}; index += 4 )); do
          workspace=${fields[index]}
          workspaces+=("$workspace")
          names[$workspace]=${fields[index+1]}
          schemes[$workspace]=${fields[index+2]}
          destinations[$workspace]=${fields[index+3]}
        done
        workspaces=("${(@ou)workspaces}")
      fi
      refresh=0
    fi

    if [[ $mode == list ]]; then
      if (( ${#workspaces} )); then
        print -r -- 'Open in Xcode'
        for (( index = 1; index <= ${#workspaces}; index++ )); do
          workspace=${workspaces[index]}
          printf '  %d  %s%s\n' "$index" "${(V)names[$workspace]}" "${results[$workspace]:+  [$results[$workspace]]}"
          printf '     %s  ·  %s\n' "${(V)schemes[$workspace]:-No scheme selected}" "${(V)destinations[$workspace]:-Destination unavailable}"
          printf '     %s\n' "${(V)workspace}"
        done
      else
        print -r -- 'No open Xcode projects or workspaces.'
      fi
      return 0
    fi

    action=$mode choice=${2-}
    if [[ $mode == menu ]]; then
      _banana_xcode_pick "$selected_workspace" || return 0
      action=$reply[1] selected_workspace=$reply[2]
      case $action in
        refresh) refresh=1; continue ;;
        devices) _banana_xcode_show_devices picker; continue ;;
        build-all) action=build choice=all ;;
        *) choice=$selected_workspace ;;
      esac
    fi

    targets=()
    if [[ $action == build && $choice == all ]]; then
      targets=("${workspaces[@]}")
    else
      for (( index = 1; index <= ${#workspaces}; index++ )); do
        workspace=${workspaces[index]}
        if [[ $choice == "$index" || $choice == "$workspace" ]]; then
          targets=("$workspace")
          break
        fi
      done
    fi
    if (( ! ${#targets} )); then
      print -ru2 -- 'xb: Choose an open project number or path. Run xb list to see what is open.'
      [[ $mode != menu ]] && return 2
      continue
    fi

    failures=0 target_index=0
    for workspace in "${targets[@]}"; do
      (( target_index += 1 ))
      name=${names[$workspace]}
      if _banana_xcode_open_action "$action" "$workspace" "$name" "$target_index" "${#targets}"; then
        if [[ $mode == menu ]]; then results[$workspace]='Build succeeded'; fi
      else
        if [[ $mode == menu ]]; then results[$workspace]='Build failed'; fi
        (( failures += 1 ))
      fi
    done
    if [[ $choice == all ]]; then
      printf 'xb: %d succeeded, %d failed\n' "$(( ${#targets} - failures ))" "$failures"
    fi
    [[ $mode != menu ]] && return $(( failures != 0 ))
    print
  done
}

# Uses xb's workspace snapshot. reply holds the action and the highlighted workspace path.
function _banana_xcode_pick {
  local -i count=${#workspaces} selected=1 first=1 drawn=0
  local -i index last width height visible content_width name_width target_width
  local -i show_heading show_details show_rule split_footer
  local -i drawn_width drawn_height distance run_status update_run=0
  local workspace row key action marker project target details folder
  local erase run_output
  local indent='  ' gap='   ' accent bold muted reset marker_style name_style target_style
  if [[ -z ${NO_COLOR-} ]]; then
    accent=$'\e[96m' bold=$'\e[1m' muted=$'\e[2m' reset=$'\e[0m'
  fi
  local -a lines drawn_lines
  local -A project_labels label_counts
  local movement='↑↓ Move   ↵ Run   d Devices' shortcuts='b Build   a Build all   r Refresh' exit_hint='Esc Quit'
  local controls="$movement$gap$shortcuts$gap$exit_hint"
  for (( index = 1; index <= count; index++ )); do
    workspace=$workspaces[index]
    project=${names[$workspace]}
    project=${project%.xcodeproj}
    project=${project%.xcworkspace}
    project=${project:-${workspace:t}}
    project_labels[$workspace]=$project
    label_counts[$project]=$(( ${label_counts[$project]:-0} + 1 ))
    [[ $workspace == "$1" ]] && selected=$index
  done

  {
    while true; do
      width=$(( COLUMNS > 1 ? COLUMNS - 1 : 79 ))
      (( width > 76 )) && width=76
      height=$(( LINES > 0 ? LINES : 24 ))
      indent='  '
      (( width < 27 )) && indent=''
      content_width=$(( width - ${#indent} ))
      target_width=$(( content_width >= 34 ? content_width / 3 : 0 ))
      name_width=$(( content_width - 2 - (target_width ? target_width + ${#gap} : 0) ))
      (( name_width < 1 )) && name_width=1

      show_heading=$(( height >= 5 ))
      show_details=$(( count > 0 && height >= 7 ))
      show_rule=$(( height >= 8 ))
      split_footer=$(( count > 0 && height >= 7 && content_width < ${#controls} ))
      visible=$(( height - 2 - show_heading - show_details - show_rule - split_footer ))
      (( visible < 1 )) && visible=1
      if (( selected < first )); then first=$selected; fi
      if (( selected >= first + visible )); then first=$(( selected - visible + 1 )); fi
      last=$(( count < first + visible ? count : first + visible - 1 ))

      lines=()
      row='Run in Xcode'
      (( show_heading )) && lines+=("$indent$bold$accent${(mr:$content_width:)row}$reset")
      for (( index = first; index <= last; index++ )); do
        workspace=$workspaces[index]
        project=${project_labels[$workspace]}
        (( ${label_counts[$project]} > 1 )) && project=${names[$workspace]}
        target=${destinations[$workspace]:-Destination unavailable}
        if [[ -z ${destinations[$workspace]} ]] && (( target_width > 0 && target_width < ${#target} )); then
          target='Unavailable'
        fi
        project=${(V)project}
        target=${(V)target}
        marker='  ' marker_style='' name_style='' target_style=$muted
        if (( index == selected )); then
          marker='❯ ' marker_style=$accent name_style=$bold target_style=$reset
        fi
        row="$indent$marker_style$marker$reset"
        if (( target_width )); then
          row+="$name_style${(mr:$name_width:)project}$reset$gap$target_style${(mr:$target_width:)target}$reset"
        else
          project+=" · $target"
          row+="$name_style${(mr:$name_width:)project}$reset"
        fi
        lines+=("$row")
      done
      workspace=${workspaces[selected]-}
      if (( ! count )); then
        row='No open Xcode projects or workspaces.'
        lines+=("$indent${(mr:$content_width:)row}")
      elif (( show_details )); then
        details="  Scheme  ${(V)schemes[$workspace]:-Unavailable}"
        if (( ! target_width )); then
          details="  ${(V)destinations[$workspace]:-Destination unavailable}"
        fi
        project=${project_labels[$workspace]}
        if (( ${label_counts[$project]} > 1 )); then
          folder=${workspace:h}
          folder=${folder/#$HOME/\~}
          details="  Folder  ${(V)folder}"
        fi
        [[ -n ${results[$workspace]} ]] && details+="   ·   ${results[$workspace]}"
        lines+=("$indent$muted${(mr:$content_width:)details}$reset")
      fi
      row=''
      (( show_rule )) && lines+=("$indent$muted${(l:$content_width::─:)row}$reset")
      if (( ! count )); then
        row="d Devices${gap}r Refresh$gap$exit_hint"
      elif (( split_footer )); then
        row="$movement$gap$exit_hint"
        (( ${#row} > content_width )) && row='↑↓  ↵ Run  d Devices  Esc'
        lines+=("$indent$muted${(mr:$content_width:)row}$reset")
        row=$shortcuts
        (( ${#row} > content_width )) && row='b Build  a All  r Refresh'
      else
        row=$controls
      fi
      lines+=("$indent$muted${(mr:$content_width:)row}$reset")

      if (( update_run && drawn == ${#lines} && drawn_width == width && drawn_height == height )) && [[ -z $run_output ]]; then
        # The cursor is one line below the picker. Leave unchanged rows visible.
        for (( index = 1; index <= drawn; index++ )); do
          [[ ${lines[index]} == "${drawn_lines[index]}" ]] && continue
          distance=$(( drawn - index + 1 ))
          printf '\r\e[%dA%s\e[K\r\e[%dB' "$distance" "${lines[index]}" "$distance"
        done
      else
        erase=''
        if (( drawn )); then printf -v erase '\r\e[%dA\e[J' "$drawn"; fi
        printf '%s%s%s\n' "$erase" "${run_output:+$run_output$'\n'}" "${(F)lines}"
        run_output=''
      fi
      drawn=${#lines}
      drawn_lines=("${lines[@]}")
      drawn_width=$width drawn_height=$height
      update_run=0

      _banana_xcode_read_key || return 1
      case $key in
        $'\e[A'|$'\eOA') (( selected > 1 )) && (( selected -= 1 )); continue ;;
        $'\e[B'|$'\eOB') (( selected < count )) && (( selected += 1 )); continue ;;
        q|$'\x04') return 1 ;;
        r) action=refresh ;;
        d) action=devices ;;
        $'\n'|$'\r')
          [[ -n $workspace ]] || continue
          # Keep the picker visible while Xcode accepts the request.
          if [[ -t 2 ]]; then
            run_output=$(_banana_xcode_open_action run "$workspace" "${names[$workspace]}" 2>&1)
          else
            run_output=$(_banana_xcode_open_action run "$workspace" "${names[$workspace]}")
          fi
          run_status=$?
          if (( run_status == 0 )); then results[$workspace]='Run requested'
          else results[$workspace]='Run failed'; fi
          update_run=1
          continue ;;
        b) action=build ;;
        a) action=build-all ;;
        *) continue ;;
      esac
      [[ -z $workspace && $action != (refresh|devices) ]] && continue
      reply=("$action" "$workspace")
      return 0
    done
  } always {
    if (( drawn )); then printf '\r\e[%dA\e[J' "$drawn"; fi
  }
}

# Use the caller's key variable for both terminal pickers.
function _banana_xcode_read_key {
  local prefix suffix
  read -rs -k 1 key || return 1
  if [[ $key == $'\e' ]]; then
    read -rs -k 1 -t 0.15 prefix || return 1
    key=''
    if [[ $prefix == '[' || $prefix == O ]] && read -rs -k 1 -t 0.15 suffix; then
      key=$'\e'"$prefix$suffix"
    fi
  fi
}

# Build display rows from independent simulator and physical-device results.
function _banana_xcode_device_rows {
  local payload name os state row
  local simulator_status=unavailable device_status=unavailable
  local -a fields simulators devices
  local -i index
  if payload=$(_banana_xcode_device_snapshot 2>/dev/null) && [[ -n $payload ]]; then
    payload=${payload%$'\0'}
    fields=("${(@0)payload}")
    if (( ${#fields} >= 4 && ${#fields} % 4 == 0 )) && [[ ${fields[1]} == status ]]; then
      simulator_status=${fields[2]} device_status=${fields[3]}
      for (( index = 5; index <= ${#fields}; index += 4 )); do
        name=${fields[index+1]} os=${fields[index+2]} state=${fields[index+3]}
        printf -v row '  %-12s  %s%s' "${(V)state}" "${(V)name}" "${os:+  ·  ${(V)os}}"
        case ${fields[index]} in
          simulator) simulators+=("$row") ;;
          device) devices+=("$row") ;;
        esac
      done
    fi
  fi
  if [[ $simulator_status != ok ]]; then simulators=('  Simulator status unavailable.')
  elif (( ! ${#simulators} )); then simulators=('  None booted.'); fi
  if [[ $device_status != ok ]]; then devices=('  Physical device status unavailable.')
  elif (( ! ${#devices} )); then devices=('  No devices reported by Xcode.'); fi
  reply=('Booted simulators' "${simulators[@]}" '' 'Physical devices' "${devices[@]}")
}

function _banana_xcode_show_devices {
  local title='Xcode Devices'
  local -a reply
  if [[ ${1-} != picker ]]; then
    _banana_xcode_device_rows
    print -r -l -- "$title" "${reply[@]}"
    return
  fi

  local key row footer accent bold muted reset style
  local -i index drawn=0 refresh=1 first=1 last width height capacity max_first
  if [[ -z ${NO_COLOR-} ]]; then
    accent=$'\e[96m' bold=$'\e[1m' muted=$'\e[2m' reset=$'\e[0m'
  fi
  {
    while true; do
      if (( drawn )); then printf '\r\e[%dA\e[J' "$drawn"; drawn=0; fi
      if (( refresh )); then
        print -r -- '  Reading Xcode devices…'
        drawn=1
        _banana_xcode_device_rows
        printf '\r\e[1A\e[J'
        drawn=0 refresh=0
      fi
      width=$(( COLUMNS > 3 ? COLUMNS - 3 : 77 ))
      (( width > 74 )) && width=74
      height=$(( LINES > 0 ? LINES : 24 ))
      capacity=$(( height > 3 ? height - 3 : 1 ))
      max_first=$(( ${#reply} > capacity ? ${#reply} - capacity + 1 : 1 ))
      (( first > max_first )) && first=$max_first
      last=$(( ${#reply} < first + capacity ? ${#reply} : first + capacity - 1 ))
      printf '  %s%s%s%s\n' "$accent" "$bold" "${(mr:$width:)title}" "$reset"
      drawn=1
      for (( index = first; index <= last; index++ )); do
        row=${reply[index]}
        style=''
        case $row in 'Booted simulators'|'Physical devices') style=$bold ;; esac
        printf '  %s%s%s\n' "$style" "${(mr:$width:)row}" "$reset"
        (( drawn += 1 ))
      done
      footer='r Refresh   Esc Back'
      if (( max_first > 1 )); then footer="↑↓ Scroll   $footer"; fi
      if (( ${#footer} > width )); then footer='↑↓  r Refresh  Esc Back'; fi
      printf '  %s%s%s\n' "$muted" "${(mr:$width:)footer}" "$reset"
      (( drawn += 1 ))
      _banana_xcode_read_key || return 0
      case $key in
        $'\e[A'|$'\eOA') (( first > 1 )) && (( first -= 1 )) ;;
        $'\e[B'|$'\eOB') (( first < max_first )) && (( first += 1 )) ;;
        r) refresh=1 ;;
        q|$'\x04') return 0 ;;
      esac
    done
  } always {
    if (( drawn )); then printf '\r\e[%dA\e[J' "$drawn"; fi
  }
}

# Keep the progress job in the interactive shell so an interrupt can clean it up.
# The native result is assigned to the caller's response.
function _banana_xcode_build_with_progress {
  setopt localoptions no_bg_nice no_monitor
  local temp_parent=${TMPDIR:-/tmp} folder
  if ! folder=$(/usr/bin/mktemp -d "${temp_parent:a}/banana-xcode-progress.XXXXXX"); then
    response=$(_banana_xcode_query build "$1")
    return $?
  fi
  local -i progress_pid=0 query_status
  {
    : > "$folder/status"
    _banana_xcode_render_build_progress "$folder/status" "$2" "$3" "$4" >&2 &
    progress_pid=$!
    response=$(_banana_xcode_query build "$1" "$folder/status" 2> "$folder/errors")
    query_status=$?
  } always {
    if (( progress_pid )); then
      kill "$progress_pid" 2>/dev/null
      wait "$progress_pid" 2>/dev/null
      printf '\r\e[K' >&2
    fi
    if [[ -s "$folder/errors" ]]; then /bin/cat "$folder/errors" >&2; fi
    /bin/rm -rf -- "$folder"
  }
  return "$query_status"
}

function _banana_xcode_render_build_progress {
  local progress_file=$1 project=$2 position='' native_status phase clock row accent reset
  local -i frame=1 elapsed width
  local -a spinner=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
  (( $4 > 1 )) && position="[$3/$4]  "
  if [[ -z ${NO_COLOR-} ]]; then accent=$'\e[96m' reset=$'\e[0m'; fi
  local -i has_zselect=0
  zmodload zsh/zselect 2>/dev/null && has_zselect=1
  while true; do
    native_status=$(<"$progress_file")
    case $native_status in
      queued) phase='Queued' ;;
      running) phase='Building' ;;
      *) phase='Waiting for Xcode' ;;
    esac
    elapsed=$SECONDS
    printf -v clock '%02d:%02d' "$(( elapsed / 60 ))" "$(( elapsed % 60 ))"
    row="${position}${phase}  ·  ${clock}  ·  ${(V)project}"
    width=$(( COLUMNS > 3 ? COLUMNS - 3 : 77 ))
    printf '\r\e[K%s%s%s %s' "$accent" "$spinner[frame]" "$reset" "${(mr:$width:)row}"
    frame=$(( frame % ${#spinner} + 1 ))
    if (( has_zselect )); then zselect -t 25; else /bin/sleep 0.25; fi
  done
}

function _banana_xcode_open_action {
  local -F SECONDS=0
  local action=$1 workspace=$2 name=$3 response outcome log
  local -i query_status
  if [[ $action == build && -t 1 && -t 2 && $TERM != dumb ]]; then
    printf '\n'
    _banana_xcode_build_with_progress "$workspace" "$name" "$4" "$5"
    query_status=$?
  else
    if [[ $action == build ]]; then
      printf '\nxb: Building %s in Xcode…\n' "${(V)name}"
    fi
    response=$(_banana_xcode_query "$action" "$workspace")
    query_status=$?
  fi
  if (( query_status )); then
    printf 'xb: %s failed (%.2fs)\n' "${(V)name}" "$SECONDS" >&2
    return 1
  fi
  outcome=${response%%$'\0'*}
  log=${${response#*$'\0'}%$'\0'}
  [[ -n $log ]] && print -r -- "$log"
  case $outcome in
    requested) return 0 ;;
    succeeded)
      if [[ $action == build ]]; then printf 'xb: %s succeeded (%.2fs)\n' "${(V)name}" "$SECONDS"; fi ;;
    cancelled|failed)
      printf 'xb: %s %s (%.2fs)\n' "${(V)name}" "$outcome" "$SECONDS" >&2
      return 1 ;;
    *) print -ru2 -- 'xb: Could not read the Xcode result.'; return 1 ;;
  esac
}

function _banana_xcode_build_here {
  local -F SECONDS=0
  local selector container scheme directory container_name
  local -a build_args candidates package_args=(-skipPackageUpdates)

  while (( $# )); do
    case $1 in
      -h|--help) xb --help; return ;;
      -project|-workspace|-scheme|-configuration|-destination|-derivedDataPath)
        if [[ -z ${2-} || $2 == -* ]]; then
          print -ru2 -- "xb: $1 requires a value."
          return 2
        fi
        case $1 in
          -project|-workspace)
            if [[ -n $selector ]]; then
              print -ru2 -- 'xb: Pass one -project or -workspace.'
              return 2
            fi
            selector=$1 container=$2 ;;
          -scheme) scheme=$2 ;;
          *) build_args+=("$1" "$2") ;;
        esac
        shift 2 ;;
      --cache) build_args+=(COMPILATION_CACHE_ENABLE_CACHING=YES); shift ;;
      --timing) build_args+=(-showBuildTimingSummary); shift ;;
      --update-packages) package_args=(); shift ;;
      *) print -ru2 -- "xb: Unknown option $1. Run xb --help for usage."; return 2 ;;
    esac
  done

  if [[ -n $selector && ! -d $container ]]; then
    print -ru2 -- "xb: No Xcode bundle at $container."
    return 2
  fi
  directory=${PWD:A}
  while [[ -z $container ]]; do
    # The workspace inside a .xcodeproj is Xcode's internal project data.
    if [[ $directory != *.xcodeproj && $directory != *.xcworkspace ]]; then
      selector=-workspace
      candidates=("$directory"/*.xcworkspace(N-/))
      if (( ! ${#candidates} )); then
        selector=-project
        candidates=("$directory"/*.xcodeproj(N-/))
      fi
      if (( ${#candidates} > 1 )); then
        print -ru2 -- "xb: Multiple Xcode bundles in $directory. Choose one with $selector:"
        printf '  %s\n' "${candidates[@]:t}" >&2
        return 2
      fi
      container=${candidates[1]-}
    fi
    [[ -n $container || $directory == / ]] && break
    directory=${directory:h}
  done
  if [[ -z $container ]]; then
    print -ru2 -- 'xb: No Xcode project or workspace found. Run from its folder or pass -project or -workspace.'
    return 2
  fi

  container=${container:a}
  container_name=${container:t:r}
  if [[ -z $scheme && -f "$container/xcshareddata/xcschemes/$container_name.xcscheme" ]]; then
    scheme=$container_name
  fi
  if [[ -z $scheme ]]; then
    local json scheme_key=${selector#-}.schemes scheme_count index candidate
    json=$(command xcodebuild "$selector" "$container" "${package_args[@]}" -list -json) || return $?
    if ! scheme_count=$(/usr/bin/plutil -extract "$scheme_key" raw -expect array -o - - <<< "$json" 2>/dev/null); then
      print -ru2 -- 'xb: Could not read Xcode schemes. Pass -scheme to select one explicitly.'
      return 2
    fi
    candidates=()
    for (( index = 0; index < scheme_count; index++ )); do
      candidate=$(/usr/bin/plutil -extract "$scheme_key.$index" raw -expect string -o - - <<< "$json") || return 2
      candidates+=("$candidate")
      if [[ $candidate == "$container_name" || $scheme_count == 1 ]]; then
        scheme=$candidate
        break
      fi
    done
    if [[ -z $scheme ]]; then
      if (( scheme_count == 0 )); then
        print -ru2 -- "xb: No build schemes found in ${container:t}."
      else
        print -ru2 -- 'xb: Choose a scheme with -scheme:'
        printf '  %s\n' "${candidates[@]}" >&2
      fi
      return 2
    fi
  fi

  printf 'xb: Building %s (%s)\n' "$scheme" "${container:t}"
  if command xcodebuild "$selector" "$container" -scheme "$scheme" "${package_args[@]}" "${build_args[@]}" build; then
    printf 'xb: Build succeeded (%.2fs)\n' "$SECONDS"
  else
    local build_status=$?
    printf 'xb: Build failed (%.2fs, exit %d)\n' "$SECONDS" "$build_status" >&2
    return "$build_status"
  fi
}
