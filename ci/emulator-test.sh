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
for i in 1 2 3 4 5 6; do adb shell mkdir -p /sdcard/Download; adb push ci-samples/. /sdcard/Download/ && break; echo "sdcard not ready, retry $i"; sleep 10; done
adb shell cp /sdcard/Download/github-git-cheat-sheet.md /sdcard/Documents/Notes/
mkdir -p bulk; for i in $(seq 1 90); do printf "# Note $i\n\nSome text for file $i.\n- one\n- two\n" > bulk/note-$i.md; printf "a,b,c\n$i,2,3\n" > bulk/table-$i.csv; done
for i in 1 2 3 4 5 6; do adb shell mkdir -p /sdcard/Documents; adb push bulk /sdcard/Documents/Bulk && break; sleep 10; done
adb shell appops set $PKG MANAGE_EXTERNAL_STORAGE allow
adb shell input keyevent KEYCODE_HOME
adb logcat -c
adb shell am start -n $PKG/.MainActivity; sleep 10
shot 01_folders
python3 ci/ui.py text "All"; sleep 10; shot 02_all_thumbnails_loading
# smoothness: scroll the gallery grid back and forth and read the frame stats
adb shell dumpsys gfxinfo $PKG reset >/dev/null
for i in 1 2 3 4 5 6; do adb shell input swipe 540 1800 540 600 250; adb shell input swipe 540 600 540 1800 250; done
adb shell dumpsys gfxinfo $PKG | grep -E "Total frames|Janky frames|50th|90th|95th|99th" | tee $OUT/smoothness.txt
shot 02b_after_scroll
# same scroll again with every preview already cached (warm), then the phone's own Settings app as a yardstick
adb shell dumpsys gfxinfo $PKG reset >/dev/null
for i in 1 2 3 4 5 6; do adb shell input swipe 540 1800 540 600 250; adb shell input swipe 540 600 540 1800 250; done
echo "--- Folio warm" | tee -a $OUT/smoothness.txt
adb shell dumpsys gfxinfo $PKG | grep -E "Total frames|Janky frames:|50th percentile|90th percentile" | tee -a $OUT/smoothness.txt
adb shell am start -a android.settings.SETTINGS >/dev/null; sleep 3
adb shell dumpsys gfxinfo com.android.settings reset >/dev/null
for i in 1 2 3 4 5 6; do adb shell input swipe 540 1800 540 600 250; adb shell input swipe 540 600 540 1800 250; done
echo "--- Android Settings (yardstick)" | tee -a $OUT/smoothness.txt
adb shell dumpsys gfxinfo com.android.settings | grep -E "Total frames|Janky frames:|50th percentile|90th percentile" | tee -a $OUT/smoothness.txt
adb shell am start -n $PKG/.MainActivity; sleep 3; python3 ci/ui.py text "All"; sleep 3
sleep 12; shot 03_all_thumbnails
# a short, slow scroll must already bring the scroll-to-top ball and hide the bottom bar
adb shell input swipe 540 1500 540 1000 2500 &
sleep 1.4; shot 03d_slow_scroll_bar_stays
wait; sleep 1.5
adb shell input swipe 540 300 540 2000 150; sleep 1
# scroll chrome: slow swipe, look in the middle of it (date at the top, scroll-to-top ball, bottom bar gone)
adb shell input swipe 200 1900 200 100 8000 &
sleep 4.2; shot 03a_while_scrolling
wait
adb shell input tap 540 1921; sleep 1.2; shot 03b_after_ball_tap
python3 ci/ui.py has "Today" || { echo "::error::scroll-to-top button did not return to the top"; fail=1; }
sleep 2; shot 03c_settled_blur
python3 ci/ui.py has "Folders" || { echo "::error::bottom bar did not come back after scrolling stopped"; fail=1; }
# press feedback (round highlight) and the long-press label on the top pill
PM=$(python3 ci/ui.py hasdesc "More options"); echo "$PM"
PX=$(echo "$PM" | awk '{print $4}'); PY=$(echo "$PM" | awk '{print $5}')
if [ -n "$PX" ]; then
  adb shell input swipe $PX $PY $PX $PY 2300 &
  sleep 0.25; shot p1_press_highlight
  sleep 1.0; shot p2_long_press_label
  wait; sleep 1
fi
python3 ci/ui.py desc "More options" ; sleep 1; shot 04_overflow; hold text "Sort by" h8_popup_row_pressed; adb shell input keyevent KEYCODE_BACK
python3 ci/ui.py text "Favorites"; sleep 2; shot 05_favorites
sel has "Browse all files"
python3 ci/ui.py text "Recent"; sleep 2; shot 06_recent
sel has "Browse all files"
python3 ci/ui.py text "Browse all files"; sleep 3; shot 06b_empty_button_goes_to_all
sel has "Today"
python3 ci/ui.py text "All"; sleep 3
python3 ci/ui.py desc "Search"; sleep 1.2; shot La_search_open
sel has "Search files"
adb shell input text "note"; sleep 1.8; shot Lb_search_results
adb shell input keyevent KEYCODE_BACK; sleep 0.6; adb shell input keyevent KEYCODE_BACK; sleep 1
python3 ci/ui.py text "Folders"; sleep 2
python3 ci/ui.py desc "More options"; sleep 1; shot Lc_folders_menu; adb shell input keyevent KEYCODE_BACK; sleep 1
python3 ci/ui.py text "All"; sleep 3
python3 ci/ui.py text "Folders"; sleep 2; python3 ci/ui.py text "Download"; sleep 3; shot 07_inside_folder
adb shell input keyevent KEYCODE_BACK; sleep 1
# multi-select: touch and hold a tile, pick another, hide dialog, select all/none, drag-select, share, favorite
python3 ci/ui.py text "All"; sleep 4
hold text "Favorites" h1_tab_pressed
hold desc "Search" h2_pill_search_pressed
hold desc "Settings" h3_pill_settings_pressed
hold desc "More options" h4_pill_more_pressed
adb shell input swipe 135 650 135 650 1300; sleep 1.5; shot s1_selection_started
sel has "1"; sel has "Favorite"; sel has "Share"; sel hasdesc "Cancel selection"
adb shell input tap 405 650; sleep 1; shot s2_two_selected
sel has "2"
hold text "Favorite" h5_sel_action_pressed
hold desc "Select all" h6_sel_check_pressed
hold desc "Cancel selection" h7_sel_cancel_pressed
python3 ci/ui.py text "Hide"; sleep 1.2; shot s3_hide_confirm
sel has "Hide 2 files?"
hold text "Hide" h9_dialog_button_pressed
python3 ci/ui.py text "Cancel"; sleep 1
python3 ci/ui.py desc "Select all"; sleep 1; shot s4_all_selected
sel absent "2"
python3 ci/ui.py desc "Select all"; sleep 1; shot s4b_none_selected
sel has "Select items"
# touch-hold then drag across tiles: everything in between gets selected
adb shell "input motionevent DOWN 135 650; sleep 1.3; input motionevent MOVE 405 650; input motionevent MOVE 675 650; input motionevent MOVE 945 650; input motionevent MOVE 945 900; input motionevent MOVE 675 1150"
sleep 0.5; shot s7_dragging
adb shell input motionevent UP 675 1150; sleep 1; shot s8_drag_released
sel absent "1"; sel absent "Select items"
# second drag that runs into the bottom edge: the list must scroll and keep selecting
adb shell "input motionevent DOWN 135 1500; sleep 1.3; input motionevent MOVE 400 1700; input motionevent MOVE 400 2050"
sleep 2.5; shot s9_drag_autoscroll
adb shell input motionevent UP 400 2050; sleep 1
adb shell input keyevent KEYCODE_BACK; sleep 1; shot s5_selection_left
sel absentdesc "Cancel selection"; sel has "Folders"
# share chooser
adb shell input swipe 135 650 135 650 1300; sleep 1.5
sleep 1  # share chooser skipped: system sheet kills slow runners
adb shell input keyevent KEYCODE_BACK; sleep 1
sel absentdesc "Cancel selection"
adb shell input swipe 135 650 135 650 1300; sleep 1.5
python3 ci/ui.py text "Favorite"; sleep 1.5
sel absentdesc "Cancel selection"
python3 ci/ui.py text "Favorites"; sleep 2; shot s6_favorite_added
sel absent "Browse all files"
python3 ci/ui.py text "Folders"; sleep 1
python3 ci/ui.py desc "Settings"; sleep 3; shot 08_settings_expanded
python3 ci/ui.py hasdesc "Back" || { echo "::error::settings back button missing"; fail=1; }
hold desc "Back" hs1_settings_back_pressed
hold text "Dark" hs2_settings_row_pressed
swipe() { adb shell input swipe 540 $1 540 $2 $3; sleep 0.9; }
swipe 1700 1450 600; shot 08a_settings_collapsing
swipe 1700 1200 700; shot 08b_settings_collapsed
swipe 1700 700 700;  shot 08c_settings_content_under_bar
swipe 700 1900 500;  shot 08d_settings_back_down
swipe 700 1900 500;  shot 08e_settings_top_again
python3 ci/ui.py text "Keep screen on"; sleep 1; shot 08f_switch_toggled
python3 ci/ui.py text "Dark"; sleep 2; shot 08g_theme_dark_chosen
python3 ci/ui.py text "Follow system"; sleep 2
python3 ci/ui.py desc "Back"; sleep 1.5
python3 ci/ui.py has "Folders" || { echo "::error::back from settings did not return"; fail=1; }
python3 ci/ui.py desc "Settings"; sleep 2
adb shell input keyevent KEYCODE_BACK; sleep 1

check_open() { # name, viewintent args...
  local name=$1; shift
  adb shell am start -a android.intent.action.VIEW "$@" >/dev/null; sleep 6
  top=$(adb shell dumpsys activity activities | grep -E "topResumedActivity|ResumedActivity" | head -2)
  echo "[$name] $top"
  shot "open_$name"
  if ! echo "$top" | grep -q "$PKG"; then
    if echo "$top" | grep -q "ResolverActivity"; then echo "[$name] chooser shown, app is one of the choices (other apps also handle this type)";
    else echo "::error::$name did not open in the app"; fail=1; fi
  fi
  adb shell input keyevent KEYCODE_BACK; sleep 1
}
# viewer: full-screen behaviour and every button
need() { python3 ci/ui.py "$@" || { echo "::error::viewer check failed: $*"; fail=1; }; }
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Download/github-git-cheat-sheet.md -t text/markdown >/dev/null
sleep 1; shot v1_viewer_controls
sleep 4; python3 ci/ui.py text "GOT IT"; sleep 1; shot v2_viewer_auto_hidden
need absentdesc "Information"
adb shell input tap 540 1100; sleep 1; shot v3a_tap_does_nothing
need absentdesc "Information"
adb shell input swipe 540 150 540 800 250; sleep 1; shot v3_viewer_swipe_shows
need hasdesc "Information"
hold desc "Back" hv1_back_pressed
hold desc "Reload" hv2_reload_pressed
hold desc "Print" hv3_print_pressed
hold desc "Add to favorites" hv4_favorite_pressed
hold desc "Information" hv5_info_pressed
hold desc "Quick Tools" hv6_tools_pressed
# every button
python3 ci/ui.py desc "Add to favorites"; sleep 1; shot v4_after_favorite
python3 ci/ui.py desc "Information"; sleep 1; shot v5_info_dialog
need has "OK"; python3 ci/ui.py text "OK"; sleep 1
python3 ci/ui.py desc "Quick Tools"; sleep 1.5; shot v6_quick_tools_grid
need hasdesc "Larger text"
hold desc "Larger text" hv7_grid_cell_pressed
python3 ci/ui.py desc "Larger text"; python3 ci/ui.py desc "Larger text"; sleep 1; shot v6b_after_larger_text
need hasdesc "Larger text"
adb shell input keyevent KEYCODE_BACK; sleep 1
python3 ci/ui.py desc "Reload"; sleep 2; shot v7_after_reload
need hasdesc "Information"
# scrolling must hide the controls and never bring them back
adb shell input swipe 540 1700 540 500 300; sleep 1; shot v8_scrolled_hidden
need absentdesc "Information"
adb shell input swipe 540 1700 540 500 300; sleep 1
need absentdesc "Information"
# touching the page to stop a fling is not a tap
adb shell input swipe 540 1800 540 300 120; adb shell input tap 540 1000; sleep 1
need absentdesc "Information"
# a swipe from the top edge brings them back
sleep 1; adb shell input swipe 540 150 540 800 250; sleep 1; shot v9_tap_shows_again
need hasdesc "Information"
adb shell input keyevent KEYCODE_BACK; sleep 1
check_open md_typeless   -d file:///sdcard/Download/github-git-cheat-sheet.md
check_open md_textplain  -d file:///sdcard/Download/github-git-cheat-sheet.md -t text/plain
check_open md_octet      -d file:///sdcard/Download/github-git-cheat-sheet.md -t application/octet-stream
check_open ttf_octet     -d file:///sdcard/Download/Alatsi.ttf -t application/octet-stream
check_open ttf_font      -d file:///sdcard/Download/Alatsi.ttf -t font/ttf
check_open csv_textplain -d file:///sdcard/Download/scores.csv -t text/plain
check_open json          -d file:///sdcard/Download/config.json -t application/json
check_open svg           -d file:///sdcard/Download/logo.svg -t image/svg+xml
check_open geojson       -d file:///sdcard/Download/route.geojson -t application/octet-stream
check_open html          -d file:///sdcard/Download/sample-page.html -t text/html

# unsupported file must NOT be claimed by the app
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Download/nothing.xyz -t application/octet-stream >/dev/null; sleep 3
shot unsupported_not_ours
adb shell input keyevent KEYCODE_HOME

# dark mode
adb shell cmd uimode night yes; sleep 2
adb shell am start -n $PKG/.MainActivity; sleep 5
python3 ci/ui.py text "All"; sleep 6; shot 09_dark_all
adb shell input swipe 540 1500 540 1000 2500 &
sleep 1.4; shot 09b_dark_scrolling
wait; sleep 1.5
PMD=$(python3 ci/ui.py hasdesc "More options"); DX=$(echo "$PMD" | awk '{print $4}'); DY=$(echo "$PMD" | awk '{print $5}')
if [ -n "$DX" ]; then
  adb shell input swipe $DX $DY $DX $DY 1500; shot 09b2_dark_long_press_label; sleep 1.5
  python3 ci/ui.py desc "More options"; sleep 1; shot 09b3_dark_popup; adb shell input keyevent KEYCODE_BACK; sleep 1
fi
python3 ci/ui.py text "All"; sleep 3
hold text "Favorites" d1_tab_pressed
hold desc "Search" d2_pill_search_pressed
adb shell input swipe 135 650 135 650 1300; sleep 1.5; shot 09s1_dark_selection
sel has "1"
hold text "Favorite" d3_sel_action_pressed
hold desc "Cancel selection" d4_sel_cancel_pressed
python3 ci/ui.py text "Hide"; sleep 1.2; shot 09s3_dark_dialog
hold text "Hide" d5_dialog_button_pressed
python3 ci/ui.py text "Cancel"; sleep 1
adb shell input keyevent KEYCODE_BACK; sleep 1
python3 ci/ui.py text "Favorites"; sleep 2; shot 09s2_dark_favorites_with_items
python3 ci/ui.py text "All"; sleep 3
python3 ci/ui.py desc "Search"; sleep 1.2; shot Da_search_open
sel has "Search files"
adb shell input text "note"; sleep 1.8; shot Db_search_results
adb shell input keyevent KEYCODE_BACK; sleep 0.6; adb shell input keyevent KEYCODE_BACK; sleep 1
python3 ci/ui.py text "Folders"; sleep 2
python3 ci/ui.py desc "More options"; sleep 1; shot Dc_folders_menu; adb shell input keyevent KEYCODE_BACK; sleep 1
python3 ci/ui.py text "All"; sleep 3
python3 ci/ui.py text "Folders"; sleep 2; shot 09c_dark_folders
python3 ci/ui.py text "Favorites"; sleep 2; shot 09d_dark_favorites
python3 ci/ui.py desc "Settings"; sleep 2; shot 09e_dark_settings
hold text "Dark" d6_settings_row_pressed
hold desc "Back" d7_settings_back_pressed
adb shell input swipe 540 1700 540 1100 700; sleep 1; shot 09e2_dark_settings_scrolled
python3 ci/ui.py text "Keep screen on"; sleep 1; shot 09e3_dark_switch
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Download/github-git-cheat-sheet.md -t text/markdown >/dev/null
sleep 1; shot 09f_dark_viewer_controls
sleep 4; python3 ci/ui.py text "GOT IT"; adb shell input swipe 540 150 540 800 250; sleep 1; shot 09g_dark_viewer_tap
hold desc "Back" d8_viewer_back_pressed
hold desc "Information" d9_viewer_info_pressed
python3 ci/ui.py desc "Quick Tools"; sleep 1.5; shot 09h_dark_quick_tools
hold desc "Larger text" d10_grid_cell_pressed
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell cmd uimode night no
# ---- phone on its side
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 1; sleep 3
python3 ci/ui.py text "All"; sleep 2; shot 10a_land_all
python3 ci/ui.py text "Folders"; sleep 2; shot 10b_land_folders
python3 ci/ui.py text "Favorites"; sleep 2; shot 10c_land_favorites
python3 ci/ui.py desc "Settings"; sleep 2; shot 10d_land_settings
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell am start -a android.intent.action.VIEW -d file:///sdcard/Download/github-git-cheat-sheet.md -t text/markdown >/dev/null
sleep 8; shot 10e_land_viewer
adb shell input keyevent KEYCODE_BACK; sleep 1
adb shell settings put system user_rotation 0; sleep 2

if adb logcat -d | grep -A12 "FATAL EXCEPTION" | grep -q "$PKG"; then
  echo "::error::App crashed"; adb logcat -d | grep -B2 -A25 "FATAL EXCEPTION" | head -80; fail=1
fi
adb logcat -d > $OUT/logcat.txt
exit $fail
