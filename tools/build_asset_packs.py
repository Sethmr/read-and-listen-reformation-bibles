"""Builds the narration asset packs (docs/NARRATION_DOWNLOAD.md) and the size file the app reads.

    python3 -I tools/build_asset_packs.py [--audio DIR] [--data DIR] [--out DIR] [--sizes-only]

One Apple-hosted asset pack per book, `audio-<BOOK>`, holding `Audio/<BOOK>-<NNN>.m4a` (the same
names the app used when the audio was inside it), each with the on-demand policy: the system
downloads nothing until the reader says yes in the app. The packs are written as
`<out>/audio-<BOOK>.aar` by `xcrun ba-package`, with their manifests beside them. Uploading
them to App Store Connect is a separate step on Seth's account (Transporter, or App Store
Connect's asset pack page); this script never uploads.

It also writes `<data>/narration-sizes.json`: the bytes of each book's audio and the length of
all of it, so the app can state the size before anything is downloaded. That file is bundled
with the text and must be rebuilt whenever the voice is.

Defaults are the Geneva edition: audio from Geneva/Resources/Audio (gitignored, so this must
run on the Mac that holds it), timings and the size file in Geneva/Resources, packs in
data/asset-packs (gitignored). For a sibling edition pass --audio Editions/<e>/Bundle/Audio
--data Editions/<e>/Bundle --out data/asset-packs/<e>.

Standard library only. Reads the audio; never changes it.
"""

import argparse
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Every platform that downloads the narration: iPhone and iPad, the Mac (Catalyst), and the read-along on
# Apple TV and Apple Vision Pro, which share the iPhone app's record and so its packs. The watch has none.
PLATFORMS = ["iOS", "macOS", "tvOS", "visionOS"]


def load_json(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def books_in_order(data):
    """Book ids in canonical order, from bible-index.json."""
    index = load_json(os.path.join(data, "bible-index.json"))
    books = index["books"] if isinstance(index, dict) else index
    return [b["id"] for b in books]


def timing_of(data, book):
    path = os.path.join(data, f"timing-{book}.json")
    return load_json(path) if os.path.exists(path) else None


def manifest_for(book, files, audio_dir, manifest_dir):
    """An on-demand pack of one book's files, placed at Audio/<name>.m4a inside the pack."""
    source_root = os.path.relpath(os.path.dirname(os.path.abspath(audio_dir)), manifest_dir)
    audio_name = os.path.basename(os.path.normpath(audio_dir))
    return {
        "assetPackID": f"audio-{book}",
        "downloadPolicy": {"onDemand": {}},
        "fileSelectors": [
            {"fileSource": f"{audio_name}/{name}.m4a", "fileDestination": f"Audio/{name}.m4a"}
            for name in files
        ],
        "platforms": PLATFORMS,
        "sourceRoot": source_root,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--audio", default=os.path.join(ROOT, "Geneva", "Resources", "Audio"))
    parser.add_argument("--data", default=os.path.join(ROOT, "Geneva", "Resources"))
    parser.add_argument("--out", default=os.path.join(ROOT, "data", "asset-packs"))
    parser.add_argument("--sizes-only", action="store_true", help="write narration-sizes.json and stop")
    parser.add_argument("--books", nargs="*", help="only these books (testing)")
    args = parser.parse_args()

    problems = []
    sizes = {}
    seconds = 0.0
    voice = None
    plan = []
    for book in books_in_order(args.data):
        timing = timing_of(args.data, book)
        if timing is None:
            continue
        voice = voice or timing.get("voice")
        files = [t["file"] for t in timing["tracks"]]
        seconds += sum(t["ms"] for t in timing["tracks"]) / 1000
        total = 0
        for name in files:
            path = os.path.join(args.audio, f"{name}.m4a")
            if not os.path.isfile(path):
                problems.append(f"missing {path}")
                continue
            total += os.path.getsize(path)
        sizes[book] = total
        plan.append((book, files))

    if problems:
        for p in problems[:10]:
            print(p, file=sys.stderr)
        print(f"{len(problems)} audio files missing; nothing written", file=sys.stderr)
        return 1

    sizes_path = os.path.join(args.data, "narration-sizes.json")
    with open(sizes_path, "w", encoding="utf-8") as fh:
        json.dump({"voice": voice or "", "books": sizes, "seconds": int(seconds)}, fh, sort_keys=True,
                  separators=(",", ":"))
        fh.write("\n")
    total = sum(sizes.values())
    print(f"{sizes_path}: {len(sizes)} books, {total / 1e9:.2f} GB, {seconds / 3600:.1f} hours")
    if args.sizes_only:
        return 0

    os.makedirs(args.out, exist_ok=True)
    wanted = set(args.books or [])
    for book, files in plan:
        if wanted and book not in wanted:
            continue
        manifest_path = os.path.join(args.out, f"audio-{book}.json")
        with open(manifest_path, "w", encoding="utf-8") as fh:
            json.dump(manifest_for(book, files, args.audio, args.out), fh, indent=2)
        archive = os.path.join(args.out, f"audio-{book}.aar")
        if os.path.exists(archive):
            os.remove(archive)
        result = subprocess.run(["xcrun", "ba-package", "package", manifest_path, "--output-path", archive, "--quiet"],
                                cwd=args.out, capture_output=True, text=True)
        if result.returncode != 0:
            print(f"audio-{book}: ba-package failed\n{result.stdout}{result.stderr}", file=sys.stderr)
            return 1
        print(f"audio-{book}.aar  {os.path.getsize(archive) / 1e6:7.1f} MB  ({len(files)} tracks)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
