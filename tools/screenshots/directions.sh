#!/bin/zsh
# Render the three 1.1 style directions on three shots each, and one contact sheet.
#
#   tools/screenshots/directions.sh
#
# Reads the raw captures in .build/screenshots/raw/, writes the full-size shots to
# .build/screenshots/directions/<style>/ and the contact sheet to
# docs/store/screenshots/1.1-directions/sheet.jpg (rows = directions).
set -e
here=${0:A:h}; root=${here:h:h}
raw=$root/.build/screenshots/raw; out=$root/.build/screenshots/directions; sheet=$root/docs/store/screenshots/1.1-directions
mkdir -p $sheet
bin=$root/.build/screenshots/compose_premium
[[ -x $bin && $bin -nt $here/compose_premium.swift ]] || swiftc -O -o $bin $here/compose_premium.swift
read_cap="The 1599 Geneva Bible,\nset like a book"
listen_cap="Listen as every word\nis marked"
spread_cap="Opens like a book\non a wide screen"
for style in binding paper lamplight; do
  mkdir -p $out/$style
  $bin $style $raw/phone/01-read.png "$read_cap" $out/$style/phone-01-read.png 1320 2868 \
    --kicker "Read" --callout 50,470,960,180 --panel 0 --of 2 --assets $here/assets
  $bin $style $raw/phone/02-listen.png "$listen_cap" $out/$style/phone-02-listen.png 1320 2868 \
    --kicker "Listen" --callout 30,850,1170,180 --panel 1 --of 2 --assets $here/assets
  $bin $style $raw/pad/07-spread.png "$spread_cap" $out/$style/pad-07-spread.png 2064 2752 \
    --kicker "Two pages" --panel 0 --of 1 --assets $here/assets
  echo "$style done"
done
python3 - $out $sheet <<'PY'
import sys, os
from PIL import Image, ImageDraw, ImageFont
out = sys.argv[1]
rows = [("binding", "A. Gilt binding: oxblood leather and a double gilt fillet running round the set, gold Caslon captions, an enlarged line in a gilt frame."),
        ("paper", "B. Rag paper: the real 1599 leaves washed back as the ground with their red ruling, ink captions with a red initial, the app in a phone."),
        ("lamplight", "C. Lamplight: ink dark, lamplit, the Genesis woodcut initial faint in gold, big left-set captions, the screen running off the edge, the line enlarged across the shot.")]
h = 900; gap = 30; label = 90
tiles = []
for style, _ in rows:
    ims = [Image.open(f"{out}/{style}/{n}.png").convert("RGB") for n in ("phone-01-read", "phone-02-listen", "pad-07-spread")]
    tiles.append([im.resize((round(im.width * h / im.height), h), Image.LANCZOS) for im in ims])
width = max(sum(t.width for t in row) + gap * 2 for row in tiles) + 2 * gap
sheet = Image.new("RGB", (width, len(rows) * (h + label + gap) + gap), (245, 242, 236))
d = ImageDraw.Draw(sheet)
try: font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Georgia.ttf", 30)
except OSError: font = ImageFont.load_default()
y = gap
for (style, text), row in zip(rows, tiles):
    import textwrap
    for k, line in enumerate(textwrap.wrap(text, 95)[:2]):
        d.text((gap, y + 6 + k * 36), line, fill=(30, 26, 20), font=font)
    x = gap; y += label
    for i, t in enumerate(row):
        sheet.paste(t, (x, y)); x += t.width + (0 if i == 0 else gap)
    y += h + gap
sheet.save(f"{sys.argv[2]}/sheet.jpg", quality=88)
print(f"{sys.argv[2]}/sheet.jpg", sheet.size)
PY
