#!/bin/zsh
# usage: ocr_page.sh N  -> ocr/p-NNN.txt
R=$(cd "$(dirname "$0")/../.." && pwd)
P=$R/data/raw/notes-source/ia-1599-scan/English-1599-Geneva-Bible.pdf
D=$R/data/raw/notes-source/pages/ocr; mkdir -p $D
n=$1; f=$(printf "%03d" $n)
[ -s $D/p-$f.txt ] && exit 0
pdftoppm -f $n -l $n -r 200 -gray -png $P $D/tmp-$f
img=$(ls $D/tmp-$f*.png | head -1)
tesseract $img $D/p-$f --psm 3 >/dev/null 2>&1
mv $img $D/../trash-ocr.png
