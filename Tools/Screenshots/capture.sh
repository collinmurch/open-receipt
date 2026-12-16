#!/bin/bash
# Captures App Store screenshots for make previews: runs the ScreenshotCapture tests on one
# simulator, staging each scenario from a receipt, and saves what they capture to a folder.
#
#   capture.sh <project> <derived-data> <receipt> <destination> <output> [test...]
#
# Each test names a StoreScreenshots test, such as testReview. With none, every one runs.
set -o pipefail

project="$1"
derived_data="$2"
receipt="$3"
destination="$4"
output="$5"
shift 5

tests=(-only-testing:ScreenshotCapture/StoreScreenshots)
if [ $# -gt 0 ]; then
  tests=()
  for test in "$@"; do tests+=("-only-testing:ScreenshotCapture/StoreScreenshots/$test"); done
fi

mkdir -p "$output"
TEST_RUNNER_SCREENSHOTS_OUTPUT="$output" \
TEST_RUNNER_SCREENSHOTS_RECEIPT="$receipt" \
  xcodebuild test \
    -project "$project" \
    -scheme Screenshots \
    -destination "$destination" \
    -derivedDataPath "$derived_data" \
    "${tests[@]}" \
    2>&1 | xcbeautify
