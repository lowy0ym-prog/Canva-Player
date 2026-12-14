#!/usr/bin/env bash
# Runs inside the Android emulator. Fails on crashes, on files that don't open, and saves screenshots.
PKG=com.canvaplayer.app
OUT=shots; mkdir -p $OUT
shot() { adb exec-out screencap -p > "$OUT/$1.png"; }
fail=0
# hold a finger on a control, take a screenshot of its pressed look, then cancel (so nothing is clicked)
hold() { # $1 = text|desc  $2 = label  $3 = shot name
  local kind=center; [ "$1" = desc ] && kind=centerdesc
  local P; P=$(python3 ci/ui.py $kind "$2") || { echo "::error::cannot press '$2' (not on screen)"; fail=1; return; }
  local X=${P% *} Y=${P#* }
  adb shell input motionevent DOWN $X $Y; sleep 0.7; shot "$3"
  adb shell input motionevent CANCEL $X $Y; sleep 0.6
}
sel() { python3 ci/ui.py "$@" || { echo "::error::check failed: $*"; fail=1; }; }
adb install -r app.apk || exit 1
adb shell mkdir -p /sdcard/Download /sdcard/Documents/Notes
for i in 1 2 3 4 5 6; do adb shell mkdir -p /sdcard/Download; adb push ci-samples/. /sdcard/Download/ && break; sleep 10; done
adb shell cp /sdcard/Download/github-git-cheat-sheet.md /sdcard/Documents/Notes/
mkdir -p bulk; for i in $(seq 1 60); do printf "# Note $i\n\nSome text for file $i.\n- one\n- two\n" > bulk/note-$i.md; printf "a,b,c\n$i,2,3\n" > bulk/table-$i.csv; done
for i in 1 2 3 4 5 6; do adb shell mkdir -p /sdcard/Documents; adb push bulk /sdcard/Documents/Bulk && break; sleep 10; done
adb shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow
adb shell input keyevent KEYCODE_HOME
adb logcat -c
adb shell am start -n $PKG/.MainActivity; sleep 10

# give Favorites and Recent something to show: heart two files, open two files
prep() {
  adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 3
  python3 ci/ui.py text "Folders"; sleep 2
  python3 ci/ui.py text "Documents / Bulk" || { echo "::error::prep cannot open Bulk"; fail=1; }; sleep 3
  adb shell input tap 458 808; sleep 0.6; adb shell input tap 967 808; sleep 0.8; shot P_01_hearts
  adb shell input tap 380 1000; sleep 3; adb shell input keyevent KEYCODE_BACK; sleep 1.5
  adb shell input tap 790 1000; sleep 3; adb shell input keyevent KEYCODE_BACK; sleep 1.5
  adb shell input keyevent KEYCODE_BACK; sleep 1
}
prep

tour() { # $1 = prefix
  adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 3
  python3 ci/ui.py text "Folders"; sleep 2; shot ${1}01_folders
  python3 ci/ui.py text "Documents / Bulk" || { echo "::error::cannot open Bulk"; fail=1; }; sleep 3; shot ${1}02_folder_open_top
  adb shell input swipe 540 1500 540 1250 900; sleep 0.4; shot ${1}03_slow_scroll_title_follows
  adb shell input swipe 540 1700 540 400 500 & sleep 0.35; shot ${1}04_fast_scroll_thumb; wait; sleep 1.5; shot ${1}05_thumb_and_bubble_stay
  # drag the thumb with a finger: it must sit exactly under the finger
  adb shell input motionevent DOWN 1062 600; adb shell input motionevent MOVE 1062 1100; sleep 0.4; shot ${1}06_thumb_drag
  adb shell input motionevent UP 1062 1100; sleep 1
  adb shell input keyevent KEYCODE_BACK; sleep 1
  python3 ci/ui.py text "All"; sleep 6
  adb shell input swipe 540 1700 540 700 1200 & sleep 0.8; shot ${1}07_all_scrolling; wait; sleep 2; shot ${1}08_all_bubble_with_ball
  python3 ci/ui.py text "Favorites"; sleep 2; shot ${1}09_favorites
  python3 ci/ui.py text "Recent"; sleep 2; shot ${1}10_recent
  python3 ci/ui.py text "Browse all files"; sleep 2
}
tour L_
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Download/github-git-cheat-sheet.md -t text/markdown >/dev/null
sleep 5; python3 ci/ui.py text "GOT IT"; sleep 4; shot L_11_viewer_hint
adb shell input swipe 540 2300 540 1600 250; sleep 1; shot L_12_viewer_buttons_back
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell cmd uimode night yes; sleep 3
tour D_
adb shell cmd uimode night no
adb shell settings put system accelerometer_rotation 0
adb shell wm user-rotation lock 1 2>/dev/null
adb shell settings put system user_rotation 1; sleep 4
adb shell am start -n $PKG/.MainActivity >/dev/null; sleep 3
python3 ci/ui.py text "Folders"; sleep 2; shot R_01_land_folders
python3 ci/ui.py text "All"; sleep 4; shot R_02_land_all
adb shell input swipe 1200 900 1200 300 900 & sleep 0.5; shot R_03_land_all_scrolling; wait; sleep 0.8
python3 ci/ui.py text "Favorites"; sleep 2; shot R_04_land_favorites
python3 ci/ui.py text "Recent"; sleep 2; shot R_05_land_recent
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Download/github-git-cheat-sheet.md -t text/markdown >/dev/null
sleep 5; python3 ci/ui.py text "GOT IT"; sleep 4; shot R_06_land_viewer
adb shell input swipe 1200 1078 1200 800 250; sleep 1; shot R_07_land_viewer_buttons_back
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell wm user-rotation free 2>/dev/null
adb shell settings put system user_rotation 0; sleep 2
if adb logcat -d | grep -A12 "FATAL EXCEPTION" | grep -q "$PKG"; then
  echo "::error::App crashed"; adb logcat -d | grep -B2 -A25 "FATAL EXCEPTION" | head -80; fail=1
fi
adb logcat -d > $OUT/logcat.txt
exit $fail
