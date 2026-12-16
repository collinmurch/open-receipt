#!/bin/bash
# The house rules swift-format can't see, which `make lint` checks after it. Whoever breaks one, a
# person or an agent, reads only its message, so each says what to do instead.
#
# Usage: Tools/Lint/rules.sh [fixtures directory]
set -uo pipefail
cd "$(dirname "$0")/../.."

fixtures=${1:-Fixtures/Receipts}
failed=0

# forbid <Perl pattern> <message> <path>...: reports each line of a Swift file under the paths that
# matches, untracked files included. A path starting with ! is left out.
forbid() {
  local pattern=$1 message=$2 path
  shift 2
  local pathspecs=()
  for path in "$@"; do
    case $path in
      !*) pathspecs+=(":(exclude)${path#!}") ;;
      *.swift) pathspecs+=("$path") ;;
      *) pathspecs+=(":(glob)$path/**/*.swift") ;;
    esac
  done
  local matches status file line text
  matches=$(git grep --untracked -nP "$pattern" -- "${pathspecs[@]}")
  status=$?
  # git grep exits 1 when nothing matches, and above that when the rule itself is broken.
  if [ "$status" -gt 1 ]; then
    echo "Tools/Lint/rules.sh: error: couldn't check $pattern" >&2
    failed=1
  fi
  [ -n "$matches" ] || return 0
  while IFS=: read -r file line text; do
    printf '%s:%s: error: %s\n    %s\n' "$file" "$line" "$message" "${text#"${text%%[![:space:]]*}"}" >&2
    failed=1
  done <<< "$matches"
}

# Whatever reaches the real world is named .live, or privateCloudCompute for the model.
forbid '\.live\b|\bprivateCloudCompute\b' \
  'Tests never reach the real world. Build services with AppServices.testing, and read with a scripted ReceiptParsingClient or ReceiptModel.' \
  Tests
forbid ':\s*[\w.]+\s*=\s*\.(?:live|privateCloudCompute)\b' \
  'A default that reaches the real world is used without anyone choosing it. Make the argument required, and pass .live where the app starts.' \
  Sources App Tools

forbid '\bimport\s+XCTest\b|\bXCT(?:estCase|Assert\w*|Unwrap|Fail|Skip\w*|estExpectation|Waiter)\b' \
  'Tests are written in Swift Testing: a suite is a struct, or a class to clean up in deinit, with @Test functions that check with #expect and #require. UI tests import XCUIAutomation.' \
  Tests Tools/Screenshots/Capture

found='Find controls by what they say, as VoiceOver reads them, and wait for them to appear, so there are no sleeps or accessibility identifiers.'
forbid 'sleep\(|matching\(identifier:' "$found" Tests/Stories
forbid 'accessibilityIdentifier' "$found" Sources App Tests/Stories

forbid '#(?:if|elseif)\b.*\bDEBUG\b' \
  'Debug and Release behave the same. Decide at runtime with BuildChannel, and read what make passes at launch through LaunchArguments. App/ holds what only Debug builds launch into.' \
  Sources '!Sources/Services/BuildChannel.swift' '!Sources/Services/PurchaseClient.swift' \
  '!Sources/Utilities/LaunchArguments.swift'

forbid 'try\?\s*await\s+Task\.sleep' \
  'This wait carries on after it is cancelled, as when its view goes away. Use Task.pause(for:), which says whether it finished.' \
  Sources App

# whole-foods-1 stands for "whole foods", "Whole-Foods", or "WHOLEFOODS".
if [ -d "$fixtures" ]; then
  merchants=$(for fixture in "$fixtures"/*/; do basename "$fixture"; done |
    sed -E 's/-[0-9]+$//' | sort -u | sed 's/-/[\\W_]?/g' | paste -sd '|' -)
  forbid "(?i)\\b(?:$merchants)\\b" \
    'Recognition works from the images alone, so the parser never mentions a fixture'"'"'s merchant.' \
    Sources/ReceiptKit
fi

exit $failed
