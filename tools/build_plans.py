#!/usr/bin/env python3
"""Builds an edition's reading plans from its own book and chapter data.

    python3 -I tools/build_plans.py geneva          # Geneva/Resources/reading-plans.json
    python3 -I tools/build_plans.py reinavalera     # Editions/reinavalera/Bundle/reading-plans.json

Writes `reading-plans.json` beside the edition's own data, where the app bundles it (format:
docs/READING_PLANS.md). Every plan is
made from the edition's `bible-index.json` and `bible-<ID>.json`, so a Bible with other chapter
or verse counts gets plans that fit it. M'Cheyne's calendar comes from
data/plans/mcheyne-1842.tsv (checked by tools/mcheyne_check.py); every verse it names must exist
in the edition, or the build lists what is missing and exits 1.

The plans split whole chapters into days so that each day holds about the same number of
words, which is roughly the same reading or listening time; Psalm 119 is one long day. Running
it twice gives the same bytes. Standard library only. Reads only the edition's files and the
calendar; writes only its own output.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MCHEYNE = ROOT / "data" / "plans" / "mcheyne-1842.tsv"

NEW_TESTAMENT = ["MAT", "MRK", "LUK", "JHN", "ACT", "ROM", "1CO", "2CO", "GAL", "EPH", "PHP", "COL",
                 "1TH", "2TH", "1TI", "2TI", "TIT", "PHM", "HEB", "JAS", "1PE", "2PE", "1JN", "2JN",
                 "3JN", "JUD", "REV"]
GOSPELS = ["MAT", "MRK", "LUK", "JHN"]


def edition_dir(edition: str) -> Path:
    return ROOT / "Geneva" / "Resources" if edition == "geneva" else ROOT / "Editions" / edition / "Bundle"


class Edition:
    def __init__(self, directory: Path):
        index = json.loads((directory / "bible-index.json").read_text(encoding="utf-8"))
        self.name = index["edition"]
        self.books = [b["id"] for b in index["books"]]
        # verse numbers per chapter, and words per chapter
        self.verses: dict[str, list[list[int]]] = {}
        self.words: dict[str, list[int]] = {}
        for book in index["books"]:
            data = json.loads((directory / f"bible-{book['id']}.json").read_text(encoding="utf-8"))
            chapters = data["chapters"]
            if [c["n"] for c in chapters] != list(range(1, len(book["verseCounts"]) + 1)):
                raise SystemExit(f"{book['id']}: chapters are not numbered 1...{len(book['verseCounts'])}")
            self.verses[book["id"]] = [[v["n"] for v in c["verses"]] for c in chapters]
            self.words[book["id"]] = [sum(len(v["o"].split(" ")) for v in c["verses"]) for c in chapters]

    def chapters(self, books: list[str]) -> list[tuple[str, int, int]]:
        """(book, chapter, words) in order, for the books this edition has."""
        return [(b, i + 1, w) for b in books if b in self.words for i, w in enumerate(self.words[b])]


def part(book: str, chapter: int, first: int | None = None, last: int | None = None) -> str:
    """The key of one piece of reading: a whole chapter ('GEN 1') or verses of one ('PSA 119:1-24')."""
    if first is None:
        return f"{book} {chapter}"
    return f"{book} {chapter}:{first}-{last}"


def group_by_book(parts: list[str]) -> list[list[str]]:
    """A day's parts as readings: one reading per run of the same book."""
    readings: list[list[str]] = []
    for p in parts:
        if readings and readings[-1][0].split(" ")[0] == p.split(" ")[0]:
            readings[-1].append(p)
        else:
            readings.append([p])
    return readings


def split_days(chapters: list[tuple[str, int, int]], days: int) -> list[list[str]]:
    """Cuts the chapters, in order, into `days` runs of nearly equal words. A cut goes at the chapter
    end nearest each day's share of the whole, and every day keeps at least one chapter."""
    if len(chapters) < days:
        raise SystemExit(f"{len(chapters)} chapters cannot fill {days} days")
    total = sum(w for _, _, w in chapters)
    cuts = []  # index of the first chapter of each day after the first
    running = 0
    i = 0
    for day in range(1, days):
        target = total * day / days
        lo = (cuts[-1] if cuts else 0) + 1           # at least one chapter today
        hi = len(chapters) - (days - day)            # leave one for each day after
        best, best_gap = None, None
        running = sum(w for _, _, w in chapters[:lo])
        for j in range(lo, hi + 1):
            gap = abs(running - target)
            if best_gap is None or gap < best_gap:
                best, best_gap = j, gap
            if running > target:
                break
            running += chapters[j][2]
        cuts.append(best)
        i = best
    bounds = [0] + cuts + [len(chapters)]
    return [[part(b, c) for b, c, _ in chapters[bounds[d]:bounds[d + 1]]] for d in range(days)]


def even_plan(edition: Edition, books: list[str], days: int) -> list:
    return [group_by_book(day) for day in split_days(edition.chapters(books), days)]


def psalms_and_proverbs(edition: Edition) -> list:
    """31 days: the Psalms spread over the month by words, and the Proverbs beside them (one
    chapter a day where the book has 31)."""
    psalms = split_days(edition.chapters(["PSA"]), 31)
    proverbs = split_days(edition.chapters(["PRO"]), 31)
    return [[ps, pr] for ps, pr in zip(psalms, proverbs)]


def mcheyne(edition: Edition) -> list:
    """M'Cheyne's 365 days, four readings a day, each reading as this edition's parts."""
    problems = []
    days = []

    def verses_of(book: str, chapter: int) -> list[int] | None:
        chapters = edition.verses.get(book)
        return chapters[chapter - 1] if chapters and 1 <= chapter <= len(chapters) else None

    def expand(text: str, where: str) -> list[str]:
        book, ranges = text.split(" ")
        parts = []
        for r in ranges.split(","):
            start, _, end = r.partition("-")
            c1, _, v1 = start.partition(":")
            c1 = int(c1)
            v1 = int(v1) if v1 else None
            if not end:
                c2, v2 = c1, v1
            elif ":" in end:
                c2, v2 = (int(x) for x in end.split(":"))
            elif v1 is not None:
                c2, v2 = c1, int(end)
            else:
                c2, v2 = int(end), None
            for c in range(c1, c2 + 1):
                numbers = verses_of(book, c)
                if numbers is None:
                    problems.append(f"{where}: {book} {c} is not in this edition")
                    continue
                first = v1 if (c == c1 and v1 is not None) else numbers[0]
                last = v2 if (c == c2 and v2 is not None) else numbers[-1]
                for v in (first, last):
                    if v not in numbers:
                        problems.append(f"{where}: {book} {c}:{v} is not in this edition")
                if (first, last) == (numbers[0], numbers[-1]):
                    parts.append(part(book, c))
                else:
                    parts.append(part(book, c, first, last))
        return parts

    for line in MCHEYNE.read_text(encoding="utf-8").splitlines():
        if line.startswith("#"):
            continue
        month, day, *readings = line.split("\t")
        days.append([expand(r, f"{month}/{day}") for r in readings])
    if problems:
        raise SystemExit("M'Cheyne's calendar does not fit this edition:\n" + "\n".join(problems))
    if len(days) != 365:
        raise SystemExit(f"M'Cheyne: {len(days)} days, expected 365")
    return days


def coverage(plan: list) -> dict[str, int]:
    """How many times each whole chapter is read in a plan (a chapter read in parts counts once)."""
    seen: dict[str, set[int]] = {}
    count: dict[str, int] = {}
    for d, day in enumerate(plan):
        for reading in day:
            for p in reading:
                chapter = p.split(":")[0]
                seen.setdefault(chapter, set()).add(d)
    for chapter, ds in seen.items():
        count[chapter] = len(ds)
    return count


def check(edition: Edition, plans: dict[str, list]) -> None:
    every = [part(b, c) for b, c, _ in edition.chapters(edition.books)]
    nt = [part(b, c) for b, c, _ in edition.chapters(NEW_TESTAMENT)]
    expect = {
        "year": (every, 1),
        "nt90": (nt, 1),
        "gospels30": ([part(b, c) for b, c, _ in edition.chapters(GOSPELS)], 1),
        "psalms-proverbs": ([part(b, c) for b, c, _ in edition.chapters(["PSA", "PRO"])], 1),
    }
    for plan_id, (chapters, times) in expect.items():
        got = coverage(plans[plan_id])
        if set(got) != set(chapters) or any(n != times for n in got.values()):
            raise SystemExit(f"{plan_id}: does not read each chapter exactly once")
    # M'Cheyne: the Old Testament once, the New Testament and the Psalms twice, verse by verse.
    times: dict[tuple[str, int, int], int] = {}
    for day in plans["mcheyne"]:
        for reading in day:
            for p in reading:
                book, rest = p.split(" ")
                chapter, _, span = rest.partition(":")
                numbers = edition.verses[book][int(chapter) - 1]
                if span:
                    first, last = (int(x) for x in span.split("-"))
                    numbers = [n for n in numbers if first <= n <= last]
                for n in numbers:
                    times[(book, int(chapter), n)] = times.get((book, int(chapter), n), 0) + 1
    for book in edition.books:
        want = 2 if book in NEW_TESTAMENT or book == "PSA" else 1
        for c, numbers in enumerate(edition.verses[book], start=1):
            for n in numbers:
                if times.get((book, c, n), 0) != want:
                    raise SystemExit(f"mcheyne: {book} {c}:{n} read {times.get((book, c, n), 0)} times, expected {want}")

PLANS = [
    # id, days, what
    ("year", 365, lambda e: even_plan(e, e.books, 365)),
    ("nt90", 90, lambda e: even_plan(e, NEW_TESTAMENT, 90)),
    ("psalms-proverbs", 31, psalms_and_proverbs),
    ("gospels30", 30, lambda e: even_plan(e, GOSPELS, 30)),
    ("mcheyne", 365, mcheyne),
]


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2
    edition_id = argv[1]
    edition = Edition(edition_dir(edition_id))
    built = {plan_id: make(edition) for plan_id, _, make in PLANS}
    for plan_id, days, _ in PLANS:
        if len(built[plan_id]) != days:
            raise SystemExit(f"{plan_id}: {len(built[plan_id])} days, expected {days}")
    check(edition, built)
    out = {"schemaVersion": 1, "edition": edition.name, "plans": []}
    for plan_id, _, _ in PLANS:
        days = built[plan_id]
        body = json.dumps(days, ensure_ascii=False, separators=(",", ":"))
        revision = hashlib.sha256(body.encode("utf-8")).hexdigest()[:12]
        out["plans"].append({"id": plan_id, "revision": revision, "days": days})
    path = edition_dir(edition_id) / "reading-plans.json"
    path.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    for plan_id, days, _ in PLANS:
        words = []
        for day in built[plan_id]:
            total = 0
            for reading in day:
                for p in reading:
                    book, rest = p.split(" ")
                    chapter = int(rest.split(":")[0])
                    total += edition.words[book][chapter - 1] if ":" not in rest else 0
            words.append(total)
        whole = [w for w in words if w]
        print(f"{plan_id:16} {days:3} days, {sum(len(r) for d in built[plan_id] for r in d):4} parts, "
              f"words a day {min(whole)}-{max(whole)} (whole chapters only)")
    print(f"wrote {path.relative_to(ROOT)} ({path.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
