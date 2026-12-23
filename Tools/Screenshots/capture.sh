#!/bin/bash
# Captures App Store screenshots for make previews. The app stages every shot itself in one launch,
# as App/ScreenshotTour.swift says, and this takes each picture when the app asks for it.
#
#   capture.sh <app> <receipt> <output> <device-state> <tag> <shot>...
#
# iPhone's shots go to <output>. iPhone Duo gets those the App Store shows for it too, folded on its
# cover display in <output>/duo-folded, then flat with its inner display in landscape, where the app
# shows two panes, in <output>/duo-unfolded. The two run at once, on simulators make keeps for this,
# named with <tag>, such as "iPhone Duo (previews)".
set -o pipefail

app="$1"
receipt="$2"
output="$3"
device_state="$4"
iphone="iPhone 17 Pro Max ($5)"
duo="iPhone Duo ($5)"
shift 5

# The header, search, and paywall art is iPhone's alone.
duo_shots=" library reading split requests share "

# Runs the rest of its arguments on simulator $1, with the app installed, then shuts it down.
on_simulator() {
  local simulator status
  simulator="$(Tools/Simulator/own.sh "$1")" || return $?
  shift
  xcrun simctl install "$simulator" "$app" && "$@" "$simulator"
  status=$?
  xcrun simctl shutdown "$simulator"
  return $status
}

# Tours the shots, separated by commas, on a display of a simulator, saving them to a folder.
tour() {
  local shots="$1" folder="$2" display="$3" simulator="$4" line picture finished=""
  mkdir -p "$folder"
  while read -r line; do
    case "$line" in
      "capture "*)
        picture="${line#capture }"
        # The app goes on once the picture is there, so it's moved into place whole.
        xcrun simctl io "$simulator" screenshot --type=png --display="$display" \
          "$picture.partial" </dev/null >/dev/null 2>&1 &&
          mv "$picture.partial" "$picture" || break
        ;;
      done) finished=1 ;;
    esac
  done < <(xcrun simctl launch --console --terminate-running-process "$simulator" \
    com.collinmurch.open-receipt \
    -ScreenshotTour "$shots" -ScreenshotOutput "$folder" -ScreenshotReceipt "$receipt" \
    -groupShareIncludesEveryBreakdown YES 2>"$folder/tour.log" </dev/null)
  if [ -z "$finished" ]; then
    echo "The tour of $shots stopped after ${picture:-launching}. What the app logged:" >&2
    tail -5 "$folder/tour.log" >&2
    return 70
  fi
  rm -f "$folder/tour.log"
}

tour_duo() {
  local shots="$1" simulator="$2" pass hinge folder display
  for pass in "0 duo-folded 1" "180 duo-unfolded 3"; do
    read -r hinge folder display <<<"$pass"
    xcrun simctl spawn "$simulator" "$device_state" hinge "$hinge" &&
      xcrun simctl spawn "$simulator" "$device_state" orientation portrait &&
      tour "$shots" "$output/$folder" "$display" "$simulator" || return $?
  done
}

join() { local IFS=,; echo "$*"; }

for shot in "$@"; do
  case "$duo_shots" in *" $shot "*) for_duo+=("$shot") ;; esac
done
if [ ${#for_duo[@]} -gt 0 ]; then
  on_simulator "$duo" tour_duo "$(join "${for_duo[@]}")" &
  duo_pid=$!
fi
on_simulator "$iphone" tour "$(join "$@")" "$output" internal
status=$?
[ -z "$duo_pid" ] || wait "$duo_pid" || status=$?
exit $status
