#!/usr/bin/env python3
"""Per-page proofreading packets from map/pages.tsv and data/notes-tcp/notes-*.json.
usage: python3 -I packets.py FIRST LAST   (scan pages)  -> packets/NNN.tsv, packets/index.tsv"""
import json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
S = ROOT / "data/raw/notes-source/pages"
ORDER = ("GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST JOB PSA PRO ECC SNG ISA JER "
         "LAM EZK DAN HOS JOL AMO OBA JON MIC NAM HAB ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL "
         "EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV").split()

verses = []
for b in ORDER:
    d = json.loads((ROOT / f"Geneva/Resources/bible-{b}.json").read_text())
    for c in d["chapters"]:
        for v in c["verses"]:
            verses.append((b, str(c["n"]), str(v["n"])))
vidx = {v: i for i, v in enumerate(verses)}

rows = {}
for line in (ROOT / "data/notes-tcp/pass1/pages.tsv").read_text().splitlines()[1:]:
    p = line.split("\t")
    if len(p) >= 6 and p[4]:
        rows[int(p[0])] = (int(p[4]), int(p[5]), int(p[3]))

# Accept a page's detection only if it runs forward from its accepted predecessor.
acc = {}
last = -1
for n in sorted(rows):
    a, z, sc = rows[n]
    if sc >= 20 and z > last and z - a < 400 and (last < 0 or z - last < 300):
        acc[n] = (max(a, last - 3) if last >= 0 else a, z)
        last = z

notes = {}
args = {}
for f in sorted((ROOT / "data/notes-tcp").glob("notes-*.json")):
    d = json.loads(f.read_text())
    if d.get("argument"):
        args[d["id"]] = d["argument"]
    for ch, vs in d["chapters"].items():
        for v, ns in vs.items():
            i = vidx.get((d["id"], ch, v))
            if i is None:
                continue
            notes.setdefault(i, []).extend(ns)

first, lastp = int(sys.argv[1]), int(sys.argv[2])
out = S / "packets"
out.mkdir(exist_ok=True)
index = []
pages = sorted(acc)
import bisect
for n in range(first, lastp + 1):
    if n not in acc:
        # an unplaced page (a damaged page, a map, a title): everything between its placed neighbours
        k = bisect.bisect_left(pages, n)
        if k == 0 or k == len(pages):
            continue
        a, z = acc[pages[k - 1]][1], acc[pages[k]][0]
        if z - a > 300 or z < a:
            continue
        lo, hi = a, z
    else:
        k = pages.index(n)
        a, z = acc[n]
        # widen to the neighbours: from the previous page's last verse to the next page's first
        lo = acc[pages[k - 1]][1] if k > 0 and n - pages[k - 1] <= 2 else a - 5
        hi = acc[pages[k + 1]][0] if k + 1 < len(pages) and pages[k + 1] - n <= 2 else z + 5
    lo, hi = max(0, min(lo, a)), min(len(verses) - 1, max(hi, z))
    lines = []
    for i in range(lo, hi + 1):
        b, ch, v = verses[i]
        if ch == "1" and v == "1" and b in args:
            lines.append(f"{b}\t\t\targument\t\t{args[b]}")
        for nt in notes.get(i, []):
            lines.append(f"{b}\t{ch}\t{v}\t{nt['k']}\t{'; '.join(nt.get('flags', []))}\t{nt['text']}")
    vr = f"{verses[lo][0]} {verses[lo][1]}:{verses[lo][2]} to {verses[hi][0]} {verses[hi][1]}:{verses[hi][2]}"
    (out / f"{n:03d}.tsv").write_text(
        f"# scan page {n}: notes for {vr} (the page itself shows about "
        f"{verses[a][0]} {verses[a][1]}:{verses[a][2]} to {verses[z][0]} {verses[z][1]}:{verses[z][2]})\n"
        "book\tchapter\tverse\tk\tflags\ttext (1561, EEBO-TCP A10675; Revelation: 1592, A16102)\n"
        + "\n".join(lines) + "\n")
    index.append(f"{n}\t{vr}\t{len(lines)}")
(out / "index.tsv").write_text("page\tverses\tnotes\n" + "\n".join(index) + "\n")
print(len(index), "packets;", sum(int(x.split("\t")[2]) for x in index), "note lines")
