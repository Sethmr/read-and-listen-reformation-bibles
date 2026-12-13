#!/bin/zsh
# Capture the raw 1.2 Google Play screenshots of the Android apps on one emulator.
#
#   ~/Projects/manu/tools/heavy/heavy-run /usr/bin/lockf -k /tmp/tideward-android-emulator.lock \
#       zsh tools/screenshots/capture_android_12.sh <class> <edition ...>
#
# class: android-phone (AVD tw_phone), android-tablet (tw_tablet, landscape) or android-tv
# (tw_tablet set to 1920 x 1080 at TV density, the read-along TvActivity; no TV system image is
# installed here, so the TV screens are the app's own TV activity on a tablet image at TV size).
# APKs: .build/apks/<edition>.apk and <edition>-noaudio.apk (.build/build_android.sh).
# Raw captures: .build/screenshots/raw-1.2/<edition>/<class>/<id>.png. The emulator is booted with
# no window and no audio, its language set to each edition's, and shut down at the end.
set -u
class=$1; shift
SDK=~/Library/Android/sdk; ADB=$SDK/platform-tools/adb
here=${0:A:h}; root=${here:h:h}
# a Python with Pillow for notice_12.py (heavy-run's PATH finds the system one, which has none)
pil=/Library/Frameworks/Python.framework/Versions/3.11/bin/python3; [[ -x $pil ]] || pil=python3
case $class in
  android-phone) avd=tw_phone ;;
  android-tablet|android-tv) avd=tw_tablet ;;
  *) echo "class is android-phone, android-tablet or android-tv" >&2; exit 2 ;;
esac
log=$root/.build/logs/emulator-$class.log
# -read-only: nothing done here (the system language, airplane mode) is kept in the shared AVD
$SDK/emulator/emulator -avd $avd -read-only -no-window -no-audio -no-snapshot-save -no-boot-anim > $log 2>&1 &
$ADB wait-for-device
n=0; until [[ $($ADB shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]]; do sleep 3; n=$((n+1)); (( n > 100 )) && { print "boot timed out"; $ADB emu kill; exit 1 }; done
sleep 6
$ADB shell settings put system font_scale 1.0  # a run stopped mid-way may have left it large
cleanup() { $ADB shell cmd connectivity airplane-mode disable; $ADB shell wm size reset; $ADB shell wm density reset; $ADB shell settings put system font_scale 1.0; $ADB emu kill >/dev/null 2>&1; sleep 3 }
trap cleanup EXIT
# Clean status bar: demo mode (9:41 here too, full battery and signal, no notification icons).
demo() {
  $ADB shell settings put global sysui_demo_allowed 1
  $ADB shell am broadcast -a com.android.systemui.demo -e command enter >/dev/null
  $ADB shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 >/dev/null
  $ADB shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false >/dev/null
  $ADB shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 -e mobile show -e datatype none -e level 4 >/dev/null
  $ADB shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false >/dev/null
}
undemo() { $ADB shell am broadcast -a com.android.systemui.demo -e command exit >/dev/null }
case $class in
  # 2560 x 1440: the 16:9 size every tablet capture is taken at (the AVD's own screen is 16:10)
  android-tablet) $ADB shell wm size 2560x1440; $ADB shell settings put system accelerometer_rotation 0; $ADB shell settings put system user_rotation 0 ;;
  android-tv) $ADB shell wm size 1920x1080; $ADB shell wm density 320; $ADB shell settings put system user_rotation 0 ;;
esac
# The system language, as a user sets it (Settings > Languages): the shell cannot (setprop and
# the emulator's -change-locale need root), and the notification's own words ("now") are the
# system's. ui.py taps English labels, so give one edition per run (each run boots afresh,
# read-only, in English); checked against the running configuration afterwards.
ui() { $pil -I $root/tools/siblings/ui.py "$@" >/dev/null 2>&1 </dev/null }
waitfor() {
  for i in {1..12}; do ui has "$1" && return 0; sleep 1.5; done
  print "no '$1' on screen; it shows:" >&2; $pil -I $root/tools/siblings/ui.py dump 2>&1 </dev/null | head -8 >&2; return 1
}
go() {  # tap $1 until $2 is on screen (a tap while a page is still coming in is lost)
  for i in 1 2 3 4; do
    ui tap "$1"; for j in 1 2 3 4 5; do sleep 1.5; ui has "$2" && return 0; done
  done
  print "tapped '$1', no '$2'; it shows:" >&2; $pil -I $root/tools/siblings/ui.py dump 2>&1 </dev/null | head -8 >&2; return 1
}
find_() {  # search field, ASCII prefix (input text cannot type accents), until the label shows
  go Search Collapse && $ADB shell input text "$1" </dev/null && waitfor "$2"
}
syslang() {  # language search, language label, region search, region label, config tag
  [[ $1 == - ]] && return 0
  local ok="^config: [^-]*-[^-]*-$5" edit="Edit system language list, $2 ($4)"
  $ADB shell am start -a android.settings.LOCALE_SETTINGS >/dev/null </dev/null
  waitfor "Add a language" && go "Add a language" Search && find_ $1 $2 && go $2 "Choose a region" \
    && find_ $3 $4 && go $4 $edit
  for i in 1 2 3 4 5; do
    $ADB shell am get-config </dev/null | grep -q "$ok" && break
    go $edit "Move up" && ui tap "Move up"; sleep 3
    ui has "Change" && { ui tap "Change"; sleep 3 }
  done
  $ADB shell am force-stop com.android.settings </dev/null
  $ADB shell am get-config </dev/null | grep -q "$ok" || { print "system language not set to $5" >&2; $ADB shell am get-config | grep "^config" >&2 }
}
for edition in "$@"; do
  case $edition in
    geneva) lang=en-US; jn=jn; sys=(- - - - en-rUS) ;;
    martin) lang=fr-FR; jn=jn; sys=(Fran Français Fran France fr-rFR) ;;
    reinavalera) lang=es-419; jn=jn; sys=(Espa Español Mexi México es-rMX) ;;  # no es-419 system region: México
    diodati) lang=it-IT; jn=gv; sys=(Ital Italiano Ital Italia it-rIT) ;;
  esac
  [[ $class != android-tv ]] && syslang $sys
  pkg=com.manugames.$edition; act=$pkg/com.manugames.geneva.MainActivity
  out=$root/.build/screenshots/raw-1.2/$edition/$class; mkdir -p $out
  $ADB shell cmd locale set-system-locales $lang >/dev/null 2>&1 || $ADB shell "setprop persist.sys.locale $lang; stop; sleep 2; start"
  sleep 3
  fresh() { $ADB uninstall $pkg >/dev/null 2>&1; $ADB install -r -g $1 | tail -1; $ADB shell pm grant $pkg android.permission.POST_NOTIFICATIONS 2>/dev/null }
  fresh $root/.build/apks/$edition.apk
  start() { $ADB shell "am start -S -W -n $1 ${(j: :)${(qq)@[2,-1]}}" > /dev/null 2>&1 }
  if [[ $class == android-tv ]]; then
    tv=$pkg/com.manugames.geneva.TvActivity
    shot() { sleep ${2:-2}; $ADB exec-out screencap -p > $out/$1.png; print "$edition/$class/$1.png" }
    key() { for k in "$@"; do $ADB shell input keyevent $k; sleep 0.6; done }
    start $tv --es go "ps 23" --ez play true;  shot 01-read 6
    key KEYCODE_DPAD_CENTER;                   shot 02-bar 2
    start $tv --es go "$jn 1:1" --ez play true; shot 03-john 6
    start $tv --es go "ps 23";                 key KEYCODE_DPAD_CENTER KEYCODE_DPAD_LEFT KEYCODE_DPAD_LEFT KEYCODE_DPAD_CENTER; shot 04-books 3
    $ADB shell am force-stop $pkg
    continue
  fi
  python3 -I - $here/shots-android-1.2.json $class $edition $jn <<'PY' | while IFS=$'\t' read -r id wait variant shade scale extras; do
import json, os, sys
shots = json.load(open(sys.argv[1]))["shots"]; cls, ed, jn = sys.argv[2:5]
for s in shots:
    if "only" in s and cls not in s["only"]: continue
    if "editions" in s and ed not in s["editions"]: continue
    only = os.environ.get("SHOTS_ONLY", "").split()
    if only and s["id"] not in only: continue
    x = [a.replace("{JN}", jn) for a in s["extras"]]
    print(s["id"], s.get("wait", 4), s.get("apk", "-"), "1" if s.get("shade") else "-", s.get("font_scale", "-"), "\x1f".join(x), sep="\t")
PY
    [[ $variant == noaudio ]] && fresh $root/.build/apks/$edition-noaudio.apk </dev/null
    [[ $scale != - ]] && $ADB shell settings put system font_scale $scale </dev/null
    if [[ $shade == 1 ]]; then  # clear the shade (the system's own notices too) before the app posts its notice
      # Airplane mode with Wi-Fi on: the shade's Mobile data tile and the tablet's header otherwise
      # name the emulator's carrier (demo mode does not reach them, and SystemUI keeps its own tile
      # list). Set first, so the notices it brings ("Notification cooldown") are cleared too.
      $ADB shell cmd connectivity airplane-mode enable </dev/null; sleep 2
      $ADB shell svc wifi enable </dev/null; sleep 4
      $ADB shell cmd statusbar expand-notifications </dev/null; sleep 2
      python3 -I $root/tools/siblings/ui.py tap "Clear all" </dev/null >/dev/null 2>&1; sleep 3
      # a freshly booted emulator posts its screen-lock notice again once: clear twice
      $ADB shell cmd statusbar expand-notifications </dev/null; sleep 2
      python3 -I $root/tools/siblings/ui.py tap "Clear all" </dev/null >/dev/null 2>&1; sleep 1
      $ADB shell cmd statusbar collapse </dev/null; sleep 1
    fi
    demo </dev/null
    start $act --ez nofirstrun true ${(ps:\x1f:)extras} </dev/null
    sleep $wait
    if [[ $shade == 1 ]]; then
      $ADB shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 -e mobile hide -e airplane hide >/dev/null </dev/null
      $ADB shell am broadcast -a com.android.systemui.demo -e command notifications -e visible true >/dev/null </dev/null
      $ADB shell cmd statusbar expand-notifications </dev/null; sleep 2
    fi
    if [[ $shade == 1 ]]; then  # the shade and its UI dump; notice_12.py lays the card over the app
      $ADB exec-out screencap -p > $out/$id-shade.png </dev/null
      $ADB shell uiautomator dump /sdcard/ui.xml >/dev/null </dev/null; $ADB shell cat /sdcard/ui.xml > $out/$id-shade.xml </dev/null
      $pil $here/notice_12.py $edition $class </dev/null
    else
      $ADB exec-out screencap -p > $out/$id.png </dev/null
    fi
    [[ $shade == 1 ]] && { $ADB shell cmd statusbar collapse; $ADB shell cmd connectivity airplane-mode disable } </dev/null
    [[ $scale != - ]] && $ADB shell settings put system font_scale 1.0 </dev/null
    [[ $variant == noaudio ]] && fresh $root/.build/apks/$edition.apk </dev/null
    print "$edition/$class/$id.png"
  done
  undemo
  $ADB shell am force-stop $pkg
done
