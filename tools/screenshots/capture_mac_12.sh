#!/bin/zsh
# Capture the raw 1.2 Mac (Catalyst) screenshots of one edition: the app's own window, by number.
#
#   tools/screenshots/capture_mac_12.sh <edition> [shot id ...]
#
# The app is .build/mac-apps/<Product>.app (.build/build_mac.sh: a Debug Catalyst build signed to
# run here only, no entitlements, bundle id com.manugames.<edition>.shots so its saved state is its
# own). Each shot launches it fresh with DEBUG launch arguments, waits, captures its window with
# `screencapture -l <window> -o` and quits it. The listening shot plays about three seconds of
# narration: the Mac's output is muted for that shot and put back as it was.
# Raw captures: .build/screenshots/raw-1.2/<edition>/mac/<id>.png.
set -e
edition=$1; shift
here=${0:A:h}; root=${here:h:h}
case $edition in
  geneva) product=Geneva; jn=jn; find="light of the world" ;;
  martin) product=Martin; jn=jn; find="lumière du monde" ;;
  reinavalera) product=ReinaValera; jn=jn; find="luz del mundo" ;;
  diodati) product=Diodati; jn=gv; find="luce del mondo" ;;
esac
app=$root/.build/mac-apps/$product.app
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' $app/Contents/Info.plist)
winid=$root/.build/screenshots/window_id
[[ -x $winid && $winid -nt $here/window_id.swift ]] || swiftc -O -o $winid $here/window_id.swift
out=$root/.build/screenshots/raw-1.2/$edition/mac; mkdir -p $out
# fresh saved state for this copy only
defaults delete $bundle >/dev/null 2>&1 || true
rm -rf ~/Library/Application\ Support/$bundle ~/Library/Containers/$bundle 2>/dev/null || true
want=("$@")
shot() {  # id wait args...
  local id=$1 wait=$2; shift 2
  (( $#want )) && (( ! ${want[(Ie)$id]} )) && return 0
  pkill -f "$app/Contents/MacOS/$product" 2>/dev/null || true; sleep 1
  open -n $app --args -genevaFirstRunDone 1 "$@"
  sleep $wait
  local pid=$(pgrep -f "$app/Contents/MacOS/$product" | head -1)
  local w=$($winid $pid) || { echo "no window for $id" >&2; return 1 }
  screencapture -l${w%% *} -o -x $out/$id.png
  pkill -f "$app/Contents/MacOS/$product" 2>/dev/null || true
  echo "$edition/mac/$id.png (${w#* })"
}
muted=$(osascript -e 'output muted of (get volume settings)')
osascript -e 'set volume with output muted'
shot 01-listen 9 -genevaJump "$jn 1:1" -genevaListen "$jn 1:3" -genevaListenPaused 1 -genevaTheme night
osascript -e "set volume output muted $muted"
shot 03-spread 6 -genevaJump "ps 23" -genevaTheme night
shot 05-plans 10 -genevaJump "ps 23" -genevaTheme night -genevaSheet plans -genevaStartPlan "mcheyne|1" -genevaTickPlanDays 12 -genevaOpenPlan mcheyne
shot 06-search 7 -genevaJump "ps 23" -genevaTheme paper -genevaSheet search -genevaSearch "$find"
[[ $edition == geneva ]] && shot 10-words 6 -genevaJump "jn 3:8" -genevaSelect "jn 3:8" -genevaTheme night
pkill -f "$app/Contents/MacOS/$product" 2>/dev/null || true
