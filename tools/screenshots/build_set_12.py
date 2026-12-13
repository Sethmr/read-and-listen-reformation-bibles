#!/usr/bin/env python3
"""Compose the 1.2 store sets of one edition from its raw captures.

    python3 -I tools/screenshots/build_set_12.py <edition> <class> [shot id ...]

edition: geneva, martin, reinavalera, diodati. class and where its shots go:

    phone          appstore/iphone-6.9 (1320 x 2868) and appstore/iphone-6.3 (1206 x 2622)
    pad            appstore/ipad-13 (2064 x 2752)
    duo-outer      appstore/duo-outer (1398 x 2034)
    duo-inner      appstore/duo-inner (2853 x 2007)
    mac            appstore/mac (2880 x 1800)
    android-phone  play/phone (1080 x 1920)
    android-tab7   play/tablet-7 (1920 x 1080)
    android-tab10  play/tablet-10 (2560 x 1440)

Raw captures: .build/screenshots/raw-1.2/<edition>/<class>/<id>.png (android-tab7 and
android-tab10 share the android-tablet captures). Shots and their order: shots-1.2.json (Apple)
or shots-android-1.2.json (Android). Caption words: captions-1.2.json, in the edition's language
(Geneva en, Martin fr, Reina-Valera es, Diodati it). Ground: the 1599 leaves for Geneva, plain rag
paper for the other three (their text is not the 1599 English page). Output: JPEG at quality 0.92
in docs/store/screenshots/1.2/<edition>/<store>/<slot>/, and a contact sheet per slot in
docs/store/screenshots/1.2/_sheets/.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
LANG = {"geneva": "en", "martin": "fr", "reinavalera": "es", "diodati": "it"}
# class -> (shots file, raw folder, [(store, slot, width, height)], compose options)
CLASSES = {
    "phone": ("shots-1.2.json", "phone", [("appstore", "iphone-6.9", 1320, 2868), ("appstore", "iphone-6.3", 1206, 2622)],
              ["--device", "phone", "--trim", "160"]),
    "pad": ("shots-1.2.json", "pad", [("appstore", "ipad-13", 2064, 2752)], ["--device", "pad", "--trim", "60"]),
    "duo-outer": ("shots-1.2.json", "duo-outer", [("appstore", "duo-outer", 1398, 2034)],
                  ["--device", "duo", "--trim", "0", "--crop", "0,0,1170,2034"]),
    "duo-inner": ("shots-1.2.json", "duo-inner", [("appstore", "duo-inner", 2853, 2007)], ["--device", "duo", "--trim", "60"]),
    "mac": ("shots-mac-1.2.json", "mac", [("appstore", "mac", 2880, 1800)], ["--device", "mac"]),
    "android-phone": ("shots-android-1.2.json", "android-phone", [("play", "phone", 1080, 1920)],
                      ["--device", "android", "--trim", "90"]),
    "android-tab7": ("shots-android-1.2.json", "android-tablet", [("play", "tablet-7", 1920, 1080)], ["--device", "tablet", "--trim", "60"]),
    "android-tab10": ("shots-android-1.2.json", "android-tablet", [("play", "tablet-10", 2560, 1440)], ["--device", "tablet", "--trim", "60"]),
}


# Full-screen classes: the capture itself at a store size, no caption and no frame (the store lane
# and Apple's guidance: the app's own screen; a caption band would cover the read-along).
# vision: the simulator leaves the window small in the room, so the shot is the middle 66% of the
# capture (the window, its ornament and some of the room) enlarged 1.52 times to 3840 x 2160.
PLAIN = {
    "tv": ("appstore", "appletv", 3840, 2160, None, ".jpg"),
    "vision": ("appstore", "vision", 3840, 2160, (653, 486, 653 + 2534, 486 + 1425), ".jpg"),
    "watch": ("appstore", "watch", 422, 514, None, ".png"),
    "android-tv": ("play", "tv", 1920, 1080, None, ".jpg"),
}


def plain(edition, cls):
    from PIL import Image
    store, slot, w, h, crop, ext = PLAIN[cls]
    raw = os.path.join(ROOT, ".build", "screenshots", "raw-1.2", edition, cls)
    out = os.path.join(ROOT, "docs", "store", "screenshots", "1.2", edition, store, slot)
    os.makedirs(out, exist_ok=True)
    for f in sorted(os.listdir(raw)):
        if not f.endswith(".png"):
            continue
        im = Image.open(os.path.join(raw, f)).convert("RGB")  # RGB: no alpha channel
        if crop:
            im = im.crop(crop)
        if im.size != (w, h):
            im = im.resize((w, h), Image.LANCZOS)
        dest = os.path.join(out, f[:-4] + ext)
        im.save(dest, quality=92) if ext == ".jpg" else im.save(dest, optimize=True)
        print(os.path.relpath(dest, ROOT))
    sheet(out, os.path.join(ROOT, "docs", "store", "screenshots", "1.2", "_sheets", f"{edition}-{store}-{slot}.jpg"), ext)


def shots_for(edition, cls):
    shots_file, _, _, _ = CLASSES[cls]
    shots = json.load(open(os.path.join(HERE, shots_file)))["shots"]
    key = "android-tablet" if cls.startswith("android-tab") else cls
    out = []
    for s in shots:
        if "only" in s and key not in s["only"] and cls not in s["only"]:
            continue
        if "editions" in s and edition not in s["editions"]:
            continue
        out.append(s)
    return out


def words(scene, lang):
    caps = json.load(open(os.path.join(HERE, "captions-1.2.json")))
    entry = caps["scenes"][scene].get(lang)
    if entry is None and caps.get("status") == "placeholder":
        entry = caps["scenes"][scene]["en"]  # layout only, until the store lane's words arrive
    return entry["kicker"], entry["caption"].replace(" / ", "\n")


def main():
    edition, cls, *want = sys.argv[1:]
    if cls in PLAIN:
        return plain(edition, cls)
    lang = LANG[edition]
    shots_file, raw_class, slots, opts = CLASSES[cls]
    raw = os.path.join(ROOT, ".build", "screenshots", "raw-1.2", edition, raw_class)
    binary = os.path.join(ROOT, ".build", "screenshots", "compose_12")
    src = os.path.join(HERE, "compose_12.swift")
    if not os.path.exists(binary) or os.path.getmtime(binary) < os.path.getmtime(src):
        subprocess.run(["swiftc", "-O", "-o", binary, src], check=True)
    mine = shots_for(edition, cls)
    texts = {s["id"]: words(s["scene"], lang) for s in mine}
    ground = "leaves" if edition == "geneva" else "paper"
    for store, slot, w, h in slots:
        size = round(132 * (w * h / (1320 * 2868)) ** 0.5)
        side = w > h * 1.5 and cls != "mac"  # compose_12's side column (never the Mac laptop)
        if side:
            size = round(size * 1.25)  # the side column (compose_12, wide shots) has the room
        # the room kept for captions is the set's longest, so the devices stand at one height
        lines = subprocess.run([binary, "lines", str(round(w * 0.40)) if side else str(w), str(size)]
                               + [c for _, c in texts.values()], capture_output=True, text=True, check=True).stdout.strip()
        out = os.path.join(ROOT, "docs", "store", "screenshots", "1.2", edition, store, slot)
        os.makedirs(out, exist_ok=True)
        for i, s in enumerate(mine):
            if want and s["id"] not in want:
                continue
            path = os.path.join(raw, s["id"] + ".png")
            if not os.path.exists(path):
                print(f"missing {path}", file=sys.stderr)
                continue
            kicker, caption = texts[s["id"]]
            extra = []
            c = s.get("callout_by_edition", {}).get(edition) or s.get("callout")
            c = c.get(cls, c.get("phone" if cls == "android-phone" else "", "")) if isinstance(c, dict) else (c or "")
            if c == "mark":
                extra += ["--callout-mark"]
            elif c:
                extra += ["--callout-lines", c]
            if kicker:
                extra += ["--kicker", kicker]
            t = s.get("trim", {}).get(cls)
            if t:
                extra += ["--trim-at", str(t)]
            dest = os.path.join(out, s["id"] + ".jpg")
            subprocess.run([binary, path, caption.replace("\n", "\\n"), dest, str(w), str(h)] + opts
                           + ["--caption-size", str(size), "--caption-lines", lines, "--panel", str(i), "--of", str(len(mine)),
                              "--assets", os.path.join(HERE, "assets"), "--ground", ground] + extra, check=True)
            print(os.path.relpath(dest, ROOT))
        sheet(out, os.path.join(ROOT, "docs", "store", "screenshots", "1.2", "_sheets", f"{edition}-{store}-{slot}.jpg"))


def sheet(folder, dest, ext=".jpg"):
    from PIL import Image
    files = sorted(f for f in os.listdir(folder) if f.endswith(ext))
    if not files:
        return
    h = 900
    ims = [Image.open(os.path.join(folder, f)).convert("RGB") for f in files]
    ims = [im.resize((round(im.width * h / im.height), h), Image.LANCZOS) for im in ims]
    g = 12
    out = Image.new("RGB", (sum(im.width for im in ims) + g * (len(ims) + 1), h + 2 * g), (40, 32, 24))
    x = g
    for im in ims:
        out.paste(im, (x, g)); x += im.width + g
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    out.save(dest, quality=80)
    print(os.path.relpath(dest, ROOT))


if __name__ == "__main__":
    main()
