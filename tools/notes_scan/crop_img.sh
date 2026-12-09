#!/bin/zsh
# usage: crop_img.sh IMAGE X0 Y0 X1 Y1 [OUT]   (fractions of the image, 0..1) -> a crop at full size
# For page images that are not pages of the 1599 PDF, such as the 1594 printing's leaves in
# data/raw/notes-source/ia-1594-pages/nNNN.jpg. Prints the path of the crop.
img=$1
W=$(sips -g pixelWidth $img | awk '/pixelWidth/{print $2}')
H=$(sips -g pixelHeight $img | awk '/pixelHeight/{print $2}')
x=$(printf "%.0f" $(( $2*W ))); y=$(printf "%.0f" $(( $3*H ))); w=$(printf "%.0f" $(( ($4-$2)*W ))); h=$(printf "%.0f" $(( ($5-$3)*H )))
(( x<1 )) && x=1; (( y<1 )) && y=1   # sips ignores an offset of 0
(( x+w>W )) && w=$(( W-x )); (( y+h>H )) && h=$(( H-y ))
out=${6:-${img%.*}-crop-$2-$3-$4-$5.png}
sips -s format png -c $h $w --cropOffset $y $x $img --out $out >/dev/null
echo $out
