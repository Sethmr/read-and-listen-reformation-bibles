#!/usr/bin/env python3
"""Write docs/store/screenshots/1.2/INDEX.md: every file of the 1.2 store sets, the store slot it
goes in, its size, and the order to upload it in. Run after the sets are composed, then run
check_sizes.py (which also checks this index against the files).

    python3 tools/screenshots/index_12.py
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
BASE = os.path.join(ROOT, "docs", "store", "screenshots", "1.2")
sys.path.insert(0, HERE)
from check_sizes import read_image, APPS  # noqa: E402

NAMES = {"geneva": "Geneva Bible: Read & Listen (English)", "martin": "Bible Martin (French)",
         "reinavalera": "Reina-Valera (Spanish, Latin America)", "diodati": "Bibbia Diodati (Italian)"}
SLOTS = {
    "appstore": [
        ("iphone-6.3", "App Store Connect, iOS app, iPhone: \"iPhone with Dynamic Island (medium display)\", 1206 x 2622. The REQUIRED iPhone slot."),
        ("iphone-6.9", "App Store Connect, iOS app, iPhone: \"iPhone with Dynamic Island (large display)\" (6.9-inch), 1320 x 2868. Optional; the same shots larger."),
        ("ipad-13", "App Store Connect, iOS app, iPad: \"13-inch display\", 2064 x 2752. Required (the app runs on iPad)."),
        ("duo-outer", "App Store Connect, iOS app, iPhone Duo (outer display), 1398 x 2034. Optional; shares the Duo slot's 10 with the inner shots."),
        ("duo-inner", "App Store Connect, iOS app, iPhone Duo (inner display), 2853 x 2007. Optional; put the spread first."),
        ("mac", "App Store Connect, macOS platform of the same record (Mac Catalyst), Mac, 2880 x 1800 (16:10)."),
        ("appletv", "App Store Connect, tvOS platform, Apple TV, 3840 x 2160. The read-along as it fills the screen; no caption."),
        ("vision", "App Store Connect, visionOS platform, Apple Vision Pro, 3840 x 2160. No caption."),
        ("watch", "App Store Connect, iOS app, Apple Watch, 422 x 514 (Ultra 4/3: one size for every localisation). No caption, no frame."),
    ],
    "play": [
        ("phone", "Play Console, Main store listing, Graphics, Phone screenshots, 1080 x 1920 (9:16)."),
        ("tablet-7", "Play Console, Graphics, 7-inch tablet screenshots, 1920 x 1080 (16:9)."),
        ("tablet-10", "Play Console, Graphics, 10-inch tablet screenshots, 2560 x 1440 (16:9)."),
        ("tv", "Play Console, Graphics, Android TV screenshots, 1920 x 1080 (after the Android TV form factor is added)."),
        ("tv-banner", "Play Console, Graphics, Android TV banner, 1280 x 720."),
        ("feature-graphic", "Play Console, Graphics, Feature graphic, 1024 x 500."),
        ("icon", "Play Console, Graphics, App icon, 512 x 512 PNG."),
    ],
}


NOTES = """## Not here, and why

- **Home Screen widget (iPhone, iPad):** adding a widget takes touches on the Home Screen; the
  simulator touch tool needs Seth's one-time approval in the Claude app's simulator panel, and
  nobody was at the Mac (2026-12-10). The shot id `06-widget` is kept in `shots-1.2.json` as
  `manual`: capture it by hand to `.build/screenshots/raw-1.2/<edition>/<phone|pad>/06-widget.png`
  and run `build_set_12.py`. No Lock Screen widget in any shot (ledger 207).
- **iPhone Duo, inner (unfolded) screen:** the simulator boots folded; opening it needs the same
  touch tool (`set_posture`). The outer sets are here. The 1.1 inner set
  (`docs/store/screenshots/1.1/duo-inner/`) is Geneva's only inner set.
- **Mac menus:** a menu held open for a picture needs full-screen control of Seth's Mac; the Mac
  sets show the window (listening, two pages, plans, search; Geneva also old words). The store
  lane's "mac" caption (menus and keyboard shortcuts) is unused.
- **Android study reminder:** `--es firereminder study` showed no notice on the emulator, so the
  Android sets have no reminder shot (iOS shows the reminder page).
- **Siri, CarPlay, Android Auto, Cast, AirPlay, the Lock Screen, children:** none shown or named.

## Things to know

- Captions: the store lane's words (`captions-1.2.json`); everything but Geneva's 1.1 captions is
  NOT approved by Seth; French, Spanish and Italian are Opus translations unread by a native speaker.
- Apple TV, Vision Pro, Watch and Android TV are the app's own screen, no caption or frame.
  Vision Pro: the middle 66% of the simulator's 3840 x 2160 capture, enlarged 1.52 times, so the
  window is not lost in the room.
- Watch: the simulator ignores the 9:41 override, so each shot shows the time it was taken.
  Geneva's "today's reading" and notification shots use the watch's English sample data
  (`-watchSample`); the other three apps show only screens drawn from their own Bible.
- Mac: captured on a non-Retina display (1024 x 768 window), enlarged about 1.35 times in the
  laptop frame.
- iPhone: the 6.3 slot (1206 x 2622) is the one App Store Connect requires; the 6.9 files are the
  same shots larger, for the optional large slot.
- Geneva keeps its approved 1.0 Play icon and feature graphic.
- Play "verses" shot (08): the app's real notification card, cut whole from the emulator's shade
  and laid over the app's own reading screen (`notice_12.py`). The shade itself is not shown: its
  quick-settings tiles name the emulator's carrier. The channel is not a heads-up one, so no
  banner could be captured as such. The emulator's system language is set to the app's through
  Settings for these shots, so the card's own system words (the time) are in that language.
"""


def main():
    caps = json.load(open(os.path.join(HERE, "captions-1.2.json"), encoding="utf-8"))
    lines = ["# 1.2 store screenshots: every file and its slot", "",
             "Written by `tools/screenshots/index_12.py`; checked by `tools/screenshots/check_sizes.py` (sizes, counts, "
             "no alpha, and that this index and the folders agree). Upload each slot's files in the order listed (file "
             "names sort in that order). Nothing here is uploaded.", "",
             f"Captions: `tools/screenshots/captions-1.2.json`, status **{caps.get('status', '?')}**.", ""]
    totals = []
    for app in APPS:
        ap = os.path.join(BASE, app)
        if not os.path.isdir(ap):
            continue
        lines += [f"## {NAMES[app]}", ""]
        for store, slots in SLOTS.items():
            for slot, where in slots:
                d = os.path.join(ap, store, slot)
                if not os.path.isdir(d):
                    continue
                files = sorted(f for f in os.listdir(d) if not f.startswith("."))
                totals.append((app, store, slot, len(files)))
                lines += [f"### `{app}/{store}/{slot}` ({len(files)})", "", where, ""]
                for i, f in enumerate(files, 1):
                    p = os.path.join(d, f)
                    _, w, h, _ = read_image(p)
                    lines.append(f"{i}. `{app}/{store}/{slot}/{f}` ({w} x {h}, {os.path.getsize(p) // 1024} KB)")
                lines.append("")
    lines += NOTES.splitlines() + [""]
    lines += ["## Counts", "", "| App | Store | Slot | Files |", "|---|---|---|---|"]
    lines += [f"| {a} | {s} | {sl} | {n} |" for a, s, sl, n in totals]
    lines += ["", f"{sum(n for *_, n in totals)} files in all.", ""]
    open(os.path.join(BASE, "INDEX.md"), "w", encoding="utf-8").write("\n".join(lines))
    print(os.path.relpath(os.path.join(BASE, "INDEX.md"), ROOT), sum(n for *_, n in totals), "files")


if __name__ == "__main__":
    main()
