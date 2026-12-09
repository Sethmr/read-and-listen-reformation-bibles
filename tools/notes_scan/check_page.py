#!/usr/bin/env python3
"""Check pass-1 page files before the build runs: python3 -I tools/notes_scan/check_page.py N [N ...]
(N is a 1599 scan page, or w1594-NNN for a leaf of the 1594 printing, whose rows say scan_page w1594-nNNN.)

For each data/notes-tcp/pass1/NNN.tsv: the header, eight columns, a known book and field, no "…",
scan_page equal to the file's number, a checked_by that starts "claude-p1", and that each row names
a note the staging notes-<ID>.json has (following earlier k, verse and add rows of the same file).
It only reads; it does not run the build. Prints one line per problem and "ok NNN: R rows" per page.
Standard library only.
"""
import csv
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
OUT = ROOT / "data/notes-tcp"
HEADER = ["book", "chapter", "verse", "k", "field", "value", "checked_by", "scan_page"]
FIELDS = {"text", "k", "w", "anchor", "verse", "drop", "add", "argument"}


def main():
    cache, bad = {}, 0
    for arg in sys.argv[1:]:
        if arg.startswith("w1594-"):       # a leaf of the 1594 printing: w1594-NNN
            n = "w1594-n" + arg.split("-")[1]
            path = OUT / "pass1" / f"{arg}.tsv"
        else:
            n = int(arg)
            path = OUT / "pass1" / f"{n:03d}.tsv"
        if not path.exists():
            print(f"missing {path.name}")
            bad += 1
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        body = [l for l in lines if l and not l.startswith("#")]
        if not body or body[0].split("\t") != HEADER:
            print(f"{path.name}: bad or missing header")
            bad += 1
            continue
        if not lines[-1].startswith("# not on page"):
            print(f"{path.name}: last line is not '# not on page: ...'")
            bad += 1
        known = set()   # (book, ch, v, k) made real by earlier rows of this file
        rows = 0
        for i, row in enumerate(csv.reader(body[1:], delimiter="\t"), 2):
            where = f"{path.name} row {i}"
            if len(row) != 8:
                print(f"{where}: {len(row)} columns, want 8")
                bad += 1
                continue
            book, ch, v, k, field, value, by, page = row
            rows += 1
            if field not in FIELDS:
                print(f"{where}: unknown field {field!r}")
                bad += 1
            if "…" in value:
                print(f"{where}: value still holds …")
                bad += 1
            if page != str(n):
                print(f"{where}: scan_page {page!r}, want {n}")
                bad += 1
            if not by.startswith("claude-p1"):
                print(f"{where}: checked_by must start claude-p1")
                bad += 1
            if book not in cache:
                p = OUT / f"notes-{book}.json"
                cache[book] = json.loads(p.read_text(encoding="utf-8")) if p.exists() else None
            d = cache[book]
            if d is None:
                print(f"{where}: unknown book {book!r}")
                bad += 1
                continue
            if field == "argument":
                continue
            if field == "add":
                known.add((book, ch, v, k))
                continue
            if field in ("k", "drop", "verse"):
                # The built staging already has these applied (renamed, removed or moved), so
                # they cannot be looked up there; the build's "unmatched corrections" checks them.
                if field == "k":
                    known.add((book, ch, v, value))
                elif field == "verse":
                    known.add((book, ch, value, k))
                continue
            have = (book, ch, v, k) in known or any(
                x.get("k") == k for x in d["chapters"].get(ch, {}).get(v, []))
            if not have:
                print(f"{where}: no note {book} {ch}:{v} {k} in staging (or earlier in this file)")
                bad += 1
                continue
            if field == "k":
                known.add((book, ch, v, value))
            elif field == "verse":
                known.add((book, ch, value, k))
        print(f"ok {path.stem}: {rows} rows")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
