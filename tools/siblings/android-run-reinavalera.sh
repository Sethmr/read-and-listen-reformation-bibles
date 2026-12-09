#!/bin/zsh
# The emulator run that was done for the Spanish app (docs/SIBLINGS.md, step 12). Copy it for the
# next edition and change the package, the references and the labels it taps to that language.
#
#   /usr/bin/lockf -k /tmp/tideward-android-emulator.lock zsh tools/siblings/android-run-reinavalera.sh \
#       <reinavalera debug apk> <geneva debug apk> <folder for the screenshots>
#
# Boots tw_phone with no window and no audio, drives the Spanish app with the debug launch extras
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
PKG=com.manugames.reinavalera; ACT=$PKG/com.manugames.geneva.MainActivity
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
start --ez nofirstrun true --es go "jn 3:16" --ez chrome true;   shot 02-juan-3-controls
start --es go "jn 3:16";                                 shot 03-juan-3-page
$ADB shell input swipe 900 1200 200 1200 200;            shot 04-after-page-turn 2
start --es go "sal 23";                                  shot 05-salmo-23-title
start --es go "gn 1";                                    shot 06-genesis-1
start --es go "sal 23" --es sheet library;               shot 07-libros
start --es sheet search
ui tap "Palabras o una referencia como jn 3:16"; sleep 1
$ADB shell input text "jehova%ses%smi%spastor";          shot 08-search-words 3
$ADB shell input keyevent KEYCODE_MOVE_END; for i in {1..20}; do $ADB shell input keyevent KEYCODE_DEL; done
$ADB shell input text "1%sco%s13";                       shot 09-search-reference 3
ui dump > $OUT/09-search-reference.txt
ui tap "Ir a 1 Corintios 13" && shot 10-went-to-1-corintios-13 2
start --es sheet search
ui tap "Palabras o una referencia como jn 3:16"; sleep 1
$ADB shell input text "unigenit*";                       shot 11-search-word-endings 3
start --es go "jn 3:16" --es select "jn 3:16";           shot 12-verse-menu
ui dump > $OUT/12-verse-menu.txt
start --es go "jn 3:16" --es highlight "yellow:jn 3:16;green:jn 3:17" --es bookmark "jn 3:16;sal 23:1" --es note "jn 3:16=Nota de prueba: de tal manera amó Dios al mundo."; shot 13-highlights-and-note-mark
start --es sheet saved;                                  shot 14-guardados-marcadores
ui tap "Resaltados" && shot 15-guardados-resaltados
ui tap "Mis notas" && shot 16-guardados-notas
ui dump > $OUT/16-guardados-notas.txt
start --es sheet settings;                               shot 17-opciones-de-lectura
ui dump > $OUT/17-opciones.txt
$ADB shell input swipe 540 2000 540 900 300; sleep 1;    shot 18-opciones-abajo
ui dump >> $OUT/17-opciones.txt
ui tap "Acerca de" && shot 19-acerca-de 2
ui dump > $OUT/19-acerca-de.txt
$ADB shell input swipe 540 2000 540 600 300;             shot 20-acerca-de-creditos 2
start --es go "jn 3:16" --es listen "jn 3:16"
shot 21-listening-a 4; shot 22-listening-b 1; shot 23-listening-c 1
$ADB shell dumpsys media_session | grep -E "state=PlaybackState|description=|package=$PKG" | head -6 > $OUT/21-media-session.txt
ui dump > $OUT/21-listening.txt
start --es go "3 jn 14" --es listen "3 jn 14";           shot 24-listening-end-of-3-juan 3
shot 25-listening-into-judas 16
ui dump > $OUT/25-listening.txt
start --es go "ap 22:21" --es listen "ap 22:21";         shot 26-end-of-the-bible 14
ui dump > $OUT/26-end.txt
$ADB shell dumpsys media_session | grep -E "state=PlaybackState" | head -2 >> $OUT/26-end.txt
start --es theme paper --es go "sal 119:9";              shot 27-paper-theme
start --es theme night --es go "jos 22:22";              shot 28-capitals-verse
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
