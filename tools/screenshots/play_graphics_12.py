#!/usr/bin/env python3
"""The Google Play graphics of the 1.2 listings: the 512 icon, the 1024 x 500 feature graphic and
the 1280 x 720 Android TV banner, for one edition or all four.

    python3 tools/screenshots/play_graphics_12.py [edition ...]     (needs Pillow; run from anywhere)

Writes docs/store/screenshots/1.2/<edition>/play/{icon,feature-graphic,tv-banner}/.
- Icon: Geneva's approved 512 icon (docs/store/play/graphics/icon-512.png); a sibling's is rendered
  by tools/make_app_icon.swift (--word/--year from its edition.json, --play), into the build folder
  first, so nothing else in the repo is written.
- Feature graphic: the layout of Geneva's 1.0 graphic (docs/store/play/graphics/
  feature-graphic-1024x500.png): the edition's own icon picture on the dark ground, its name in
  EB Garamond, a gold rule, the store lane's line in gold (a grey line under it, if given). Geneva keeps
  its 1.0 file, which is still true. The words are captions-1.2.json's "feature" entry.
- TV banner: android/tools/make_tv_banner.py's design (Now Playing artwork on the left, the app's
  name in gold), drawn at 1280 x 720 instead of 320 x 180.
All three are flattened to RGB except the icon, which Play takes as 32-bit PNG.
"""
import json
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
FONT = os.path.join(ROOT, "android", "app", "src", "main", "res", "font", "eb_garamond_regular.ttf")
GROUND = (17, 17, 19)
GOLD = (201, 164, 92)
INK = (226, 222, 214)
GREY = (140, 138, 134)
LANG = {"geneva": "en", "martin": "fr", "reinavalera": "es", "diodati": "it"}


def res_dir(edition):
    if edition == "geneva":
        return os.path.join(ROOT, "android", "app", "src", "main", "res")
    return os.path.join(ROOT, "Editions", edition, "android", "res")


def edition_cfg(edition):
    if edition == "geneva":
        return {"icon": {"word": "BIBLE", "year": "1599"}}
    return json.load(open(os.path.join(ROOT, "Editions", edition, "edition.json"), encoding="utf-8"))


def words(edition):
    caps = json.load(open(os.path.join(HERE, "captions-1.2.json"), encoding="utf-8"))
    f = caps["scenes"]["feature"]
    return f.get(LANG[edition]) or f["en"]


def fit(text, width, start, least=20):
    size = start
    while size > least:
        font = ImageFont.truetype(FONT, size)
        if font.getlength(text) <= width:
            return font
        size -= 2
    return ImageFont.truetype(FONT, size)


def out_dir(edition, slot):
    d = os.path.join(ROOT, "docs", "store", "screenshots", "1.2", edition, "play", slot)
    os.makedirs(d, exist_ok=True)
    return d


def icon(edition):
    dest = os.path.join(out_dir(edition, "icon"), "icon-512.png")
    if edition == "geneva":
        shutil.copyfile(os.path.join(ROOT, "docs", "store", "play", "graphics", "icon-512.png"), dest)
    else:
        cfg = edition_cfg(edition)["icon"]
        scratch = os.path.join(ROOT, ".build", "screenshots", "icons", edition)
        os.makedirs(scratch, exist_ok=True)
        subprocess.run(["swift", os.path.join(ROOT, "tools", "make_app_icon.swift"), "--word", cfg["word"], "--year", cfg["year"],
                        "--out", scratch, "--play", os.path.join(scratch, "icon-512.png")], check=True, cwd=ROOT,
                       stdout=subprocess.DEVNULL)
        shutil.copyfile(os.path.join(scratch, "icon-512.png"), dest)
    return dest


def feature(edition):
    dest = os.path.join(out_dir(edition, "feature-graphic"), "feature-graphic.png")
    if edition == "geneva":
        shutil.copyfile(os.path.join(ROOT, "docs", "store", "play", "graphics", "feature-graphic-1024x500.png"), dest)
        return dest
    w = words(edition)
    W, H = 1024, 500
    img = Image.new("RGB", (W, H), GROUND)
    art = Image.open(os.path.join(res_dir(edition), "drawable-nodpi", "now_playing_artwork.png")).convert("RGB")
    # the artwork sits on its own dark ground: blend its edge into the graphic's
    a = art.resize((340, 340), Image.LANCZOS)
    mask = Image.new("L", a.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, a.width - 1, a.height - 1), radius=60, fill=255)
    img.paste(a, (70, (H - a.height) // 2), mask)
    d = ImageDraw.Draw(img)
    left, right = 470, W - 50
    name = fit(w["name"], right - left, 84)
    top = 128 if w.get("line") else 158  # with no grey line the block sits lower, centred
    d.text((left, top), w["name"], font=name, fill=INK)
    y = top + name.getmetrics()[0] + name.getmetrics()[1] + 4
    d.line((left + 3, y, left + 150, y), fill=GOLD, width=3)
    sub = fit(w["sub"], right - left, 40)
    d.text((left, y + 22), w["sub"], font=sub, fill=GOLD)
    if w.get("line"):
        line = fit(w["line"], right - left, 30)
        d.text((left, y + 22 + 62), w["line"], font=line, fill=GREY)
    img.save(dest, optimize=True)
    return dest


def banner(edition):
    W, H = 1280, 720
    dest = os.path.join(out_dir(edition, "tv-banner"), "tv-banner.png")
    art = Image.open(os.path.join(res_dir(edition), "drawable-nodpi", "now_playing_artwork.png")).convert("RGB").resize((H, H), Image.LANCZOS)
    img = Image.new("RGB", (W, H))
    for y in range(H):
        img.paste(art.getpixel((2, y)), (0, y, W, y + 1))
    img.paste(art, (0, 0))
    name = words(edition)["name"]
    left, right = H + 16, W - 48
    font = fit(name, right - left, 176, 60)
    lines = [name]
    parts = name.replace("-", "- ").split(" ")
    if font.size < 136 and len(parts) > 1:
        half = len(parts) // 2
        lines = [" ".join(parts[:half]).replace("- ", "-"), " ".join(parts[half:]).replace("- ", "-")]
        font = fit(max(lines, key=len), right - left, 176, 60)
    asc, desc = font.getmetrics()
    top = (H - (asc + desc) * len(lines)) // 2
    d = ImageDraw.Draw(img)
    for i, l in enumerate(lines):
        d.text((left + (right - left - font.getlength(l)) / 2, top + i * (asc + desc)), l, font=font, fill=GOLD)
    img.save(dest, optimize=True)
    return dest


if __name__ == "__main__":
    for e in sys.argv[1:] or list(LANG):
        for f in (icon, feature, banner):
            print(os.path.relpath(f(e), ROOT))
