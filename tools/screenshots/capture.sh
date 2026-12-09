#!/bin/zsh
# Capture the raw store screenshots on one simulator.
#
#   tools/screenshots/capture.sh <simulator UDID> <class> [shot id ...]
#
# class is phone, pad, duo-outer or duo-inner; it names the output folder and filters shots.json
# ("only"). The app must already be built for the simulator (Debug, so the -geneva launch
# arguments exist): .build/dd/Build/Products/Debug-iphonesimulator/Geneva.app, or the app named by
# GENEVA_APP (a build in its own derived-data folder, so another session's .build/dd is left alone).
# Raw captures go to .build/screenshots/raw/<class>/<id>.png. Each shot starts from a fresh
# launch; saved data is wiped once at the start so every run begins the same way.
# The iPhone Duo's fold cannot be driven from a script: set it open or closed in the Simulator
# first, then run this with duo-inner or duo-outer.
set -e
udid=$1; class=$2; shift 2
here=${0:A:h}; root=${here:h:h}
app=${GENEVA_APP:-$root/.build/dd/Build/Products/Debug-iphonesimulator/Geneva.app}
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' $app/Info.plist)
# The store build carries no Geneva marginal notes (legal ledger item 171), so the store
# screenshots must come from a build without them. See README.md for the build line.
if [[ -n $(print -l $app/notes-*.json(N)) ]]; then
  echo "this build carries the marginal notes; rebuild with EXCLUDED_SOURCE_FILE_NAMES='notes-*.json'" >&2
  exit 1
fi
out=$root/.build/screenshots/raw/$class
mkdir -p $out
xcrun simctl bootstatus $udid -b >/dev/null
xcrun simctl status_bar $udid override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 --dataNetwork wifi 2>/dev/null || true
# A folding phone has two displays and simctl will not choose: take the smaller (outer) one for
# duo-outer and the larger (inner) one otherwise. Other devices have one display and need no flag.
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
xcrun simctl terminate $udid $bundle 2>/dev/null || true
xcrun simctl uninstall $udid $bundle 2>/dev/null || true
xcrun simctl install $udid $app
python3 -I - $here/shots.json $class "$@" <<'PY' | while IFS=$'\t' read -r id wait args; do
import json, sys
shots = json.load(open(sys.argv[1]))["shots"]; cls = sys.argv[2]; want = set(sys.argv[3:])
for s in shots:
    if "only" in s and cls not in s["only"]: continue
    if want and s["id"] not in want: continue
    print(s["id"], s.get("wait", 4), "\x1f".join(s["args"]), sep="\t")
PY
  xcrun simctl terminate $udid $bundle 2>/dev/null || true
  xcrun simctl launch $udid $bundle -genevaFirstRunDone 1 ${(ps:\x1f:)args} >/dev/null
  python3 -I -c "import time,sys; time.sleep(float(sys.argv[1]))" $wait
  xcrun simctl io $udid screenshot --type=png $display $out/$id.png >/dev/null 2>&1
  [[ -s $out/$id.png ]] || { echo "no capture for $id" >&2; exit 1; }
  echo "$class/$id.png"
done
xcrun simctl terminate $udid $bundle 2>/dev/null || true
