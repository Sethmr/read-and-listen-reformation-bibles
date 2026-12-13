#!/bin/zsh
# Capture the raw 1.2 store screenshots of one edition on one iPhone/iPad simulator.
#
#   tools/screenshots/capture_12.sh <simulator UDID> <class> <edition> [shot id ...]
#
# class is phone, pad, duo-outer or duo-inner; edition is geneva, martin, reinavalera or diodati.
# Shots come from shots-1.2.json. The apps must already be built (Debug, notes left out, a few
# narration chapters copied in: see README.md, "1.2"): .build/dd-shots/Build/Products/
# Debug-iphonesimulator/<Product>.app, or the folder named by SHOTS_PRODUCTS.
# Raw captures go to .build/screenshots/raw-1.2/<edition>/<class>/<id>.png.
#
# The simulator's language is set to the edition's (en, fr, es-419, it) and the simulator is
# rebooted for it, so system text around the app (a sheet's system parts, the Home Screen) is in
# the app's language. Shot ids marked "manual" (the Home Screen widget) are skipped here.
set -e
udid=$1; class=$2; edition=$3; shift 3
here=${0:A:h}; root=${here:h:h}
products=${SHOTS_PRODUCTS:-$root/.build/dd-shots/Build/Products/Debug-iphonesimulator}
case $edition in
  geneva) product=Geneva; lang=en; locale=en_US; jn=jn ;;
  martin) product=Martin; lang=fr; locale=fr_FR; jn=jn ;;
  reinavalera) product=ReinaValera; lang=es-419; locale=es_MX; jn=jn ;;
  diodati) product=Diodati; lang=it; locale=it_IT; jn=gv ;;
  *) echo "edition is geneva, martin, reinavalera or diodati" >&2; exit 2 ;;
esac
app=$products/$product.app
[[ -d $app ]] || { echo "no build at $app" >&2; exit 1 }
if [[ -n $(print -l $app/notes-*.json(N)) ]]; then
  echo "this build carries the marginal notes; rebuild with EXCLUDED_SOURCE_FILE_NAMES='notes-*.json'" >&2
  exit 1
fi
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' $app/Info.plist)

# The same build with its narration taken out: what a store build is before the download.
noaudio=$root/.build/screenshots/noaudio/$product.app
if [[ ! -d $noaudio || $app -nt $noaudio ]]; then
  rm -rf $noaudio; mkdir -p ${noaudio:h}; cp -cR $app $noaudio
  rm -f $noaudio/*.m4a $noaudio/**/*.m4a(N)
  codesign --force --sign - --deep $noaudio >/dev/null 2>&1
fi

out=$root/.build/screenshots/raw-1.2/$edition/$class
mkdir -p $out

# Language: set it, then boot (a booted simulator is shut down first so the setting takes).
state=$(xcrun simctl list devices | grep $udid | grep -o '(Booted)\|(Shutdown)' || true)
[[ $state == "(Booted)" ]] && xcrun simctl shutdown $udid
xcrun simctl boot $udid 2>/dev/null || true
xcrun simctl bootstatus $udid -b >/dev/null
xcrun simctl spawn $udid defaults write -g AppleLanguages -array $lang
xcrun simctl spawn $udid defaults write -g AppleLocale $locale
xcrun simctl shutdown $udid
xcrun simctl boot $udid
xcrun simctl bootstatus $udid -b >/dev/null
xcrun simctl ui $udid content_size large
xcrun simctl status_bar $udid override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 --dataNetwork wifi 2>/dev/null || true
display=()
listing=$(xcrun simctl io $udid screenshot --type=png /dev/null 2>&1 | grep -- '--display=' || true)
if [[ -n $listing ]]; then
  pick=$(print -r -- $listing | python3 -I -c "
import re, sys
rows = [(int(w) * int(h), n) for n, w, h in re.findall(r'--display=(\d+).*?(\d+)x(\d+)', sys.stdin.read())]
rows.sort()
print(rows[0][1] if sys.argv[1] == 'duo-outer' else rows[-1][1])" $class)
  display=(--display=$pick)
fi
fresh() {  # install the given app with no saved data
  xcrun simctl terminate $udid $bundle 2>/dev/null || true
  xcrun simctl uninstall $udid $bundle 2>/dev/null || true
  xcrun simctl install $udid $1 </dev/null
}
fresh $app
python3 -I - $here/shots-1.2.json $class $edition $jn "$@" <<'PY' | while IFS=$'\t' read -r id wait variant size args; do
import json, sys
shots = json.load(open(sys.argv[1]))["shots"]; cls, ed, jn = sys.argv[2:5]; want = set(sys.argv[5:])
for s in shots:
    if "only" in s and cls not in s["only"]: continue
    if "editions" in s and ed not in s["editions"]: continue
    if "manual" in s: continue
    if want and s["id"] not in want: continue
    args = [a.replace("{JN}", jn) for a in s["args"]]
    print(s["id"], s.get("wait", 4), s.get("app", "-"), s.get("content_size", "-"), "\x1f".join(args), sep="\t")
PY
  [[ $variant == noaudio ]] && fresh $noaudio
  [[ $size != - ]] && xcrun simctl ui $udid content_size $size
  xcrun simctl terminate $udid $bundle 2>/dev/null || true
  xcrun simctl launch $udid $bundle -genevaFirstRunDone 1 ${(ps:\x1f:)args} >/dev/null </dev/null
  python3 -I -c "import time,sys; time.sleep(float(sys.argv[1]))" $wait
  xcrun simctl io $udid screenshot --type=png $display $out/$id.png >/dev/null 2>&1
  [[ -s $out/$id.png ]] || { echo "no capture for $id" >&2; exit 1; }
  [[ $size != - ]] && xcrun simctl ui $udid content_size large
  [[ $variant == noaudio ]] && fresh $app
  echo "$edition/$class/$id.png"
done
xcrun simctl terminate $udid $bundle 2>/dev/null || true
