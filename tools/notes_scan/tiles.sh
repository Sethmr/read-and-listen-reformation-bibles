#!/bin/zsh
# usage: tiles.sh N [DIR]
# -> DIR/NNN-L1..L3.png and NNN-R1..R3.png: the outer 26% of the page on each side, in three
#    overlapping bands, at the scan's own 500 ppi; NNN-page.png: the whole page at 110 dpi.
R=$(cd "$(dirname "$0")/../.." && pwd)
P=$R/data/raw/notes-source/ia-1599-scan/English-1599-Geneva-Bible.pdf
D=${2:-$R/data/raw/notes-source/pages/tiles}
mkdir -p $D
n=$1; f=$(printf "%03d" $n)
[ -s $D/$f-R3.png ] && exit 0
pdftoppm -f $n -l $n -r 500 -png $P $D/t$f
img=$(ls $D/t$f*.png | head -1)
W=$(sips -g pixelWidth $img | awk '/pixelWidth/{print $2}')
H=$(sips -g pixelHeight $img | awk '/pixelHeight/{print $2}')
mw=$(( W*26/100 )); ov=60
for side in L R; do
  if [[ $side == L ]]; then x=1; else x=$(( W-mw-1 )); fi
  for r in 0 1 2; do
    y=$(( r*H/3 - ov )); (( y<1 )) && y=1
    h=$(( H/3 + 2*ov )); (( y+h>H )) && h=$(( H-y ))
    sips -c $h $mw --cropOffset $y $x $img --out $D/$f-$side$((r+1)).png >/dev/null
  done
done
sips -Z 700 $img --out $D/$f-page.png >/dev/null
mv $img $D/../full-$f.png 2>/dev/null   # the 500 ppi page, kept for crops
