#!/bin/zsh
# usage: crop.sh N X0 Y0 X1 Y1 [OUT]   (fractions of the page, 0..1) -> a crop at 500 ppi
R=$(cd "$(dirname "$0")/../.." && pwd)
P=$R/data/raw/notes-source/ia-1599-scan/English-1599-Geneva-Bible.pdf
n=$1; f=$(printf "%03d" $n)
mkdir -p $R/data/raw/notes-source/pages/tiles
out=${6:-$R/data/raw/notes-source/pages/tiles/$f-crop-$2-$3-$4-$5.png}
W=2380; H=3167   # page size at 500 ppi (342 x 455 pt)
x=$(printf "%.0f" $(( $2*W ))); y=$(printf "%.0f" $(( $3*H ))); w=$(printf "%.0f" $(( ($4-$2)*W ))); h=$(printf "%.0f" $(( ($5-$3)*H )))
(( x<1 )) && x=1; (( y<1 )) && y=1
pdftoppm -f $n -l $n -r 500 -x $x -y $y -W $w -H $h -png $P ${out%.png}
mv ${out%.png}*.png $out 2>/dev/null
echo $out
