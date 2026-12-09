#!/bin/bash
# Acts on the app in a booted simulator for make sim and make drive. Every command takes the
# simulator's UDID first. Elements are found by what they say rather than by coordinates or refs,
# so a step reads the way a person would describe it.
#
#   drive.sh <udid> tree [filter]     Prints the screen, one element per line.
#   drive.sh <udid> tap <text>        Taps the element <text> names, waiting for it to appear.
#   drive.sh <udid> wait <text>       Waits for an element <text> names to appear.
#   drive.sh <udid> type <text>       Types into the focused field.
#   drive.sh <udid> posture <closed|tabletop|open>
#   drive.sh <udid> settle            Waits for the screen to stop changing.
#   drive.sh <udid> front <pid>       Waits for the app with this pid to come to the front.
#   drive.sh <udid> display           Prints iPhone Duo's posture and active display.
#   drive.sh <udid> shot <path>       Saves a screenshot.
set -o pipefail

udid="$1"
command="$2"
shift 2

# How long tap and wait look for their element before giving up.
timeout_seconds=10

# The element types that act when tapped. Anything else, such as text, only labels them.
CONTROLS='["Button","TextField","SecureTextField","SearchField","Slider","Switch","Toggle",
  "CheckBox","Cell","Link","PopUpButton","Tab","Stepper","Picker","SegmentedControl"]'

# jq naming an element on one line: its role, label, value, and identifier.
NAME='(.type | if . == "StaticText" then "text"
    else gsub("(?<a>[a-z])(?<b>[A-Z])"; "\(.a)-\(.b)") | ascii_downcase end) as $role
  | [.label,
      (if .value != "" and .value != .label then "= \(.value)" else empty end),
      (if .id != "" and .id != .label then "#\(.id)" else empty end),
      (if .enabled then empty else "(disabled)" end),
      (if .visible then empty else "(off screen)" end)]
  | map(select(. != "")) | join("  ")
  | "\($role)\(" " * ([16 - ($role | length), 1] | max))\(.)"'

# The screen, one element per line as JSON. A control's children are its parts, which it reads
# as one label, so they aren't listed apart from it.
elements() {
  axe describe-ui --udid "$udid" | jq -c --argjson controls "$CONTROLS" '
    .[0] as $app
    | ($app.children[0].frame // $app.frame) as $screen
    | def is_control: .type as $type | $controls | index($type) != null;
      def walk_elements: if is_control then . else ., (.children[]? | walk_elements) end;
      [$app.children[]? | walk_elements]
    | map({
        type, label: (.AXLabel // "" | tostring), value: (.AXValue // "" | tostring),
        id: (.AXUniqueId // "" | tostring),
        x: (.frame.x + .frame.width / 2), y: (.frame.y + .frame.height / 2),
        control: is_control, enabled: (.enabled != false)
      })
    | map(select(.label != "" or .value != "" or .id != ""))
    | map(select(.label | test("^(Vertical|Horizontal) scroll bar") | not))
    | map(.visible = (.x >= $screen.x and .x <= $screen.x + $screen.width
        and .y >= $screen.y and .y <= $screen.y + $screen.height))
    | .[]'
}

# The elements <text> names best, as a JSON array. Controls come before text, then an exact
# label, value, or identifier before one that starts with <text>, then one that contains it,
# ignoring case.
matches() {
  elements | jq -sc --arg text "$1" '
    ($text | ascii_downcase) as $lower
    | map(. + {rank: (([.label, .value] | map(ascii_downcase)) as $names
        | if .label == $text or .value == $text or .id == $text then 0
        elif any($names[]; startswith($lower)) then 1
        elif any($names[]; contains($lower)) then 2
        else null end)})
    | map(select(.rank != null) | .order = [(if .control then 0 else 1 end), .rank])
    | if length == 0 then []
      else (map(.order) | min) as $best | map(select(.order == $best)) end'
}

describe() {
  jq -r ".[] | \"  \" + ($NAME)"
}

# Prints the one element <text> names as JSON, waiting for it to appear on screen.
find_one() {
  local text="$1" found deadline=$((SECONDS + timeout_seconds))
  while :; do
    found="$(matches "$text")" || return 70
    case "$(jq length <<<"$found")" in
      0) ;;
      1) if [ "$(jq '.[0].visible' <<<"$found")" = true ]; then
           jq -c '.[0]' <<<"$found"
           return
         fi ;;
      *) echo "'$text' names more than one element. Name one more fully:" >&2
         describe <<<"$found" >&2
         return 65 ;;
    esac
    if [ $SECONDS -ge $deadline ]; then
      if [ "$(jq length <<<"$found")" = 1 ]; then
        echo "'$text' is off screen. Scroll to it first, as with do='gesture scroll-down'." >&2
      else
        echo "Nothing on screen matches '$text' after ${timeout_seconds}s. Its controls:" >&2
        elements | jq -sc 'map(select(.control and .visible))' | describe >&2
      fi
      return 65
    fi
    sleep 0.25
  done
}

screen_state() {
  axe describe-ui --agent --udid "$udid" | grep -oE '"(pid|screenHash)":"?[^",]+' | tr -d '\n'
}

case "$command" in
  tree)
    # A group without a label only lays others out, so a person doesn't see it.
    elements | jq -r "select(.type != \"Group\" or .label != \"\") | $NAME" \
      | if [ -n "$1" ]; then
          grep -iE -- "$1" || { echo "Nothing on screen matches '$1'." >&2; exit 1; }
        else cat; fi
    ;;
  tap)
    element="$(find_one "$1")" || exit $?
    if [ "$(jq '.enabled' <<<"$element")" = false ]; then
      echo "'$1' is disabled." >&2
      exit 65
    fi
    axe tap -x "$(jq '.x' <<<"$element")" -y "$(jq '.y' <<<"$element")" --udid "$udid" \
      >/dev/null || exit $?
    echo "Tapped $(jq -r "$NAME" <<<"$element" | tr -s ' ')"
    ;;
  wait)
    deadline=$((SECONDS + timeout_seconds))
    until [ "$(matches "$1" | jq 'map(select(.visible)) | length')" -gt 0 ]; do
      if [ $SECONDS -ge $deadline ]; then
        echo "'$1' never appeared in ${timeout_seconds}s." >&2
        exit 65
      fi
      sleep 0.25
    done
    ;;
  type)
    # Typing with no field focused does nothing and still succeeds, so it must change the screen.
    before="$(screen_state)"
    axe type "$1" --udid "$udid" >/dev/null || exit $?
    for _ in $(seq 8); do
      [ "$(screen_state)" != "$before" ] && { echo "Typed \"$1\""; exit 0; }
      sleep 0.25
    done
    echo "Typing \"$1\" changed nothing on screen. Tap a field to focus it first." >&2
    exit 65
    ;;
  posture)
    axe hinge set "$1" --udid "$udid" >/dev/null || exit $?
    ;;
  settle)
    # Waits up to 5 seconds for the frontmost app and its screen to stop changing.
    previous=""
    for _ in $(seq 20); do
      current="$(screen_state)"
      [ -n "$current" ] && [ "$current" = "$previous" ] && exit 0
      previous="$current"
      sleep 0.25
    done
    echo "The screen was still changing after 5s, so what follows may catch it mid-change." >&2
    ;;
  front)
    for _ in $(seq 60); do
      screen_state | grep -q "\"pid\":$1\"" && exit 0
      sleep 0.25
    done
    echo "The app never came to the front." >&2
    exit 70
    ;;
  display)
    # Only iPhone Duo has a hinge, so other devices print nothing.
    axe displays --udid "$udid" | awk '
      /^Hinge/ { posture = $NF }
      /^Active/ { display = $2; orientation = $NF }
      END { if (posture) print posture ", " display " display in " orientation }'
    ;;
  shot)
    mkdir -p "$(dirname "$1")"
    output="$(axe screenshot --udid "$udid" --output "$1" 2>&1)" || { echo "$output" >&2; exit 70; }
    echo "Saved $1"
    ;;
  *)
    echo "Unknown command $command." >&2
    exit 64
    ;;
esac
