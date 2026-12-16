#!/bin/bash
# Runs the stories for make e2e, a share of them on each of several simulators at once, and
# lists them as they end. Xcode runs a bundle's Swift Testing tests in one runner, on one
# simulator, so each share gets an xcodebuild of its own. Their results are merged into
# <e2e>/results.xcresult.
#
#   run.sh <project> <derived data> <e2e> <simulator> < shares
#
# Each line of shares holds one simulator's -only-testing: arguments, as story-map begin prints
# them. The first share runs on <simulator>, and each after it on a copy named with its number,
# such as "iPhone 17 Pro (e2e 2)", made when it's first needed.
set -o pipefail

project="$1"
derived_data="$2"
e2e="$3"
simulator="$4"

shares=()
while read -r share; do [ -n "$share" ] && shares+=("$share"); done
[ ${#shares[@]} -gt 0 ] || exit 0

# The simulator for share n: the stories' own, then copies of it.
name() {
  if [ "$1" -eq 1 ]; then echo "$simulator"; else echo "${simulator%)} $1)"; fi
}

for n in $(seq 2 ${#shares[@]}); do
  copy="$(name "$n")"
  xcrun simctl list devices --json |
    jq -e --arg name "$copy" '[.devices[][] | select(.name == $name and .isAvailable)] | length > 0' \
      >/dev/null && continue
  kind="$(xcrun simctl list devices --json | jq -r --arg name "$simulator" \
    'first(.devices | to_entries[] | .key as $runtime | .value[]
      | select(.name == $name and .isAvailable) | "\(.deviceTypeIdentifier) \($runtime)") // empty')"
  [ -n "$kind" ] || { echo "No simulator is named $simulator." >&2; exit 69; }
  # shellcheck disable=SC2086 # kind is a device type and a runtime.
  xcrun simctl create "$copy" $kind >/dev/null || exit $?
  echo "Created the $copy simulator for stories." >&2
done

destination() { echo "platform=iOS Simulator,name=$(name "$1"),OS=latest"; }

xcodebuild build-for-testing \
  -project "$project" \
  -scheme Stories \
  -destination "$(destination 1)" \
  -derivedDataPath "$derived_data" \
  -enableCodeCoverage YES \
  2>&1 | xcbeautify --quieter --is-ci --disable-logging || exit $?

# The runner reports an empty XCTest run beside the stories, and each share's results, which
# are merged once every share ends.
quiet="/^Test Suite '/d; /^Executed [0-9]* tests*, /d; /Test session results:/d"

rm -rf "$e2e"/results*.xcresult
mkdir -p "$e2e"
pids=()
for n in $(seq 1 ${#shares[@]}); do
  # shellcheck disable=SC2086 # A share is a list of arguments.
  xcodebuild test-without-building \
    -project "$project" \
    -scheme Stories \
    -destination "$(destination "$n")" \
    -derivedDataPath "$derived_data" \
    -resultBundlePath "$e2e/results-$n.xcresult" \
    -enableCodeCoverage YES \
    ${shares[$((n - 1))]} \
    2>&1 | xcbeautify --quieter --is-ci --disable-logging | sed -l "$quiet" &
  pids+=($!)
done
status=0
for pid in "${pids[@]}"; do wait "$pid" || status=$?; done

bundles=("$e2e"/results-*.xcresult)
if [ ${#bundles[@]} -eq 1 ]; then
  mv "${bundles[0]}" "$e2e/results.xcresult"
elif [ -e "${bundles[0]}" ]; then
  xcrun xcresulttool merge "${bundles[@]}" --output-path "$e2e/results.xcresult" >/dev/null &&
    rm -rf "${bundles[@]}"
fi
exit $status
