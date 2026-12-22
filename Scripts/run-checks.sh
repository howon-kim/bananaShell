#!/bin/bash
# Compiles and runs the standalone checks in Tests/ that need no Xcode build products.
# Usage: Scripts/run-checks.sh [check-name ...]   (default: all listed below)
set -euo pipefail
cd "$(dirname "$0")/.."

out=$(mktemp -d "${TMPDIR:-/tmp}/banana-checks.XXXXXX")
trap 'rm -rf "$out"' EXIT

zstd_include=Vendor/BananaZstd/Sources/BananaZstd/include
zstd_object="$out/zstddeclib.o"

# Not run here: checks that link SwiftTerm from the Xcode build (AutomationTerminal,
# PersistentTerminal, TerminalComposition, TerminalScrollback, TerminalSelection,
# ThemeMarketplace), APIKeyStore (uses the keychain), AutomationInputWait, WorkspacePerformance (a benchmark), and
# ActivityBoard and SSHKeyGeneration, whose source lists no longer compile on their own.
#
# name|sources (the check file is added automatically)|extra swiftc flags
checks=(
  "BrowserTapeChecks|Sources/BrowserAutomation.swift|"
  "BrowserPointerChecks|Sources/BrowserAutomation.swift|"
  "BrowserRunHostChecks|Sources/BrowserAutomation.swift|"
  "BrowserMonitorChecks|Sources/BrowserAutomation.swift Sources/BrowserMonitor.swift|"
  "ActivityGridChecks|Sources/ActivityBoards.swift|"
  "ClaudeCompletionChecks|Sources/ClaudeCompletion.swift Sources/SuiteFont.swift|"
  "ClaudeLimitsChecks|Sources/ClaudeLimits.swift|"
  "PersistentPaneChecks|Sources/PersistentTerminal.swift|"
  "TerminalStatusPollerChecks|Sources/PersistentTerminal.swift|"
  "PromptEngineChecks|Sources/PromptEngine.swift|"
  "TerminalSlotChecks|Sources/TerminalSlots.swift|"
  "ForegroundProgramChecks|Sources/ForegroundProgram.swift|"
  "GazeMathChecks|Sources/GazeMath.swift|"
  "ProcessResourcesChecks|Sources/ProcessResources.swift|"
  "ExtensionCatalogChecks|Sources/ExtensionCatalog.swift|zstd"
)

selected=(${1+"$@"})
failed=()
for entry in "${checks[@]}"; do
  IFS='|' read -r name sources extra <<<"$entry"
  if ((${#selected[@]})) && [[ ! " ${selected[*]-} " == *" $name "* ]]; then continue; fi
  flags=()
  if [[ $extra == zstd ]]; then
    [[ -f $zstd_object ]] || clang -c -O2 -I "$zstd_include" Vendor/BananaZstd/Sources/BananaZstd/zstddeclib.c -o "$zstd_object"
    flags=(-I "$zstd_include" "$zstd_object")
  fi
  echo "::group::$name"
  # shellcheck disable=SC2086
  if swiftc -parse-as-library ${flags[@]+"${flags[@]}"} $sources "Tests/$name.swift" -o "$out/$name" && "$out/$name"; then
    echo "::endgroup::"
    echo "PASS $name"
  else
    echo "::endgroup::"
    echo "FAIL $name"
    failed+=("$name")
  fi
done

for check in claude_completion_checks.py agent_completion_checks.py cursor_usage_checks.py xcode_quick_build_checks.py; do
  echo "::group::$check"
  if python3 "Tests/$check"; then
    echo "::endgroup::"
    echo "PASS $check"
  else
    echo "::endgroup::"
    echo "FAIL $check"
    failed+=("$check")
  fi
done

if ((${#failed[@]})); then
  echo "Failed: ${failed[*]}"
  exit 1
fi
echo "All checks passed."
