#!/bin/zsh
# Fills the two narration asset packs with hard links to one edition's audio (the audio is
# not in git and is about 1.2 GB, so it is linked, not copied). Run from anywhere; safe to
# run again. Old Testament books go to narration_ot, New Testament books to narration_nt.
#
#   tools/link_audio.sh               the English app: Geneva/Resources/Audio
#   tools/link_audio.sh reinavalera   a sibling edition: Editions/reinavalera/Bundle/Audio
#
# The packs are shared by every edition's build, so they hold whichever edition was linked
# last: link, then bundle, one edition at a time (tools/bundle_release.sh does both).
set -eu
here=${0:A:h}
root=${here:h}
edition=${1:-geneva}
if [[ $edition == geneva ]]; then audio=${root:h}/Geneva/Resources/Audio; else audio=${root:h}/Editions/$edition/Bundle/Audio; fi
[[ -d $audio ]] || { print -u2 "No audio at $audio (see the repo README, 'Rebuild the voice pack')"; exit 1 }
nt=(MAT MRK LUK JHN ACT ROM 1CO 2CO GAL EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV)
for pack in ot nt; do
  dir=$root/narration_$pack/src/main/assets/audio
  rm -rf $dir
  mkdir -p $dir
done
count=0
for f in $audio/*.m4a; do
  name=${f:t}
  book=${name%%-*}
  if (( ${nt[(Ie)$book]} )); then pack=nt; else pack=ot; fi
  ln $f $root/narration_$pack/src/main/assets/audio/$name
  count=$((count + 1))
done
print "Linked $count files: $(ls $root/narration_ot/src/main/assets/audio | wc -l | tr -d ' ') Old Testament, $(ls $root/narration_nt/src/main/assets/audio | wc -l | tr -d ' ') New Testament"
