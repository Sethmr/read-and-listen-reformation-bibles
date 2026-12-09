#!/usr/bin/env python3
"""Map each scan page to the verses on it, by matching OCR word trigrams to the app's 1599 text.
usage: python3 -I pagemap.py  -> map/pages.tsv"""
import json, re, sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
S = ROOT / "data/raw/notes-source/pages"
ORDER = ("GEN EXO LEV NUM DEU JOS JDG RUT 1SA 2SA 1KI 2KI 1CH 2CH EZR NEH EST JOB PSA PRO ECC SNG ISA JER "
         "LAM EZK DAN HOS JOL AMO OBA JON MIC NAM HAB ZEP HAG ZEC MAL MAT MRK LUK JHN ACT ROM 1CO 2CO GAL "
         "EPH PHP COL 1TH 2TH 1TI 2TI TIT PHM HEB JAS 1PE 2PE 1JN 2JN 3JN JUD REV").split()


def crude(w):
    w = re.sub(r"[^a-z]", "", w.lower())
    return w.translate(str.maketrans("svj", "fui"))


verses = []  # (book, ch, v)
gram_idx = defaultdict(set)
for b in ORDER:
    d = json.loads((ROOT / f"Geneva/Resources/bible-{b}.json").read_text())
    for c in d["chapters"]:
        for v in c["verses"]:
            i = len(verses)
            verses.append((b, c["n"], v["n"]))
            ws = [crude(x) for x in v["o"].split()]
            ws = [x for x in ws if x]
            for j in range(len(ws) - 2):
                gram_idx[(ws[j], ws[j + 1], ws[j + 2])].add(i)
# drop very common trigrams
common = {g for g, s in gram_idx.items() if len(s) > 8}

out = []
prev_hi = 0
for n in range(1, 976):
    f = S / f"ocr/p-{n:03d}.txt"
    if not f.exists():
        out.append((n, "", "", 0)); continue
    ws = [crude(x) for x in f.read_text(errors="replace").split()]
    ws = [x for x in ws if x]
    votes = Counter()
    for j in range(len(ws) - 2):
        g = (ws[j], ws[j + 1], ws[j + 2])
        if g in common or g not in gram_idx:
            continue
        for i in gram_idx[g]:
            votes[i] += 1
    if not votes:
        out.append((n, "", "", 0)); continue
    # best contiguous run: maximise sum(votes[i] - LAMBDA) over a range of verses (Kadane)
    LAMBDA = 1.5
    best, cur, cs, bi, bj = 0.0, 0.0, None, None, None
    lo_i, hi_i = min(votes), max(votes)
    for i in range(lo_i, hi_i + 1):
        val = votes.get(i, 0) - LAMBDA
        if cs is None or cur <= 0:
            cur, cs = val, i
        else:
            cur += val
        if cur > best:
            best, bi, bj = cur, cs, i
    if bi is None:
        out.append((n, "", "", 0)); continue
    window = [bi, bj]
    a, z = verses[window[0]], verses[window[-1]]
    out.append((n, f"{a[0]} {a[1]}:{a[2]}", f"{z[0]} {z[1]}:{z[2]}", round(best), window[0], window[-1]))

with open(ROOT / "data/notes-tcp/pass1/pages.tsv", "w") as fh:
    fh.write("page\tfirst\tlast\tscore\tfi\tli\n")
    for r in out:
        fh.write("\t".join(str(x) for x in r) + "\n")
print("done", len(out))
