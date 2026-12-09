#!/usr/bin/env python3
"""Renders the family's app icons the way Apple's systems will show them, onto one sheet.

For each app in docs/icon/family it runs Apple's ictool on the Icon Composer document; for the
first (the English app) it renders every appearance at large and at real Home Screen sizes.
Writes docs/icon/sheet.png and docs/icon/renders/.

    python3 tools/icon_sheet.py

Run from the repo root, after tools/make_app_icon.swift has written the family. Needs Xcode
(for Icon Composer's ictool) and Pillow.
"""
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ICTOOL = "/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
ROOT = Path("docs/icon")
FAMILY = [("en-1599", "English: BIBLE 1599"), ("es-1865", "Spanish: BIBLIA 1865"),
          ("fr-1744", "French: BIBLE 1744"), ("it-1641", "Italian: BIBBIA 1641")]
APPEARANCES = [("Default", "Default"), ("Dark", "Dark"), ("ClearLight", "Clear, light"),
               ("ClearDark", "Clear, dark"), ("TintedLight", "Tinted, light"), ("TintedDark", "Tinted, dark")]
# Pixel sizes an iPhone really draws: Home Screen at 3x, Home Screen at 2x and Spotlight, Settings, notifications.
TRUE_SIZES = [(180, 60, 3), (120, 60, 2), (87, 29, 3), (60, 20, 3)]
LIGHT = ("#dfe5ec", "#b9c4d1", "#39424d")
DARK = ("#1b1e24", "#0c0d10", "#aeb6c0")


def render(icon: Path, out: Path, rendition: str, points: int, scale: int, generation: str | None = None) -> Image.Image:
    cmd = [ICTOOL, str(icon), "--export-image", "--output-file", str(out), "--platform", "iOS",
           "--rendition", rendition, "--width", str(points), "--height", str(points), "--scale", str(scale)]
    if generation:
        cmd += ["--design-generation", generation]
    subprocess.run(cmd, check=True, capture_output=True)
    return Image.open(out).convert("RGBA")


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", size, index=1 if bold else 0)


def gradient(width: int, height: int, top: str, bottom: str) -> Image.Image:
    band = Image.new("RGB", (1, height))
    a, b = Image.new("RGB", (1, 1), top).getpixel((0, 0)), Image.new("RGB", (1, 1), bottom).getpixel((0, 0))
    for y in range(height):
        t = y / max(1, height - 1)
        band.putpixel((0, y), tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3)))
    return band.resize((width, height))


def shrink(image: Image.Image, size: int) -> Image.Image:
    return image.resize((size, size), Image.LANCZOS)


def main() -> None:
    renders = ROOT / "renders"
    if renders.exists():
        shutil.rmtree(renders)
    renders.mkdir(parents=True)
    icon = ROOT / "family" / FAMILY[0][0] / "AppIcon.icon"

    cell, gap, margin = 360, 40, 56
    width = margin * 2 + cell * 6 + gap * 5
    height = 110 + cell + 60 + 250 * 2 + 40 + 460 + 370 + margin
    sheet = Image.new("RGB", (width, height), "#23262b")
    sheet.paste(gradient(width, 110 + cell + 60, "#8a97a6", "#5f6b7a"), (0, 0))
    draw = ImageDraw.Draw(sheet)
    draw.text((margin, 34), "Geneva Bible app icon: rendered by Icon Composer (iOS 27 glass)", fill="#ffffff", font=font(40, bold=True))

    with tempfile.TemporaryDirectory() as tmp_name:
        tmp = Path(tmp_name)

        # Every appearance, large.
        y = 110
        home = {}
        for i, (key, name) in enumerate(APPEARANCES):
            image = render(icon, tmp / f"{key}.png", key, 1024, 1)
            shrink(image, 512).save(renders / f"{key}-512.png")
            home[key] = render(icon, renders / f"{key}-180.png", key, 60, 3)
            x = margin + i * (cell + gap)
            image = shrink(image, cell)
            sheet.paste(image, (x, y), image)
            draw.text((x + 4, y + cell + 12), name, fill="#eef2f6", font=font(22))

        # True size, on a light and a dark wallpaper.
        y += cell + 60
        small = [(px, render(icon, renders / f"Default-{px}.png", "Default", pt, sc)) for px, pt, sc in TRUE_SIZES[1:]]
        for band, (top, bottom, ink) in enumerate((LIGHT, DARK)):
            by = y + band * 250
            sheet.paste(gradient(width, 250, top, bottom), (0, by))
            x = margin
            for key, name in APPEARANCES:
                sheet.paste(home[key], (x, by + 22), home[key])
                draw.text((x, by + 210), f"{name}, 180 px", fill=ink, font=font(16))
                x += 180 + 60
            x += 60
            for px, image in small:
                sheet.paste(image, (x, by + 22 + (180 - px)), image)
                draw.text((x, by + 210), f"{px} px", fill=ink, font=font(16))
                x += px + 50

        # The family.
        y += 250 * 2 + 40
        draw.text((margin, y), "The family: one icon per language", fill="#c9d0d8", font=font(24, bold=True))
        for i, (folder, label) in enumerate(FAMILY):
            other = ROOT / "family" / folder / "AppIcon.icon"
            big = render(other, tmp / "f.png", "Default", 1024, 1)
            shrink(big, 512).save(renders / f"{folder}-512.png")
            x = margin + i * 590
            image = shrink(big, 300)
            sheet.paste(image, (x, y + 50), image)
            tiny = render(other, renders / f"{folder}-180.png", "Default", 60, 3)
            sheet.paste(tiny, (x + 320, y + 50 + 120), tiny)
            draw.text((x + 4, y + 50 + 300 + 14), label, fill="#c9d0d8", font=font(22))

        # iOS 26's glass, and the flat artwork.
        y += 440 + 20
        draw.text((margin, y), "On iOS 26 (its glass is drawn differently)", fill="#c9d0d8", font=font(24, bold=True))
        older = render(icon, tmp / "ios26.png", "Default", 1024, 1, "26")
        shrink(older, 512).save(renders / "Default-ios26-512.png")
        image = shrink(older, 300)
        sheet.paste(image, (margin, y + 50), image)
        tiny = render(icon, renders / "Default-ios26-180.png", "Default", 60, 3, "26")
        sheet.paste(tiny, (margin + 320, y + 50 + 120), tiny)
        x = margin + 590 * 2
        draw.text((x, y), "Flat artwork, no glass (Google Play, the website)", fill="#c9d0d8", font=font(24, bold=True))
        flat = Image.open(ROOT / "family" / FAMILY[0][0] / "flat-1024.png").convert("RGB")
        sheet.paste(shrink(flat, 300), (x, y + 50))
        sheet.paste(shrink(flat, 180), (x + 320, y + 50 + 120))

    sheet.save(ROOT / "sheet.png")
    print(f"Wrote {ROOT / 'sheet.png'}")


if __name__ == "__main__":
    main()
