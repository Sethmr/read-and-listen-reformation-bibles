#!/usr/bin/env python3
"""Writes the Android TV home-screen banner of one edition, or of all four.

  python3 android/tools/make_tv_banner.py            every edition
  python3 android/tools/make_tv_banner.py martin     one

The banner is what Android TV and Google TV show for the app in their rows of apps (the
`android:banner` of the TV activity). Google asks for 320 x 180 pixels at xhdpi, with the app's
name on it. It is made from what the edition already has: its Now Playing artwork (the icon's book
with the edition's word above and its year below; make_app_icon.swift writes it) on the left, and
the app's name under the icon (the flavor's `app_name`) in EB Garamond, the bundled face, in the
artwork's gold on its dark ground.

Writes res/drawable-xhdpi/tv_banner.png in android/app/src/main (English) or
Editions/<id>/android/res (a sibling). Safe to run again; needs Pillow.
"""
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ANDROID = os.path.dirname(HERE)
ROOT = os.path.dirname(ANDROID)
MAIN_RES = os.path.join(ANDROID, "app", "src", "main", "res")
FONT = os.path.join(MAIN_RES, "font", "eb_garamond_regular.ttf")
EDITIONS = ["geneva", "reinavalera", "diodati", "martin"]
WIDTH, HEIGHT = 320, 180
GROUND = (29, 27, 28)
GOLD = (201, 164, 92)


def res_dir(edition):
    return MAIN_RES if edition == "geneva" else os.path.join(ROOT, "Editions", edition, "android", "res")


def app_name(edition):
    if edition == "geneva":
        return "Geneva"
    with open(os.path.join(ROOT, "Editions", edition, "edition.json"), encoding="utf-8") as fh:
        cfg = json.load(fh)
    return cfg["android"].get("displayName") or cfg["ios"]["displayName"]


def fit_font(text, max_width, start):
    size = start
    while size > 20:
        font = ImageFont.truetype(FONT, size)
        if font.getlength(text) <= max_width:
            return font
        size -= 2
    return ImageFont.truetype(FONT, size)


def make(edition):
    res = res_dir(edition)
    artwork = Image.open(os.path.join(res, "drawable-nodpi", "now_playing_artwork.png")).convert("RGB")
    art = artwork.resize((HEIGHT, HEIGHT), Image.LANCZOS)
    # The artwork's ground is a soft vertical gradient: carry each row's colour across the banner
    # so there is no seam where the artwork ends.
    banner = Image.new("RGB", (WIDTH, HEIGHT), GROUND)
    for y in range(HEIGHT):
        banner.paste(art.getpixel((1, y)), (0, y, WIDTH, y + 1))
    banner.paste(art, (0, 0))
    name = app_name(edition)
    left, right = HEIGHT + 4, WIDTH - 12
    draw = ImageDraw.Draw(banner)
    # Break a long name at a space, or after a hyphen ("Reina-" / "Valera").
    words = name.replace("-", "- ").split(" ")
    # One line if it fits large; otherwise two lines ("Bible" / "Martin").
    font = fit_font(name, right - left, 44)
    lines = [name]
    if font.size < 34 and len(words) > 1:
        half = len(words) // 2
        lines = [" ".join(words[:half]).replace("- ", "-"), " ".join(words[half:]).replace("- ", "-")]
        font = fit_font(max(lines, key=len), right - left, 44)
    ascent, descent = font.getmetrics()
    line_h = ascent + descent
    top = (HEIGHT - line_h * len(lines)) // 2
    for i, line in enumerate(lines):
        w = font.getlength(line)
        draw.text((left + (right - left - w) / 2, top + i * line_h), line, font=font, fill=GOLD)
    out_dir = os.path.join(res, "drawable-xhdpi")
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, "tv_banner.png")
    banner.save(out, optimize=True)
    print(f"{edition}: {out} ({name!r}, {len(lines)} line(s), {font.size} px)")


if __name__ == "__main__":
    for e in (sys.argv[1:] or EDITIONS):
        if e not in EDITIONS:
            sys.exit(f"unknown edition {e!r}; one of {', '.join(EDITIONS)}")
        make(e)
