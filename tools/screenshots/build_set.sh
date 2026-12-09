#!/bin/zsh
# Compose the store set for one device class from its raw captures.
#
#   tools/screenshots/build_set.sh <class> <width> <height> [shot id ...]
#
# e.g. phone 1320 2868 (iPhone 6.9-inch), pad 2064 2752 (iPad 13-inch).
# Reads .build/screenshots/raw/<class>/, writes docs/store/screenshots/<class>/. With shot ids,
# only those are composed (new shots added beside a set that is already in the store).
set -e
class=$1; w=$2; h=$3; shift 3
here=${0:A:h}; root=${here:h:h}
raw=$root/.build/screenshots/raw/$class; out=$root/docs/store/screenshots/$class
mkdir -p $out
bin=$root/.build/screenshots/compose
# The iPhone Duo's outer screen keeps a strip down its right side (x 1170 on) for the status
# bar, which shows over every sheet; the app's content ends before it, so it is cut off.
crop=(); [[ $class == duo-outer ]] && crop=(--crop 0,0,1170,2034)
[[ -x $bin && $bin -nt $here/compose.swift ]] || swiftc -O -o $bin $here/compose.swift
python3 -I -c "
import json, sys
want = set(sys.argv[1:])
for s in json.load(open('$here/shots.json'))['shots']:
    if 'only' in s and '$class' not in s['only']: continue
    if want and s['id'] not in want: continue
    print(s['id'], s['caption'].replace('\n', '\\\\n'), sep='\t')
" "$@" | while IFS=$'\t' read -r id caption; do
  [[ -f $raw/$id.png ]] || { echo "missing $raw/$id.png"; continue; }
  $bin $raw/$id.png "$caption" $out/$id.png $w $h $crop
  echo "$class/$id.png"
done
