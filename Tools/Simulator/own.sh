#!/bin/bash
# Readies simulators that only make uses, at once, and prints each one's UDID when it's booted.
#
#   own.sh <name>...
#
# Each is named after the device it copies, with what it's for in parentheses, such as
# "iPhone 17 Pro (e2e)", and is made when it's first needed. They stay booted between runs.
#
# A simulator boots a whole iPhone's worth of services, which take minutes of processor time
# between them just as the work that needed the simulator starts. These simulators leave out what
# the app has nothing to do with, and turn on Reduce Motion, so screens settle at once and the
# receipts' drifting background holds still.
set -o pipefail

# launchd's names for the services left out, without com.apple. in front. Not every one can go:
# without sleepd the home screen spins trying to reach it, and without nanoregistryd, which pairs
# watches, booting and installing can wait forever. The app keeps free reads in iCloud, so without
# syncdefaultsd it can wait too, and Xcode asks gamed about each app it launches, waiting 10 seconds
# when there's no answer.
unneeded=(
  # Siri, search, and suggestions
  assistantd assistant_cdmd corespeechd corespotlightd fileindexerd generativeexperiencesd
  intelligencecontextd intelligenceflowd intelligencetasksd biomed biomesyncd parsecd peopled
  proactiveeventtrackerd searchd siri.context.service siriactionsd siriinferenced siriknowledged
  sirittsd sociallayerd spotlightknowledged spotlightknowledged.updater suggestd textunderstandingd
  # Wallpapers, widgets, and photo analysis
  PosterBoard chronod mediaanalysisd photoanalysisd
  # Other apps' services
  calaccessd carkitd dataaccess.dataaccessd email.maild financed findmy.findmylocated
  fitnesscoachingd fitnessintelligenced geod healthd homed icloudmailagent ind itunesstored
  mobiletimerd navd newsd passd remindd routined SafariBookmarksSyncAgent weatherd
  WebBookmarks.webbookmarksd
  # Advertising, experiments, family, and usage
  amsengagementd ap.adprivacyd ap.promotedcontentd appprotectiond familycircled followupd
  ManagedSettingsAgent ScreenTimeAgent ScreenTimeSettingsAgent triald UsageTrackingAgent
  # Downloads and sync
  bird cloudd jetpackassetd managedassetsd mobileassetd rapportd replicatord
)

# The fields of a simulator $2 names, as the jq filter $1 gives them.
simulator() {
  xcrun simctl list devices --json | jq -r --arg name "$2" \
    "first(.devices | to_entries[] | .key as \$runtime | .value[]
      | select(.name == \$name and .isAvailable) | $1) // empty"
}

create() {
  local name="$1" base="${1% (*}" kind
  kind="$(simulator '"\(.deviceTypeIdentifier) \($runtime)"' "$base")"
  [ -n "$kind" ] || { echo "No simulator is named $base." >&2; return 69; }
  # shellcheck disable=SC2086 # kind is a device type and a runtime.
  xcrun simctl create "$name" $kind || return $?
  echo "Created the $name simulator." >&2
}

boot() {
  xcrun simctl boot "$1" 2>/dev/null
  xcrun simctl bootstatus "$1" -b >/dev/null
}

# Turns off the services above and turns on any others it once turned off. launchd remembers, but
# only acts on it as it boots.
slim() {
  local udid="$1" off changes
  off="$(xcrun simctl spawn "$udid" launchctl print-disabled user/foreground |
    sed -nE 's/.*"com\.apple\.(.+)" => disabled.*/\1/p' | sort)" || return $?
  changes="$(comm -3 <(printf '%s\n' "${unneeded[@]}" | sort) <(echo "$off") |
    sed -E 's/^\t(.+)/enable user\/foreground\/com.apple.\1/; t
      s/^(.+)/disable user\/foreground\/com.apple.\1/')"
  [ -n "$changes" ] || return 0
  xargs -P 8 -L 1 xcrun simctl spawn "$udid" launchctl <<<"$changes" || return $?
  axe settings set --reduce-motion on --udid "$udid" >/dev/null || return $?
  xcrun simctl shutdown "$udid" && boot "$udid"
}

ready() {
  local udid
  udid="$(simulator .udid "$1")"
  [ -n "$udid" ] || udid="$(create "$1")" || return $?
  boot "$udid" && slim "$udid" && echo "$udid"
}

for name in "$@"; do
  ready "$name" &
  readying+=($!)
done
for pid in "${readying[@]}"; do wait "$pid" || exit $?; done
