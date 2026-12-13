#!/bin/zsh
# Capture the raw 1.2 Apple TV, Apple Vision Pro and Apple Watch screenshots of one edition.
#
#   tools/screenshots/capture_platforms_12.sh <simulator UDID> <tv|vision|watch> <edition>
#
# The apps must be built (Debug, .build/dd-shots): <Product>ReadAlong.app for tvOS and visionOS,
# <Product>Watch.app for watchOS. Launch arguments: docs/APPLE_PLATFORMS.md, "Launch arguments".
# Raw captures go to .build/screenshots/raw-1.2/<edition>/<platform>/<id>.png, at the simulator's
# own size (Apple TV 4K: 3840 x 2160; Vision Pro 4K: 3840 x 2160; Watch Ultra: 422 x 514), which is
# a size App Store Connect takes: these go to the store as they are, with no caption or frame.
# The simulator's language is set to the edition's first.
set -e
udid=$1; platform=$2; edition=$3
here=${0:A:h}; root=${here:h:h}
dd=$root/.build/dd-shots/Build/Products
case $edition in
  geneva) product=Geneva; lang=en; locale=en_US; jn=JHN ;;
  martin) product=Martin; lang=fr; locale=fr_FR ;;
  reinavalera) product=ReinaValera; lang=es-419; locale=es_MX ;;
  diodati) product=Diodati; lang=it; locale=it_IT ;;
esac
case $platform in
  tv) app=$dd/Debug-appletvsimulator/${product}ReadAlong.app ;;
  vision) app=$dd/Debug-xrsimulator/${product}ReadAlong.app ;;
  watch) app=$dd/Debug-watchsimulator/${product}Watch.app ;;
esac
[[ -d $app ]] || { echo "no build at $app" >&2; exit 1 }
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' $app/Info.plist)
out=$root/.build/screenshots/raw-1.2/$edition/$platform; mkdir -p $out
state=$(xcrun simctl list devices | grep $udid | grep -o '(Booted)\|(Shutdown)' || true)
[[ $state == "(Booted)" ]] && xcrun simctl shutdown $udid
xcrun simctl boot $udid; xcrun simctl bootstatus $udid -b >/dev/null
xcrun simctl spawn $udid defaults write -g AppleLanguages -array $lang
xcrun simctl spawn $udid defaults write -g AppleLocale $locale
xcrun simctl shutdown $udid; xcrun simctl boot $udid; xcrun simctl bootstatus $udid -b >/dev/null
xcrun simctl status_bar $udid override --time "2026-12-10T09:41:00-05:00" 2>/dev/null || xcrun simctl status_bar $udid override --time "9:41" 2>/dev/null || true
xcrun simctl uninstall $udid $bundle 2>/dev/null || true
xcrun simctl install $udid $app
shot() {  # id wait args...
  local id=$1 wait=$2; shift 2
  # SHOTS_ONLY="05-largest": take only those (a shot that caught the mark mid-move, again)
  [[ -n ${SHOTS_ONLY:-} && " $SHOTS_ONLY " != *" $id "* ]] && return 0
  xcrun simctl terminate $udid $bundle 2>/dev/null || true
  xcrun simctl launch $udid $bundle "$@" >/dev/null
  python3 -I -c "import time,sys; time.sleep(float(sys.argv[1]))" $wait
  # SHOT_TRIES=N: N frames a second and a bit apart in $out/_tries/, the first kept as the shot,
  # to pick by eye one where the moving mark sits on a single word
  if [[ -n ${SHOT_TRIES:-} ]]; then
    mkdir -p $out/_tries
    for k in {1..$SHOT_TRIES}; do
      xcrun simctl io $udid screenshot --type=png $out/_tries/$id-$k.png >/dev/null 2>&1
      python3 -I -c "import time; time.sleep(1.1)"
    done
    cp $out/_tries/$id-1.png $out/$id.png
  else
    xcrun simctl io $udid screenshot --type=png $out/$id.png >/dev/null 2>&1
  fi
  [[ -s $out/$id.png ]] || { echo "no capture for $id" >&2; exit 1; }
  echo "$edition/$platform/$id.png"
}
case $platform in
  tv|vision)
    # The debug build carries Genesis 1, John 1, Mark 1, Psalms 23 and 24 (docs/APPLE_PLATFORMS.md).
    shot 01-read ${READ_WAIT:-8} -readAlongOpen "ps 23" -readAlongTextSize larger -readAlongAllow 1 -readAlongTheme night
    shot 02-bar 5 -readAlongOpen "ps 23" -readAlongTextSize larger -readAlongAllow 1 -readAlongTheme night
    shot 03-home 5 -readAlongScreen home -readAlongSeedPlan "mcheyne|1" -readAlongPlace "ps 23" -readAlongTheme night
    shot 04-books 5 -readAlongScreen books -readAlongPlace "ps 23" -readAlongTheme night
    shot 05-largest 8 -readAlongOpen "gen 1" -readAlongTextSize largest -readAlongAllow 1 -readAlongTheme paper
    ;;
  watch)
    # -watchSample's plan day and notice are English sample data, so the other editions show
    # only screens drawn from their own Bible: the verse of the day and reading on the wrist.
    shot 01-verse 5 -watchSample 1
    shot 03-wrist 5 -watchSample 1 -watchRead PSA.23.1
    shot 05-john 5 -watchSample 1 -watchRead JHN.3.16
    if [[ $edition == geneva ]]; then
      shot 02-today 5 -watchSample 1 -watchScrollTo today
      shot 04-notice 5 -watchSample 1 -watchNoticePreview 1
    fi
    ;;
esac
xcrun simctl terminate $udid $bundle 2>/dev/null || true
