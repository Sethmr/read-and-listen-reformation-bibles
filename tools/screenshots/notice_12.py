#!/usr/bin/env python3
"""The Android verse shot without the system's quick settings.

    python3 tools/screenshots/notice_12.py <edition> <android-phone|android-tablet>

The emulator's quick-settings tiles name its carrier (demo mode does not reach them, and
SystemUI keeps its own tile list). The notification itself is the app's own, in its language
(capture_android_12.sh sets the system language through Settings, so the card's time is too).

So: capture_android_12.sh keeps the expanded shade as 08-verses-shade.png and the shade's UI
dump as 08-verses-shade.xml; this cuts the notification card out of the capture, pixel for pixel
(its bounds from the dump: the app's notification row; its rounded corners kept),
and lays it under the status bar of the app's reading screen (02-read.png, the same Psalm 23 in
the night theme the verse shot opens), with a soft shadow, where a notification would show.
The card is not redrawn or retouched. Writes 08-verses.png beside them.
"""
import os, re, sys
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
# per class: where the card goes on the app's screen (its top) and its corner radius
CLASS = {
    "android-phone": {"top": 150, "radius": 60},
    "android-tablet": {"top": 80, "radius": 44},
}


NAMES = {"geneva": "Geneva", "martin": "Bible Martin", "reinavalera": "Reina-Valera", "diodati": "Diodati"}


def card_box(xml_path, edition):
    """The bounds of the app's notification row in the shade's UI dump (the row holding the app's
    name: the system may have posted a notice of its own beside it)."""
    import xml.etree.ElementTree as ET
    rows = []
    for node in ET.parse(xml_path).iter("node"):
        if node.get("resource-id", "").endswith("expandableNotificationRow"):
            if any(n.get("text") == NAMES[edition] for n in node.iter("node")):
                rows.append(tuple(map(int, re.findall(r"\d+", node.get("bounds")))))
    if len(rows) != 1:
        sys.exit(f"{xml_path}: {len(rows)} notification rows of {NAMES[edition]}, want one")
    return rows[0]


def main():
    edition, cls = sys.argv[1:3]
    raw = os.path.join(ROOT, ".build", "screenshots", "raw-1.2", edition, cls)
    shade = Image.open(os.path.join(raw, "08-verses-shade.png")).convert("RGB")
    app = Image.open(os.path.join(raw, "02-read.png")).convert("RGB")
    k = CLASS[cls]
    l, t, r, b = card_box(os.path.join(raw, "08-verses-shade.xml"), edition)
    rad = k["radius"]
    card = shade.crop((l, t, r, b))
    mask = Image.new("L", card.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, card.width - 1, card.height - 1), radius=rad, fill=255)
    # shadow
    out = app.copy()
    sh = Image.new("L", out.size, 0)
    y0 = k["top"]
    ImageDraw.Draw(sh).rounded_rectangle((l, y0 + 10, r, y0 + card.height + 14), radius=rad, fill=150)
    sh = sh.filter(ImageFilter.GaussianBlur(22))
    out.paste(Image.new("RGB", out.size, (0, 0, 0)), (0, 0), sh)
    out.paste(card, (l, y0), mask)
    dest = os.path.join(raw, "08-verses.png")
    out.save(dest)
    print(dest, (l, t, r, b))


if __name__ == "__main__":
    main()
