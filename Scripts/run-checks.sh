#!/bin/bash
# Compiles and runs the standalone checks in Tests/.
# Usage: Scripts/run-checks.sh [check-name ...]   (default: all listed below)
# Checks marked swiftterm link SwiftTerm.o and its module from an Xcode build, found in
# SWIFTTERM_PRODUCTS (default: the Debug products of build/DerivedData, where CI builds).
# Without that build they are skipped, unless SWIFTTERM_PRODUCTS is set, which makes them fail.
# The Activity board check also needs BananaUI from the same folder and compiles every
# app source except main.swift and Updates.swift, which the check replaces.
set -euo pipefail
cd "$(dirname "$0")/.."

out=$(mktemp -d "${TMPDIR:-/tmp}/banana-checks.XXXXXX")
trap 'rm -rf "$out"' EXIT

zstd_include=Vendor/BananaZstd/Sources/BananaZstd/include
zstd_object="$out/zstddeclib.o"
swiftterm_products=${SWIFTTERM_PRODUCTS:-build/DerivedData/Build/Products/Debug}

# Not run here: WorkspacePerformance (a benchmark). APIKeyStore writes only disposable
# entries to the keychain, under fresh service names.
#
# name|sources (the check file is added automatically)|extra: zstd or swiftterm
checks=(
  "ActivityGridChecks|Sources/ActivityBoards.swift|"
  "BananaCommandChecks|Sources/BananaCommand.swift|"
  "ClaudeCompletionChecks|Sources/ClaudeCompletion.swift Sources/BananaTypography.swift|"
  "FinishedTerminalsChecks|Sources/FinishedTerminals.swift Sources/ClaudeCompletion.swift Sources/BananaTypography.swift|"
  "RetiredAutomationsChecks|Sources/RetiredAutomations.swift|"
  "ClaudeLimitsChecks|Sources/ClaudeLimits.swift|"
  "PersistentPaneChecks|Sources/PersistentTerminal.swift|"
  "TerminalStatusPollerChecks|Sources/PersistentTerminal.swift|"
  "PromptEngineChecks|Sources/PromptEngine.swift|"
  "TerminalSlotChecks|Sources/TerminalSlots.swift|"
  "ForegroundProgramChecks|Sources/ForegroundProgram.swift|"
  "GitBranchesChecks|Sources/GitBranches.swift|"
  "GazeMathChecks|Sources/GazeMath.swift|"
  "ProcessResourcesChecks|Sources/ProcessResources.swift|"
  "ExtensionCatalogChecks|Sources/ExtensionCatalog.swift|zstd"
  "SSHKeyGenerationChecks|Sources/SSHKeys.swift|"
  "APIKeyStoreChecks|Sources/APIKeyStore.swift|"
  "ActivityBoardChecks||app"
  "TerminalCompositionChecks|Sources/TerminalComposition.swift|swiftterm"
  "TerminalSelectionChecks|Sources/TerminalComposition.swift|swiftterm"
  "TerminalScrollbackChecks|Sources/TerminalComposition.swift Sources/PersistentTerminal.swift|swiftterm"
  "PersistentTerminalChecks|Sources/PersistentTerminal.swift|swiftterm"
  "ThemeMarketplaceChecks|Sources/ThemeMarketplace.swift|swiftterm"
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
  elif [[ $extra == swiftterm || $extra == app ]]; then
    if [[ ! -f $swiftterm_products/SwiftTerm.o || ( $extra == app && ! -e $swiftterm_products/BananaUI.swiftmodule ) ]]; then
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
    if [[ $extra == app ]]; then
      [[ -f $zstd_object ]] || clang -c -O2 -I "$zstd_include" Vendor/BananaZstd/Sources/BananaZstd/zstddeclib.c -o "$zstd_object"
      flags+=(-I "$zstd_include" "$zstd_object" "$swiftterm_products/BananaUI.o")
      sources=$(echo Sources/*.swift | tr ' ' '\n' | grep -vxE 'Sources/(main|Updates)\.swift' | tr '\n' ' ')
    fi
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

# Every Swift check must be listed above or named here, so a new one can't be forgotten.
unlisted=()
for file in Tests/*Checks.swift; do
  name=$(basename "$file" .swift)
  listed=0
  for entry in "${checks[@]}"; do [[ ${entry%%|*} == "$name" ]] && listed=1; done
  [[ $name == WorkspacePerformanceChecks ]] || ((listed)) || unlisted+=("$name")
done
if ((${#unlisted[@]})); then
  echo "Not registered in Scripts/run-checks.sh: ${unlisted[*]}"
  exit 1
fi

if ((${#skipped[@]})); then echo "Skipped: ${skipped[*]}"; fi
if ((${#failed[@]})); then
  echo "Failed: ${failed[*]}"
  exit 1
fi
echo "All checks passed."
