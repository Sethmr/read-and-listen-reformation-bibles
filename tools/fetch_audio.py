#!/usr/bin/env python3
"""Download the Hexapla Geneva 1599 narration from the Internet Archive.

Fetches, for each of the 1,189 chapters, the Ogg Vorbis audio, the verse-offset
sidecar (.json) and the word-timing sidecar (.w.json) into data/raw/hexapla/,
checking every file against the MD5 in the item's own file list. Safe to re-run:
files that are present and correct are skipped.

Run from the repo root:  python3 -I tools/fetch_audio.py
"""
import concurrent.futures
import hashlib
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ITEM = "hexapla-audio-geneva-1599"
BASE = f"https://archive.org/download/{ITEM}/"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEST = os.path.join(ROOT, "data", "raw", "hexapla")
UA = "Mozilla/5.0 (generic-client)"
WANTED = re.compile(r"^\d{1,2}/\d{1,3}(\.ogg|\.json|\.w\.json)$")
WORKERS = 4


def get(url, timeout=300):
    # curl, not urllib: it verifies against the system certificate store, which this
    # Mac's python.org Python does not have.
    done = subprocess.run(
        ["curl", "-sS", "-L", "--fail", "-A", UA, "--max-time", str(timeout), url],
        capture_output=True,
    )
    if done.returncode != 0:
        raise IOError(done.stderr.decode("utf-8", "replace").strip() or f"curl exit {done.returncode}")
    return done.stdout


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def fetch_one(entry):
    name, want_md5, size = entry
    path = os.path.join(DEST, name)
    if os.path.exists(path) and os.path.getsize(path) == size and md5(path) == want_md5:
        return name, "have", size
    os.makedirs(os.path.dirname(path), exist_ok=True)
    last = None
    for attempt in range(6):
        try:
            data = get(BASE + name)
            if hashlib.md5(data).hexdigest() != want_md5:
                raise IOError("md5 mismatch")
            tmp = path + ".part"
            with open(tmp, "wb") as f:
                f.write(data)
            os.replace(tmp, path)
            return name, "ok", size
        except Exception as e:  # network errors are retried, then reported
            last = e
            time.sleep(2 + attempt * 5)
    return name, f"FAILED: {last}", 0


def main():
    os.makedirs(DEST, exist_ok=True)
    listing = get(BASE + f"{ITEM}_files.xml")
    with open(os.path.join(DEST, "_files.xml"), "wb") as f:
        f.write(listing)
    entries = []
    for el in ET.fromstring(listing).iter("file"):
        name = el.get("name", "")
        if el.get("source") == "original" and WANTED.match(name):
            entries.append((name, el.findtext("md5"), int(el.findtext("size") or 0)))
    oggs = sum(1 for e in entries if e[0].endswith(".ogg"))
    total = sum(e[2] for e in entries)
    print(f"{len(entries)} files wanted ({oggs} audio), {total / 1e6:.0f} MB", flush=True)
    if oggs != 1189 or len(entries) != 1189 * 3:
        sys.exit(f"unexpected file list: {oggs} audio files, {len(entries)} files in all")

    done = got = 0
    failed = []
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        for name, status, size in pool.map(fetch_one, entries):
            done += 1
            got += size
            if status.startswith("FAILED"):
                failed.append((name, status))
            if done % 150 == 0 or done == len(entries):
                print(f"{done}/{len(entries)} files, {got / 1e6:.0f} MB", flush=True)
    if failed:
        for name, status in failed[:40]:
            print(name, status)
        sys.exit(f"{len(failed)} files failed")
    print("all files present and verified", flush=True)


if __name__ == "__main__":
    main()
