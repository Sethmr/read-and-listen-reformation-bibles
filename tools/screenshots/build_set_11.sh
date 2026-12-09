#!/bin/zsh
# Compose the 1.1 store set ("Rag paper", Seth's pick of 2026-12-09) for one device class.
#
#   tools/screenshots/build_set_11.sh <class> [shot id ...]
#
# Reads .build/screenshots/raw/<class>/, writes docs/store/screenshots/1.1/<class>/<id>.jpg and the
# contact sheet docs/store/screenshots/1.1/sheets/<class>.jpg. The 1.0 set is left as it is.
set -e
class=$1; shift
here=${0:A:h}; root=${here:h:h}
raw=$root/.build/screenshots/raw/$class; out=$root/docs/store/screenshots/1.1/$class
mkdir -p $out $root/docs/store/screenshots/1.1/sheets
bin=$root/.build/screenshots/compose_11
[[ -x $bin && $bin -nt $here/compose_11.swift ]] || swiftc -O -o $bin $here/compose_11.swift
# size, frame, and where each class's status bar sits (the screen is trimmed below it)
case $class in
  phone)     w=1320; h=2868; opts=(--device phone --trim 160) ;;
  pad)       w=2064; h=2752; opts=(--device pad --trim 60) ;;
  duo-outer) w=1398; h=2034; opts=(--device duo --trim 0 --crop 0,0,1170,2034) ;;
  duo-inner) w=2853; h=2007; opts=(--device duo --trim 60) ;;
  mac)       w=2880; h=1800; opts=(--device mac) ;;
  *) echo "class is phone, pad, duo-outer, duo-inner or mac"; exit 2 ;;
esac
size=$(( $(python3 -c "print(round(132 * ($w * $h / (1320 * 2868)) ** 0.5))") ))
# Caption size: 132 on the phone (1.0 had about 97), so no 1.0 caption takes more than three
# lines. The room kept for captions is the longest caption of the class over every shot, 08 and 09
# included, so the devices stand at one height across the set and shots added later match.
lines=$(python3 -I -c "
import json, sys
for s in json.load(open(sys.argv[1]))['shots']:
    if 'only' in s and sys.argv[2] not in s['only']: continue
    sys.stdout.write(s['caption'].replace(chr(10), chr(92) + 'n') + chr(0))" $here/shots.json $class | xargs -0 $bin lines $w $size)
python3 -I - $here/shots.json $class "$@" <<'PY' > $root/.build/screenshots/set11-$class.tsv
import json, sys
shots = json.load(open(sys.argv[1]))["shots"]; cls = sys.argv[2]; want = set(sys.argv[3:])
mine = [s for s in shots if "only" not in s or cls in s["only"]]
for i, s in enumerate(mine):
    if want and s["id"] not in want: continue
    c = s.get("callout")
    c = c.get(cls, "") if isinstance(c, dict) else (c or "")
    t = s.get("trim", {}).get(cls, "")
    # "-" for an empty field: read folds a run of tabs into one
    print(s["id"], i, len(mine), s["caption"].replace("\n", "\\n"), s.get("kicker") or "-", c or "-", t or "-", sep="\t")
PY
while IFS=$'\t' read -r id i n caption kicker callout trim; do
  [[ -f $raw/$id.png ]] || { echo "missing $raw/$id.png"; continue; }
  extra=()
  [[ $kicker == - ]] && kicker=; [[ $callout == - ]] && callout=; [[ $trim == - ]] && trim=
  [[ $callout == mark ]] && extra=(--callout-mark)
  [[ -n $callout && $callout != mark ]] && extra=(--callout-lines $callout)
  [[ -n $kicker ]] && extra+=(--kicker "$kicker")
  [[ -n $trim ]] && extra+=(--trim-at $trim)
  $bin $raw/$id.png "$caption" $out/$id.jpg $w $h $opts --caption-size $size --caption-lines $lines \
    --panel $i --of $n --assets $here/assets $extra
  echo "1.1/$class/$id.jpg"
done < $root/.build/screenshots/set11-$class.tsv
python3 - $out $root/docs/store/screenshots/1.1/sheets/$class.jpg <<'PY'
import sys, glob
from PIL import Image
files = sorted(glob.glob(f"{sys.argv[1]}/*.jpg"))
h = 1100; ims = [Image.open(f).convert("RGB") for f in files]
ims = [im.resize((round(im.width * h / im.height), h), Image.LANCZOS) for im in ims]
g = 12; sheet = Image.new("RGB", (sum(im.width for im in ims) + g * (len(ims) + 1), h + 2 * g), (40, 32, 24)); x = g
for im in ims: sheet.paste(im, (x, g)); x += im.width + g
sheet.save(sys.argv[2], quality=86); print(sys.argv[2], sheet.size)
PY
