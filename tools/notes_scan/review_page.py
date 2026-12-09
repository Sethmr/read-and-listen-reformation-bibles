#!/usr/bin/env python3
"""Build the spot-check page for the person who checks pass 1: python3 -I tools/notes_scan/review_page.py

Takes the sample that tools/notes_pass1_status.py draws (one 1599 scan page in ten, by a seed made
of its number) plus every page read in the 1594 printing, and writes a folder
data/raw/notes-source/review/ (untracked) with:
- img/pNNN.jpg (1599 pages, from the PDF) and img/w1594-nNNN.jpg (1594 leaves), 1500 px wide, gray;
- after the sample and the 1594 pages, every other 1599 page with a drop row, showing only that row;
- data.json: per page, its rows (field, note, value, checked_by) and its comment lines;
- index.html: the page (written from PAGE below), published as a private artifact.
Needs pdftoppm and sips. Standard library only.
"""
import csv
import json
import random
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
P1 = ROOT / "data/notes-tcp/pass1"
PDF = ROOT / "data/raw/notes-source/ia-1599-scan/English-1599-Geneva-Bible.pdf"
W94 = ROOT / "data/raw/notes-source/ia-1594-pages"
OUT = ROOT / "data/raw/notes-source/review"
GRAY = "/System/Library/ColorSync/Profiles/Generic Gray Profile.icc"
HEADER = ["book", "chapter", "verse", "k", "field", "value", "checked_by", "scan_page"]


def rows_of(path):
    rows, notes = [], []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("#"):
            notes.append(line.lstrip("# ").strip())
            continue
        if not line.strip() or line.split("\t") == HEADER:
            continue
        r = dict(zip(HEADER, next(csv.reader([line], delimiter="\t"))))
        rows.append({"ref": f"{r['book']} {r['chapter']}:{r['verse']} {r['k']}".strip(" :"),
                     "f": r["field"], "v": r["value"], "by": r["checked_by"]})
    return rows, notes


def page1599(n, rows, notes, label):
    img = OUT / "img" / f"p{n:03d}.jpg"
    if not img.exists():
        # 1500 px across the 342 pt page is 316 dpi.
        subprocess.run(["pdftoppm", "-f", str(n), "-l", str(n), "-r", "316", "-gray", "-jpeg",
                        "-jpegopt", "quality=60", "-singlefile", str(PDF), str(img.with_suffix(""))],
                       check=True)
    return {"id": f"p{n:03d}", "label": label, "src": "1599", "img": f"img/{img.name}",
            "rows": rows, "notes": notes}


def main():
    (OUT / "img").mkdir(parents=True, exist_ok=True)
    nums = sorted(int(f.stem) for f in P1.glob("[0-9][0-9][0-9].tsv"))
    sample = [n for n in nums if random.Random(f"1599-{n}").random() < 0.10]
    pages = []
    for n in sample:
        rows, notes = rows_of(P1 / f"{n:03d}.tsv")
        pages.append(page1599(n, rows, notes, f"Page {n}"))
    for f in sorted(P1.glob("w1594-[0-9][0-9][0-9].tsv")):
        leaf = f.stem.split("-")[1]
        rows, notes = rows_of(f)
        img = OUT / "img" / f"w1594-n{leaf}.jpg"
        if not img.exists():
            subprocess.run(["sips", "-Z", "2066", "-m", GRAY, "-s", "formatOptions", "60",
                            str(W94 / f"n{int(leaf)}.jpg"), "--out", str(img)],
                           check=True, capture_output=True)
        pages.append({"id": f"w{leaf}", "label": f"1594 leaf {int(leaf)}", "src": "1594",
                      "img": f"img/{img.name}", "rows": rows, "notes": notes})
    for n in nums:
        if n in sample:
            continue
        rows, notes = rows_of(P1 / f"{n:03d}.tsv")
        drops = [r for r in rows if r["f"] == "drop"]
        if drops:
            pages.append(page1599(n, drops, [], f"Page {n}: removed note"))
    (OUT / "data.json").write_text(json.dumps(pages, ensure_ascii=False), encoding="utf-8")
    (OUT / "index.html").write_text((Path(__file__).parent / "review_page.html").read_text(encoding="utf-8"),
                                    encoding="utf-8")
    print(f"{len(pages)} pages ({len(sample)} from 1599, {len(pages) - len(sample)} from 1594), "
          f"{sum(len(p['rows']) for p in pages)} rows -> {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
