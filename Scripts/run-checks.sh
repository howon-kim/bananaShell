#!/bin/bash
# Compiles and runs the standalone checks in Tests/.
# Usage: Scripts/run-checks.sh [check-name ...]   (default: all listed below)
# Checks marked swiftterm link SwiftTerm.o and its module from an Xcode build, found in
# SWIFTTERM_PRODUCTS (default: the Debug products of build/DerivedData, where CI builds).
# Without that build they are skipped, unless SWIFTTERM_PRODUCTS is set, which makes them fail.
set -euo pipefail
cd "$(dirname "$0")/.."

out=$(mktemp -d "${TMPDIR:-/tmp}/banana-checks.XXXXXX")
trap 'rm -rf "$out"' EXIT

zstd_include=Vendor/BananaZstd/Sources/BananaZstd/include
zstd_object="$out/zstddeclib.o"
swiftterm_products=${SWIFTTERM_PRODUCTS:-build/DerivedData/Build/Products/Debug}

# Not run here: APIKeyStore (uses the keychain), WorkspacePerformance (a benchmark), and
# ActivityBoard and AutomationTerminal, whose source lists no longer compile on their own.
#
# name|sources (the check file is added automatically)|extra: zstd or swiftterm
checks=(
  "BrowserTapeChecks|Sources/BrowserAutomation.swift|"
  "BrowserPointerChecks|Sources/BrowserAutomation.swift|"
  "BrowserRunHostChecks|Sources/BrowserAutomation.swift|"
  "BrowserMonitorChecks|Sources/BrowserAutomation.swift Sources/BrowserMonitor.swift|"
  "ActivityGridChecks|Sources/ActivityBoards.swift|"
  "ClaudeCompletionChecks|Sources/ClaudeCompletion.swift Sources/BananaTypography.swift|"
  "ClaudeLimitsChecks|Sources/ClaudeLimits.swift|"
  "PersistentPaneChecks|Sources/PersistentTerminal.swift|"
  "TerminalStatusPollerChecks|Sources/PersistentTerminal.swift|"
  "PromptEngineChecks|Sources/PromptEngine.swift|"
  "TerminalSlotChecks|Sources/TerminalSlots.swift|"
  "ForegroundProgramChecks|Sources/ForegroundProgram.swift|"
  "GazeMathChecks|Sources/GazeMath.swift|"
  "ProcessResourcesChecks|Sources/ProcessResources.swift|"
  "ExtensionCatalogChecks|Sources/ExtensionCatalog.swift|zstd"
  "SSHKeyGenerationChecks|Sources/SSHKeys.swift|"
  "TerminalCompositionChecks|Sources/TerminalComposition.swift|swiftterm"
  "TerminalSelectionChecks|Sources/TerminalComposition.swift|swiftterm"
  "TerminalScrollbackChecks|Sources/TerminalComposition.swift Sources/PersistentTerminal.swift|swiftterm"
  "PersistentTerminalChecks|Sources/PersistentTerminal.swift|swiftterm"
  "ThemeMarketplaceChecks|Sources/ThemeMarketplace.swift|swiftterm"
  "AutomationInputWaitChecks|Sources/Recording.swift Sources/TerminalComposition.swift|swiftterm"
)

selected=(${1+"$@"})
failed=()
skipped=()
for entry in "${checks[@]}"; do
  IFS='|' read -r name sources extra <<<"$entry"
  if ((${#selected[@]})) && [[ ! " ${selected[*]-} " == *" $name "* ]]; then continue; fi
  flags=()
  if [[ $extra == zstd ]]; then
    [[ -f $zstd_object ]] || clang -c -O2 -I "$zstd_include" Vendor/BananaZstd/Sources/BananaZstd/zstddeclib.c -o "$zstd_object"
    flags=(-I "$zstd_include" "$zstd_object")
  elif [[ $extra == swiftterm ]]; then
    if [[ ! -f $swiftterm_products/SwiftTerm.o ]]; then
      if [[ -n ${SWIFTTERM_PRODUCTS-} ]]; then
        echo "FAIL $name: no SwiftTerm.o in $swiftterm_products"
        failed+=("$name")
      else
        echo "SKIP $name: build the Xcode project or set SWIFTTERM_PRODUCTS"
        skipped+=("$name")
      fi
      continue
    fi
    flags=(-I "$swiftterm_products" "$swiftterm_products/SwiftTerm.o")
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

for check in claude_completion_checks.py agent_completion_checks.py cursor_usage_checks.py xcode_quick_build_checks.py typography_checks.py; do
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

if ((${#skipped[@]})); then echo "Skipped: ${skipped[*]}"; fi
if ((${#failed[@]})); then
  echo "Failed: ${failed[*]}"
  exit 1
fi
echo "All checks passed."
