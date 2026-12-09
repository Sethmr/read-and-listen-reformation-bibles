#!/bin/zsh
# The emulator run that was done for the Italian app (copied from android-run-reinavalera.sh) (docs/SIBLINGS.md, step 12). Copy it for the
# next edition and change the package, the references and the labels it taps to that language.
#
#   /usr/bin/lockf -k /tmp/tideward-android-emulator.lock zsh tools/siblings/android-run-diodati.sh \
#       <diodati debug apk> <folder for the screenshots>
#
# Boots tw_phone with no window and no audio, drives the Italian app with the debug launch extras
# (MainActivity.debugLaunch) and screenshots each state, then shuts the emulator down. Hold the emulator lock for the whole run, as above.
#
# Two things that cost a run to learn:
#   - adb shell joins its arguments and the device's shell splits them again, so a reference with a
#     space ("jn 3:16") must be quoted for the device: start() and en() below do that.
#   - a debug APK carries only the sample chapters listed in android/app/build.gradle.kts
#     (syncDebugAudio), so listen from one of those.
set -u
SDK=~/Library/Android/sdk; ADB=$SDK/platform-tools/adb; HERE=${0:A:h}
APK=$1; OUT=$2
PKG=com.manugames.diodati; ACT=$PKG/com.manugames.geneva.MainActivity
mkdir -p $OUT
$SDK/emulator/emulator -avd tw_phone -no-window -no-audio -no-snapshot-save -no-boot-anim > $OUT/emulator.log 2>&1 &
$ADB wait-for-device
n=0; until [[ $($ADB shell getprop sys.boot_completed 2>/dev/null | tr -d '\r') == 1 ]]; do sleep 3; n=$((n+1)); (( n > 100 )) && { print "boot timed out"; $ADB emu kill; exit 1 }; done
sleep 8
print "booted: $($ADB shell getprop ro.build.version.release | tr -d '\r') locale $($ADB shell getprop persist.sys.locale | tr -d '\r')"
$ADB uninstall $PKG >/dev/null 2>&1
$ADB install -r $APK | tail -1
shot() { sleep ${2:-1}; $ADB exec-out screencap -p > $OUT/$1.png; print "shot $1" }
start() { $ADB shell "am start -S -W -n $ACT ${(j: :)${(qq)@}}" > /dev/null 2>&1; sleep 3 }
ui() { python3 -I $HERE/ui.py "$@" }

start;                                                   shot 01-first-run 2
start --ez nofirstrun true --es go "gv 3:16" --ez chrome true;   shot 02-giovanni-3-controls
start --es go "gv 3:16";                                 shot 03-giovanni-3-page
$ADB shell input swipe 900 1200 200 1200 200;            shot 04-after-page-turn 2
start --es go "sal 23";                                  shot 05-salmo-23-title
start --es go "is 17";                                   shot 06-isaia-17-oracle-title
start --es go "sal 23" --es sheet library;               shot 07-libri
start --es sheet search
ui tap "Parole, o un riferimento come gv 3:16"; sleep 1
$ADB shell input text "perciocche%siddio%sha%stanto%samato"; shot 08-search-words 3
$ADB shell input keyevent KEYCODE_MOVE_END; for i in {1..40}; do $ADB shell input keyevent KEYCODE_DEL; done
$ADB shell input text "1%scor%s13";                      shot 09-search-reference 3
ui dump > $OUT/09-search-reference.txt
ui tap "Vai a 1 Corinzi 13" && shot 10-went-to-1-corinzi-13 2
start --es sheet search
ui tap "Parole, o un riferimento come gv 3:16"; sleep 1
$ADB shell input text "unigenit*";                       shot 11-search-word-endings 3
start --es go "gv 3:16" --es select "gv 3:16";           shot 12-verse-menu
ui dump > $OUT/12-verse-menu.txt
start --es go "gv 3:16" --es highlight "yellow:gv 3:16;green:gv 3:17" --es bookmark "gv 3:16;sal 23:1" --es note "gv 3:16=Nota di prova: Iddio ha tanto amato il mondo."; shot 13-highlights-and-note-mark
start --es sheet saved;                                  shot 14-salvati-segnalibri
ui tap "Evidenziazioni" && shot 15-salvati-evidenziazioni
ui tap "Le mie note" && shot 16-salvati-note
ui dump > $OUT/16-salvati-note.txt
start --es sheet settings;                               shot 17-impostazioni
ui dump > $OUT/17-impostazioni.txt
$ADB shell input swipe 540 2000 540 900 300; sleep 1;    shot 18-impostazioni-sotto
ui dump >> $OUT/17-impostazioni.txt
ui tap "Informazioni" && shot 19-informazioni 2
ui dump > $OUT/19-informazioni.txt
$ADB shell input swipe 540 2000 540 600 300;             shot 20-informazioni-crediti 2
start --es go "gv 3:16" --es listen "gv 3:16"
shot 21-listening-a 4; shot 22-listening-b 1; shot 23-listening-c 1
$ADB shell dumpsys media_session | grep -E "state=PlaybackState|description=|package=$PKG" | head -6 > $OUT/21-media-session.txt
ui dump > $OUT/21-listening.txt
start --es go "gen 1:31" --es listen "gen 1:31";         shot 24-listening-end-of-genesi-1 3
shot 25-listening-into-genesi-2 14
ui dump > $OUT/25-listening.txt
start --es go "sal 117:2" --es listen "sal 117:2";       shot 26-listening-salmo-117 4
start --es theme paper --es go "mc 15:26";               shot 27-paper-theme-inscription
start --es theme night --es go "gen 1:1";                shot 28-night
$ADB shell am force-stop $PKG
$ADB emu kill; sleep 5
print "done"
