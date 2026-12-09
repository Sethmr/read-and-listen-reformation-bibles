#!/bin/zsh
# The emulator run for the French app (docs/SIBLINGS.md, step 12), copied from android-run-reinavalera.sh.
#
#   /usr/bin/lockf -k /tmp/tideward-android-emulator.lock zsh tools/siblings/android-run-martin.sh \
#       <martin debug apk> <geneva debug apk> <folder for the screenshots>
#
# Boots tw_phone with no window and no audio, drives the French app with the debug launch extras
# (MainActivity.debugLaunch) and screenshots each state, then the English app to see it is as it
# was, then shuts the emulator down. Hold the emulator lock for the whole run, as above.
#
# Two things that cost a run to learn:
#   - adb shell joins its arguments and the device's shell splits them again, so a reference with a
#     space ("jn 3:16") must be quoted for the device: start() and en() below do that.
#   - a debug APK carries only the sample chapters listed in android/app/build.gradle.kts
#     (syncDebugAudio), so listen from one of those.
set -u
SDK=~/Library/Android/sdk; ADB=$SDK/platform-tools/adb; HERE=${0:A:h}
APK=$1; APK_EN=$2; OUT=$3
PKG=com.manugames.martin; ACT=$PKG/com.manugames.geneva.MainActivity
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
start --ez nofirstrun true --es go "jn 3:16" --ez chrome true;   shot 02-jean-3-controls
start --es go "jn 3:16";                                 shot 03-jean-3-page
$ADB shell input swipe 900 1200 200 1200 200;            shot 04-after-page-turn 2
start --es go "ps 23";                                   shot 05-psaume-23
start --es go "gn 1";                                    shot 06-genese-1
start --es go "ps 23" --es sheet library;                shot 07-livres
start --es sheet search
ui tap "Mots, ou une référence comme jn 3:16"; sleep 1
$ADB shell input text "que%sla%slumiere%ssoit";          shot 08-search-words-no-accents 3
$ADB shell input keyevent KEYCODE_MOVE_END; for i in {1..25}; do $ADB shell input keyevent KEYCODE_DEL; done
$ADB shell input text "1%sco%s13";                       shot 09-search-reference 3
ui dump > $OUT/09-search-reference.txt
ui tap "Aller à 1 Corinthiens 13" && shot 10-went-to-1-corinthiens-13 2
start --es sheet search
ui tap "Mots, ou une référence comme jn 3:16"; sleep 1
$ADB shell input text "aim*";                            shot 11-search-word-endings 3
start --es go "jn 3:16" --es select "jn 3:16";           shot 12-verse-menu
ui dump > $OUT/12-verse-menu.txt
start --es go "jn 3:16" --es highlight "yellow:jn 3:16;green:jn 3:17" --es bookmark "jn 3:16;ps 23:1" --es note "jn 3:16=Note d’essai : car Dieu a tant aimé le monde."; shot 13-highlights-and-note-mark
start --es sheet saved;                                  shot 14-enregistres-signets
ui tap "Surlignages" && shot 15-enregistres-surlignages
ui tap "Mes notes" && shot 16-enregistres-notes
ui dump > $OUT/16-enregistres-notes.txt
start --es sheet settings;                               shot 17-reglages-de-lecture
ui dump > $OUT/17-reglages.txt
$ADB shell input swipe 540 2000 540 900 300; sleep 1;    shot 18-reglages-bas
ui dump >> $OUT/17-reglages.txt
ui tap "À propos" && shot 19-a-propos 2
ui dump > $OUT/19-a-propos.txt
$ADB shell input swipe 540 2000 540 600 300;             shot 20-a-propos-credits 2
start --es go "jn 3:16" --es listen "jn 3:16"
shot 21-listening-a 4; shot 22-listening-b 1; shot 23-listening-c 1
$ADB shell dumpsys media_session | grep -E "state=PlaybackState|description=|package=$PKG" | head -6 > $OUT/21-media-session.txt
ui dump > $OUT/21-listening.txt
# The French sample has Genesis, Psalms and John only: the chapter change is Genesis 1 into 2.
start --es go "gn 1:31" --es listen "gn 1:31";           shot 24-listening-end-of-genese-1 3
shot 25-listening-into-genese-2 16
ui dump > $OUT/25-listening.txt
start --es theme paper --es go "ps 119:9";               shot 27-paper-theme
start --es theme night --es go "ex 3:14";                shot 28-capitals-verse
$ADB shell am force-stop $PKG

# The English app, to see it is as it was.
PKG_EN=com.manugames.geneva
$ADB install -r $APK_EN | tail -1
en() { $ADB shell "am start -S -W -n $PKG_EN/.MainActivity ${(j: :)${(qq)@}}" > /dev/null 2>&1; sleep 3 }
en --ez nofirstrun true --es go "john 3:16" --ez chrome true;  shot 40-english-john-3
en --es sheet settings;                                  shot 41-english-settings
$ADB shell input swipe 540 2000 540 900 300;             shot 42-english-settings-down 1
ui dump > $OUT/41-english-settings.txt
en --es sheet search
ui tap "Words, or a reference like jn 3:16"; sleep 1
$ADB shell input text "love%sone%sanother";              shot 43-english-search 3
en --es go "ps 23" --es listen "ps 23:1";                shot 44-english-listening 5
$ADB shell am force-stop $PKG_EN
$ADB emu kill; sleep 5
print "done"
