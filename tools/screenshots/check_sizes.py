#!/usr/bin/env python3
"""Check the 1.2 store screenshot sets before anything is uploaded.

    python3 -I tools/screenshots/check_sizes.py [root]      # default docs/store/screenshots/1.2
    python3 -I tools/screenshots/check_sizes.py --selftest  # breaks a good set and proves each break is caught

The tree is <root>/<app>/<store>/<slot>/<file>, with store `appstore` or `play`. Every file is
opened and checked against the slot's rules below: an accepted pixel size, a real JPEG or PNG
(the bytes, not the extension), no alpha channel where the store refuses one, the file size limit,
the number of files the slot takes, and the same Watch size across an app. INDEX.md beside the
apps must name every file, and every file it names must exist.

The sizes were read on 2026-12-10 from App Store Connect Help, "Screenshot specifications"
(developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)
and Play Console Help, "Add preview assets to showcase your app" (support.google.com/googleplay/
android-developer/answer/9866151). Exit status 1 if anything is wrong.
"""
import os
import re
import shutil
import struct
import sys
import tempfile
import zlib

APPS = ("geneva", "martin", "reinavalera", "diodati")


def portrait_and_landscape(*sizes):
    out = set()
    for w, h in sizes:
        out.add((w, h)); out.add((h, w))
    return out


# slot -> rules. sizes: exact sizes accepted (None: use ratio/min/max). count: (least, most).
APPSTORE = {
    # iPhone with Dynamic Island (large display): 6.9-inch
    "iphone-6.9": dict(sizes=portrait_and_landscape((1320, 2868), (1290, 2796), (1260, 2736)), count=(1, 10)),
    # iPhone with Dynamic Island (medium display): the slot App Store Connect requires
    "iphone-6.3": dict(sizes=portrait_and_landscape((1206, 2622), (1179, 2556)), count=(1, 10)),
    "ipad-13": dict(sizes=portrait_and_landscape((2064, 2752), (2048, 2732)), count=(1, 10)),
    "duo-outer": dict(sizes=portrait_and_landscape((1398, 2034)), count=(1, 10)),
    "duo-inner": dict(sizes=portrait_and_landscape((2007, 2853)), count=(1, 10)),
    "mac": dict(sizes={(1280, 800), (1440, 900), (2560, 1600), (2880, 1800)}, count=(1, 10)),
    "appletv": dict(sizes={(1920, 1080), (3840, 2160)}, count=(1, 10)),
    "vision": dict(sizes={(3840, 2160)}, count=(1, 10)),
    "watch": dict(sizes={(422, 514), (410, 502), (416, 496), (396, 484), (368, 448), (312, 390)}, count=(1, 10)),
}
# The Duo slot takes outer and inner shots together, 10 at most between them.
APPSTORE_SHARED = {("duo-outer", "duo-inner"): 10}

PLAY = {
    # 2 to 8; each side 320 to 3840; long side at most 2.3 times the short. This set keeps to
    # 9:16 at 1080 px or more, which Play asks for to be eligible for promotion.
    "phone": dict(ratio=(9, 16), side=(1080, 3840), count=(2, 8), max_bytes=8 << 20),
    # Large screens: at least 4 (Play's eligibility rule), up to 8; each side 1080 to 7680; 16:9 or 9:16
    "tablet-7": dict(ratio=(16, 9), side=(1080, 7680), count=(4, 8), max_bytes=8 << 20),
    "tablet-10": dict(ratio=(16, 9), side=(1080, 7680), count=(4, 8), max_bytes=8 << 20),
    # Android TV: at least one; 16:9, 1920 x 1080 (or 1280 x 720)
    "tv": dict(sizes={(1920, 1080), (1280, 720)}, count=(1, 8), max_bytes=8 << 20),
    "tv-banner": dict(sizes={(1280, 720)}, count=(1, 1)),
    "feature-graphic": dict(sizes={(1024, 500)}, count=(1, 1)),
    # 32-bit PNG (alpha allowed), 512 x 512, at most 1024 KB
    "icon": dict(sizes={(512, 512)}, count=(1, 1), png_only=True, alpha_ok=True, max_bytes=1024 << 10),
}
STORES = {"appstore": APPSTORE, "play": PLAY}


def read_image(path):
    """(kind, width, height, has_alpha) from the file's own bytes; kind is 'png', 'jpeg' or None."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        pos, w, h, alpha = 8, None, None, False
        while pos + 8 <= len(data):
            n, kind = struct.unpack(">I4s", data[pos:pos + 8])
            body = data[pos + 8:pos + 8 + n]
            if kind == b"IHDR":
                w, h, _depth, colour = struct.unpack(">IIBB", body[:10])
                alpha = colour in (4, 6)
            elif kind == b"tRNS":
                alpha = True
            elif kind == b"IEND":
                break
            pos += 12 + n
        return "png", w, h, alpha
    if data[:3] == b"\xff\xd8\xff":
        pos = 2
        while pos + 4 <= len(data):
            if data[pos] != 0xFF:
                pos += 1; continue
            marker = data[pos + 1]
            if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
                pos += 2; continue
            n = struct.unpack(">H", data[pos + 2:pos + 4])[0]
            if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                h, w = struct.unpack(">HH", data[pos + 5:pos + 9])
                return "jpeg", w, h, False  # JPEG has no alpha channel
            pos += 2 + n
        return "jpeg", None, None, False
    return None, None, None, False


def check_file(path, rules):
    errs = []
    kind, w, h, alpha = read_image(path)
    ext = os.path.splitext(path)[1].lower()
    if kind is None:
        return [f"{path}: not a PNG or JPEG"]
    if (ext == ".png") != (kind == "png") or ext not in (".png", ".jpg", ".jpeg"):
        errs.append(f"{path}: extension {ext} but the bytes are {kind}")
    if rules.get("png_only") and kind != "png":
        errs.append(f"{path}: must be PNG")
    if w is None:
        return errs + [f"{path}: size unreadable"]
    if alpha and not rules.get("alpha_ok"):
        errs.append(f"{path}: has an alpha channel (the store refuses transparency)")
    if "sizes" in rules and (w, h) not in rules["sizes"]:
        errs.append(f"{path}: {w} x {h} is not an accepted size ({', '.join(f'{a}x{b}' for a, b in sorted(rules['sizes']))})")
    if "ratio" in rules:
        a, b = rules["ratio"]
        if not (w * b == h * a or w * a == h * b):
            errs.append(f"{path}: {w} x {h} is not {a}:{b} or {b}:{a}")
        lo, hi = rules["side"]
        if not (lo <= min(w, h) and max(w, h) <= hi):
            errs.append(f"{path}: {w} x {h} has a side outside {lo} to {hi}")
    if "max_bytes" in rules and os.path.getsize(path) > rules["max_bytes"]:
        errs.append(f"{path}: {os.path.getsize(path)} bytes, over {rules['max_bytes']}")
    return errs


def images_in(folder):
    return sorted(f for f in os.listdir(folder) if not f.startswith(".") and os.path.isfile(os.path.join(folder, f)))


def check_tree(root, quiet=False):
    errs, counts = [], {}
    if not os.path.isdir(root):
        return [f"{root}: no such folder"], counts
    seen = []
    for app in sorted(os.listdir(root)):
        ap = os.path.join(root, app)
        if not os.path.isdir(ap) or app.startswith((".", "_")):
            continue
        if app not in APPS:
            errs.append(f"{ap}: unknown app (want one of {', '.join(APPS)})"); continue
        watch_sizes = set()
        for store in sorted(os.listdir(ap)):
            sp = os.path.join(ap, store)
            if not os.path.isdir(sp):
                continue
            if store not in STORES:
                errs.append(f"{sp}: unknown store (appstore or play)"); continue
            slot_counts = {}
            for slot in sorted(os.listdir(sp)):
                fp = os.path.join(sp, slot)
                if not os.path.isdir(fp):
                    continue
                rules = STORES[store].get(slot)
                if rules is None:
                    errs.append(f"{fp}: unknown slot for {store} ({', '.join(STORES[store])})"); continue
                files = images_in(fp)
                least, most = rules["count"]
                if not least <= len(files) <= most:
                    errs.append(f"{fp}: {len(files)} files, the slot takes {least} to {most}")
                slot_counts[slot] = len(files)
                counts[f"{app}/{store}/{slot}"] = len(files)
                for f in files:
                    p = os.path.join(fp, f)
                    seen.append(os.path.relpath(p, root))
                    errs += check_file(p, rules)
                    if slot == "watch":
                        kind, w, h, _ = read_image(p); watch_sizes.add((w, h))
            if store == "appstore":
                for group, most in APPSTORE_SHARED.items():
                    n = sum(slot_counts.get(s, 0) for s in group)
                    if n > most:
                        errs.append(f"{sp}: {' + '.join(group)} hold {n} files; the slot takes {most}")
        if len(watch_sizes) > 1:
            errs.append(f"{ap}: Apple Watch shots in more than one size {sorted(watch_sizes)}; App Store Connect wants one")
    index = os.path.join(root, "INDEX.md")
    if os.path.exists(index):
        text = open(index, encoding="utf-8").read()
        named = set(re.findall(r"`((?:%s)/(?:appstore|play)/[^`]+\.(?:png|jpe?g))`" % "|".join(APPS), text))
        for s in seen:
            if s not in named:
                errs.append(f"INDEX.md does not name {s}")
        for n in sorted(named - set(seen)):
            errs.append(f"INDEX.md names {n}, which does not exist")
    elif seen:
        errs.append(f"{index}: missing")
    return errs, counts


# --- self-test: a good tree passes, and each break below is caught --------------------------------

def write_png(path, w, h, alpha=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    colour, bpp = (6, 4) if alpha else (2, 3)
    raw = b"".join(b"\x00" + b"\x80" * (w * bpp) for _ in range(h))
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, colour, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def write_jpeg_header(path, w, h):
    # SOI, a baseline SOF0 frame header with the size, EOI: enough for a reader of sizes.
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(b"\xff\xd8" + b"\xff\xc0" + struct.pack(">HBHHB", 11, 8, h, w, 1) + b"\x01\x11\x00" + b"\xff\xd9")


def good_tree(root):
    def put(rel, w, h, n=1, png=False, alpha=False):
        d = os.path.join(root, rel); os.makedirs(d, exist_ok=True)
        for i in range(n):
            p = os.path.join(d, f"{i + 1:02d}.{'png' if png else 'jpg'}")
            write_png(p, w, h, alpha) if png else write_jpeg_header(p, w, h)
    put("geneva/appstore/iphone-6.9", 1320, 2868, 3)
    put("geneva/appstore/iphone-6.3", 1206, 2622, 3)
    put("geneva/appstore/ipad-13", 2064, 2752, 3)
    put("geneva/appstore/mac", 2880, 1800, 2)
    put("geneva/appstore/appletv", 3840, 2160, 2)
    put("geneva/appstore/vision", 3840, 2160, 2)
    put("geneva/appstore/watch", 422, 514, 2, png=True)
    put("geneva/play/phone", 1080, 1920, 4)
    put("geneva/play/tablet-7", 1920, 1080, 4)
    put("geneva/play/tablet-10", 2560, 1440, 4)
    put("geneva/play/tv", 1920, 1080, 1)
    put("geneva/play/tv-banner", 1280, 720, 1, png=True)
    put("geneva/play/feature-graphic", 1024, 500, 1)
    put("geneva/play/icon", 512, 512, 1, png=True, alpha=True)
    write_index(root)


def write_index(root):
    lines = ["# test index", ""]
    for dp, _, fs in os.walk(root):
        for f in sorted(fs):
            if f != "INDEX.md":
                lines.append(f"- `{os.path.relpath(os.path.join(dp, f), root)}`")
    open(os.path.join(root, "INDEX.md"), "w").write("\n".join(lines) + "\n")


def selftest():
    breaks = {
        "wrong size on the iPhone": lambda r: write_jpeg_header(f"{r}/geneva/appstore/iphone-6.9/01.jpg", 1320, 2867),
        "iPhone 6.9 size in the medium slot": lambda r: write_jpeg_header(f"{r}/geneva/appstore/iphone-6.3/01.jpg", 1320, 2868),
        "alpha channel on the iPad": lambda r: write_png(f"{r}/geneva/appstore/ipad-13/04.png", 2064, 2752, alpha=True),
        "Mac not 16:10": lambda r: write_jpeg_header(f"{r}/geneva/appstore/mac/01.jpg", 2880, 1620),
        "Vision Pro at 1920": lambda r: write_jpeg_header(f"{r}/geneva/appstore/vision/01.jpg", 1920, 1080),
        "two Watch sizes": lambda r: write_png(f"{r}/geneva/appstore/watch/02.png", 410, 502),
        "eleven on the iPhone": lambda r: [write_jpeg_header(f"{r}/geneva/appstore/iphone-6.9/{i:02d}.jpg", 1320, 2868) for i in range(4, 12)],
        "one Play phone shot": lambda r: [os.remove(f"{r}/geneva/play/phone/{i:02d}.jpg") for i in (2, 3, 4)],
        "Play phone not 9:16": lambda r: write_jpeg_header(f"{r}/geneva/play/phone/01.jpg", 1080, 2400),
        "three tablet shots": lambda r: os.remove(f"{r}/geneva/play/tablet-7/04.jpg"),
        "TV at 4K": lambda r: write_jpeg_header(f"{r}/geneva/play/tv/01.jpg", 3840, 2160),
        "feature graphic 1024x512": lambda r: write_jpeg_header(f"{r}/geneva/play/feature-graphic/01.jpg", 1024, 512),
        "icon as JPEG": lambda r: (os.remove(f"{r}/geneva/play/icon/01.png"), write_jpeg_header(f"{r}/geneva/play/icon/01.jpg", 512, 512)),
        "PNG bytes named .jpg": lambda r: write_png(f"{r}/geneva/appstore/appletv/01.jpg", 3840, 2160),
        "file missing from INDEX.md": lambda r: write_jpeg_header(f"{r}/geneva/appstore/appletv/03.jpg", 3840, 2160),
        "INDEX.md names a missing file": lambda r: os.remove(f"{r}/geneva/appstore/appletv/02.jpg"),
        "unknown slot": lambda r: os.makedirs(f"{r}/geneva/appstore/iphone-5.5"),
        "Duo slot over ten": lambda r: [write_jpeg_header(f"{r}/geneva/appstore/duo-{k}/{i:02d}.jpg", *s) for k, s in (("outer", (1398, 2034)), ("inner", (2853, 2007))) for i in range(1, 7)],
    }
    ok = True
    with tempfile.TemporaryDirectory() as t:
        base = os.path.join(t, "good"); good_tree(base)
        errs, _ = check_tree(base)
        print(f"{'pass' if not errs else 'FAIL'}: the good tree has {len(errs)} problems")
        ok &= not errs
        for e in errs: print("   ", e)
        for name, brk in breaks.items():
            r = os.path.join(t, re.sub(r"\W+", "-", name)); shutil.copytree(base, r)
            brk(r)
            # the index-related breaks keep INDEX.md as written; the others rewrite it, so only
            # the break itself can be what is caught
            if "INDEX" not in name:
                write_index(r)
            errs, _ = check_tree(r)
            caught = bool(errs)
            ok &= caught
            print(f"{'caught' if caught else 'MISSED'}: {name}" + (f"  ({errs[0].split(': ', 1)[-1]})" if errs else ""))
    print("self-test passed" if ok else "SELF-TEST FAILED")
    return 0 if ok else 1


def main():
    args = sys.argv[1:]
    if args[:1] == ["--selftest"]:
        return selftest()
    here = os.path.dirname(os.path.abspath(__file__))
    root = args[0] if args else os.path.join(here, "..", "..", "docs", "store", "screenshots", "1.2")
    root = os.path.normpath(root)
    errs, counts = check_tree(root)
    for k in sorted(counts):
        print(f"{counts[k]:3d}  {k}")
    for e in errs:
        print("ERROR", e)
    print(f"{sum(counts.values())} files in {len(counts)} slots, {len(errs)} problems")
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
