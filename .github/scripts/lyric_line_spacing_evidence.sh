#!/usr/bin/env bash
set -euo pipefail
lane=${EVIDENCE_LANE:?Missing emulator lane}
report=build/reports/lyric-spacing-evidence
mkdir -p "$report"
package=moe.ouom.neriplayer.debug
instrumentation=$package.test/moe.ouom.neriplayer.testing.NeriPlayerInstrumentationTestRunner
storage=/sdcard/Android/data/$package/files
lyrics=moe.ouom.neriplayer.ui.screen.lyrics.LyricsScreenPortraitLayoutTest
advanced=moe.ouom.neriplayer.ui.component.lyrics.AdvancedLyricsRenderingInteractionTest
settings=moe.ouom.neriplayer.ui.screen.tab.settings.appearance.LyricLineSpacingSettingsTest

collect() {
  while IFS= read -r screenshot; do
    [[ -n "$screenshot" ]] && adb pull "$screenshot" "$report/"
  done < <(adb shell "find '$storage' -maxdepth 1 -name '$lane-*.png'" 2>/dev/null | tr -d '\r')
}
trap collect EXIT

adb shell settings put global hide_error_dialogs 1
adb shell settings put global heads_up_notifications_enabled 0
adb shell settings --user 0 put secure anr_show_background 0
adb shell settings --user 0 put secure immersive_mode_confirmations confirmed
adb shell input keyevent 82
adb shell am start -W -a android.settings.SETTINGS
adb shell am force-stop --user 0 com.google.android.apps.nexuslauncher
adb shell am force-stop --user 0 com.google.android.googlesdksetup
adb shell wm size | tee "$report/device-size.txt"
adb shell wm density | tee -a "$report/device-size.txt"
adb install -r -t "$(find apks -name app-debug.apk -print -quit)"
adb install -r -t "$(find apks -name app-debug-androidTest.apk -print -quit)"

run_tests() {
  local stage=$1 filter=$2 count=$3 log="$report/$1.txt"
  adb shell am instrument -w -r -e class "$filter" -e capturePrefix "$lane" "$instrumentation" | tr -d '\r' | tee "$log"
  grep -Eq "^OK \\($count tests?\\)" "$log"
  if grep -Eq 'FAILURES!!!|INSTRUMENTATION_FAILED|INSTRUMENTATION_STATUS_CODE: -[34]' "$log"; then return 1; fi
}

physical=$(adb shell wm size | tr -d '\r' | sed -n 's/^Physical size: //p')
portrait=0
landscape=1
if (( ${physical%x*} > ${physical#*x} )); then
  portrait=1
  landscape=0
fi
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation "$portrait"
sleep 2
if [[ $lane == phone ]]; then
  test_filter="$lyrics#phonePortraitLineSpacingKeepsLyricAndPlaybackPanelsVisible,$settings#sliderShowsAndCommitsTheConfiguredSpacing,$advanced#lineSpacingKeepsTheSameFocusedRowAtItsViewportAnchor,$advanced#lineSpacingAlsoChangesWrappedSyncedLineBaselines,$advanced#lineSpacingAddsLeadingInsideWrappedKaraokeText,$advanced#lineSpacingChangesKaraokeRowPadding,$advanced#lineSpacingChangesSyncedRowPadding"
  run_tests phone "$test_filter" 7
  expected=10
else
  run_tests tablet-portrait "$lyrics#tabletPortraitLineSpacingKeepsLyricAndPlaybackPanelsVisible" 1
  adb shell settings put system user_rotation "$landscape"
  sleep 2
  run_tests tablet-landscape "$lyrics#tabletLandscapeLineSpacingKeepsLyricAndPlaybackPanelsVisible" 1
  expected=12
fi
collect
trap - EXIT
count=$(find "$report" -maxdepth 1 -name '*.png' | wc -l)
test "$count" -eq "$expected"
echo "Captured $count screenshots on $lane"
