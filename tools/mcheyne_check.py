#!/usr/bin/env python3
"""Checks Robert Murray M'Cheyne's 1842 Bible reading calendar against two independent copies
and writes the checked calendar as data/plans/mcheyne-1842.tsv.

The calendar ("Daily Bread", Edinburgh, 1842) is in the public domain. The two copies:

  A. Ben Edgington's "classic" calendar (edginet.org, CC0), as `pdftotext -raw` output:
     data/raw/mcheyne/edginet-year_classic_a4.raw.txt
  B. Truth For Life's reprint of "Daily Bread" (2021), the calendar rows only:
     data/raw/mcheyne/truthforlife-calendar-rows.txt

Both are read as untrusted data: parsed, never run. Every one of the 365 days must name the same
four readings in both copies, or the script lists the differences and exits 1. Run it with
`python3 -I tools/mcheyne_check.py`. Standard library only.

The output has one line per day: month, day, then the four readings in M'Cheyne's order (family
reading: two passages; private reading: two passages). A reading is a USFM book code and one or
more ranges in the calendar's own (King James) verse numbering, such as `EXO 11:1-12:21` or
`JER 36,45`. tools/build_plans.py turns these into an edition's plan.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RAW = ROOT / "data" / "raw" / "mcheyne"
OUT = ROOT / "data" / "plans" / "mcheyne-1842.tsv"
# Chapter lengths, only to see that "Isaiah 9:8-21, 10:1-4" is the same reading as
# "Isaiah 9:8-10:4". The English data numbers verses as the calendar does.
INDEX = ROOT / "Geneva" / "Resources" / "bible-index.json"

MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August",
          "September", "October", "November", "December"]
DAYS_IN_MONTH = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

EDGINGTON_BOOKS = {
    "Gn": "GEN", "Ex": "EXO", "Lv": "LEV", "Nu": "NUM", "Dt": "DEU", "Jsh": "JOS", "Jdg": "JDG",
    "Ruth": "RUT", "1Sa": "1SA", "2Sa": "2SA", "1Ki": "1KI", "2Ki": "2KI", "1Ch": "1CH",
    "2Ch": "2CH", "Ezra": "EZR", "Neh": "NEH", "Esth": "EST", "Job": "JOB", "Ps": "PSA",
    "Pr": "PRO", "Eccl": "ECC", "Song": "SNG", "Is": "ISA", "Jer": "JER", "La": "LAM",
    "Eze": "EZK", "Dn": "DAN", "Ho": "HOS", "Joel": "JOL", "Am": "AMO", "Ob": "OBA", "Jon": "JON",
    "Mic": "MIC", "Nah": "NAM", "Hab": "HAB", "Zph": "ZEP", "Hag": "HAG", "Zech": "ZEC",
    "Mal": "MAL", "Mt": "MAT", "Mk": "MRK", "Lk": "LUK", "Jn": "JHN", "Act": "ACT", "Ro": "ROM",
    "1Co": "1CO", "2Co": "2CO", "Gal": "GAL", "Eph": "EPH", "Phil": "PHP", "Col": "COL",
    "1Th": "1TH", "2Th": "2TH", "1Ti": "1TI", "2Ti": "2TI", "Tit": "TIT", "Philemon": "PHM",
    "He": "HEB", "Jas": "JAS", "1Pe": "1PE", "2Pe": "2PE", "1Jn": "1JN", "2Jn": "2JN",
    "3Jn": "3JN", "Jude": "JUD", "Rev": "REV",
}

TFL_BOOKS = {
    "Genesis": "GEN", "Exodus": "EXO", "Leviticus": "LEV", "Numbers": "NUM", "Deuteronomy": "DEU",
    "Joshua": "JOS", "Judges": "JDG", "Ruth": "RUT", "1 Samuel": "1SA", "2 Samuel": "2SA",
    "1 Kings": "1KI", "2 Kings": "2KI", "1 Chronicles": "1CH", "2 Chronicles": "2CH",
    "Ezra": "EZR", "Nehemiah": "NEH", "Esther": "EST", "Job": "JOB", "Psalm": "PSA",
    "Psalms": "PSA", "Proverbs": "PRO", "Ecclesiastes": "ECC", "Song of Solomon": "SNG",
    "Song of Songs": "SNG", "Song": "SNG", "Isaiah": "ISA", "Jeremiah": "JER", "Lamentations": "LAM",
    "Ezekiel": "EZK", "Daniel": "DAN", "Hosea": "HOS", "Joel": "JOL", "Amos": "AMO",
    "Obadiah": "OBA", "Jonah": "JON", "Micah": "MIC", "Nahum": "NAM", "Habakkuk": "HAB",
    "Zephaniah": "ZEP", "Haggai": "HAG", "Zechariah": "ZEC", "Malachi": "MAL",
    "Matthew": "MAT", "Mark": "MRK", "Luke": "LUK", "John": "JHN", "Acts": "ACT",
    "Romans": "ROM", "1 Corinthians": "1CO", "2 Corinthians": "2CO", "Galatians": "GAL",
    "Ephesians": "EPH", "Philippians": "PHP", "Phillipians": "PHP", "Colossians": "COL",
    "1 Thessalonians": "1TH", "2 Thessalonians": "2TH", "1 Timothy": "1TI", "2 Timothy": "2TI",
    "Titus": "TIT", "Philemon": "PHM", "Hebrews": "HEB", "James": "JAS", "1 Peter": "1PE",
    "2 Peter": "2PE", "1 John": "1JN", "2 John": "2JN", "3 John": "3JN", "Jude": "JUD",
    "Revelation": "REV",
}
# Books of one chapter: a copy may name them with no chapter ("Jude").
ONE_CHAPTER = {"OBA", "PHM", "2JN", "3JN", "JUD"}

NUMS = r"\d+(?::\d+)?(?:[-–]\d+(?::\d+)?)?(?:,\s*\d+(?::\d+)?(?:[-–]\d+(?::\d+)?)?)*"


def ranges(text: str) -> list[tuple[int, int | None, int, int | None]]:
    """'11, 12:1-21' -> [(11, None, 11, None), (12, 1, 12, 21)]: (c1, v1, c2, v2), None = whole."""
    out = []
    for piece in re.split(r",\s*", text.replace("–", "-")):
        m = re.fullmatch(r"(\d+)(?::(\d+))?(?:-(\d+)(?::(\d+))?)?", piece)
        if not m:
            raise ValueError(f"cannot read {piece!r}")
        c1, v1, a, b = m.group(1), m.group(2), m.group(3), m.group(4)
        c1 = int(c1)
        v1 = int(v1) if v1 else None
        if a is None:
            out.append((c1, v1, c1, v1))
        elif b is not None:
            out.append((c1, v1, int(a), int(b)))
        elif v1 is not None:
            out.append((c1, v1, c1, int(a)))  # 1:1-38: a verse in the same chapter
        else:
            out.append((c1, None, int(a), None))  # 9-10: chapters
    return out


def chapter_lengths() -> dict[str, list[int]]:
    import json
    return {b["id"]: b["verseCounts"] for b in json.loads(INDEX.read_text(encoding="utf-8"))["books"]}


LENGTHS = chapter_lengths()


def canonical(book: str, rs: list[tuple[int, int | None, int, int | None]]) -> str:
    """One spelling for a reading, so the two copies compare equal. 'Exodus 11, 12:1-21' and
    'Ex 11:1-12:21' both become 'EXO 11:1-12:21'; 'Genesis 9, 10' becomes 'GEN 9-10'."""
    # Join touching pieces: whole chapters in a row, and a whole chapter followed by a piece
    # that starts at verse 1 of the next.
    merged: list[list] = []
    for c1, v1, c2, v2 in rs:
        if merged:
            p = merged[-1]
            ends_chapter = p[3] is None or p[3] == LENGTHS[book][p[2] - 1]
            if ends_chapter and c1 == p[2] + 1 and v1 in (None, 1):
                if p[1] is None and v1 == 1:
                    p[1] = 1
                p[2], p[3] = c2, v2
                continue
        merged.append([c1, v1, c2, v2])
    parts = []
    for c1, v1, c2, v2 in merged:
        if v1 is None and v2 is not None:
            v1 = 1
        if v1 is not None and v2 is None:
            raise ValueError(f"{book} {c1}:{v1}-{c2}: a range that ends nowhere")
        start = f"{c1}" if v1 is None else f"{c1}:{v1}"
        if (c1, v1) == (c2, v2):
            parts.append(start)
        elif v2 is None:
            parts.append(f"{start}-{c2}")
        elif c1 == c2:
            parts.append(f"{start}-{v2}")
        else:
            parts.append(f"{start}-{c2}:{v2}")
    return f"{book} {','.join(parts)}"


def read_edgington() -> dict[tuple[int, int], list[str]]:
    lines = (RAW / "edginet-year_classic_a4.raw.txt").read_text(encoding="utf-8").splitlines()
    days: dict[tuple[int, int], list[str]] = {}
    month = None
    entries: list[list] = []
    for line in lines:
        s = line.strip()
        if not s or s.startswith("The M'Cheyne Bible Calendar") or s.startswith("Copyright"):
            continue
        if s in MONTHS:
            month = MONTHS.index(s) + 1
            continue
        m = re.match(r"^(\d+) (.*)$", s)
        expected_day = entries[-1][1] + 1 if entries and entries[-1][0] == month else 1
        if m and month and int(m.group(1)) == expected_day:
            # The next day. Any other number begins the tail of the day before ("1 Jn 4").
            entries.append([month, int(m.group(1)), m.group(2)])
        elif entries:
            entries[-1][2] += " " + s
        else:
            raise ValueError(f"stray line {s!r}")
    for month, day, text in entries:
        readings = []
        for piece in [p.strip() for p in text.split(";") if p.strip()]:
            m = re.fullmatch(r"([123] ?[A-Z][a-z]+|[A-Z][a-z]+)(?: (" + NUMS + "))?", piece)
            if not m:
                raise ValueError(f"{MONTHS[month - 1]} {day}: cannot read {piece!r}")
            name = m.group(1).replace(" ", "")
            book = EDGINGTON_BOOKS.get(name)
            if book is None:
                raise ValueError(f"{MONTHS[month - 1]} {day}: unknown book {name!r}")
            nums = m.group(2) or ("1" if book in ONE_CHAPTER else None)
            if nums is None:
                raise ValueError(f"{MONTHS[month - 1]} {day}: no chapter in {piece!r}")
            readings.append(canonical(book, ranges(nums)))
        if (month, day) in days:
            raise ValueError(f"{MONTHS[month - 1]} {day} twice")
        days[(month, day)] = readings
    return days


TFL_NAME = "|".join(sorted((re.escape(n) for n in TFL_BOOKS), key=len, reverse=True))


def read_truthforlife() -> dict[tuple[int, int], list[str]]:
    days: dict[tuple[int, int], list[str]] = {}
    for line in (RAW / "truthforlife-calendar-rows.txt").read_text(encoding="utf-8").splitlines():
        month_name, row = line.split("\t")
        month = MONTHS.index(month_name) + 1
        # "9  Genesis 9, 10  Matthew 9  9  Ezra 9  Acts 9": day, two passages, day, two passages.
        p = r"(%s)\s+(%s)" % (TFL_NAME, NUMS)
        m = re.fullmatch(r"(\d+)\s+%s\s+%s\s+\1\s+%s\s+%s" % (p, p, p, p), row.strip())
        if not m:
            raise ValueError(f"{month_name}: cannot read {row!r}")
        day = int(m.group(1))
        g = m.groups()[1:]
        readings = [canonical(TFL_BOOKS[g[i]], ranges(g[i + 1])) for i in range(0, 8, 2)]
        days[(month, day)] = readings
    return days


# Where the two copies disagree, a third copy decides: STEP Bible's table of the calendar
# (data/raw/mcheyne/stepbible-readings_mcheyne.json), which gives three of the four columns.
# Each entry: day, the copy that is wrong, its reading, the right reading, the STEP text.
ERRATA = [
    # The seven portions of Psalm 119 run 1-24, 25-48, 49-72, 73-96, ...; STEP agrees.
    ((6, 25), "Truth For Life", "PSA 119:74-96", "PSA 119:73-96", "{Ps.119:73-96}"),
]


def apply_errata(copies: dict[str, dict]) -> list[str]:
    import json
    step = {row[0].replace("  ", " "): row[1:] for row in
            json.loads((RAW / "stepbible-readings_mcheyne.json").read_text(encoding="utf-8"))}
    problems = []
    for (month, day), copy, wrong, right, witness in ERRATA:
        key = f"{MONTHS[month - 1][:3]} {day}"
        if witness not in step.get(key, []):
            problems.append(f"{key}: STEP does not read {witness}")
        readings = copies[copy][(month, day)]
        if wrong not in readings:
            problems.append(f"{key}: {copy} no longer reads {wrong}")
            continue
        readings[readings.index(wrong)] = right
    return problems


def main() -> int:
    a = read_edgington()
    b = read_truthforlife()
    problems = apply_errata({"Edgington": a, "Truth For Life": b})
    expected = [(m + 1, d + 1) for m in range(12) for d in range(DAYS_IN_MONTH[m])]
    for name, copy in (("Edgington", a), ("Truth For Life", b)):
        if sorted(copy) != expected:
            missing = sorted(set(expected) - set(copy))
            extra = sorted(set(copy) - set(expected))
            problems.append(f"{name}: days missing {missing[:5]}, extra {extra[:5]}")
        for key, readings in copy.items():
            if len(readings) != 4:
                problems.append(f"{name} {MONTHS[key[0] - 1]} {key[1]}: {len(readings)} readings {readings}")
    for key in expected:
        if a.get(key) != b.get(key):
            problems.append(f"{MONTHS[key[0] - 1]} {key[1]}: Edgington {a.get(key)} / Truth For Life {b.get(key)}")
    if problems:
        print("\n".join(problems))
        print(f"{len(problems)} difference(s); nothing written.")
        return 1
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w", encoding="utf-8") as f:
        f.write("# Robert Murray M'Cheyne, \"Daily Bread\" (Edinburgh, 1842). Public domain.\n")
        f.write("# Checked by tools/mcheyne_check.py: Edgington (CC0) and Truth For Life (2021) agree on all 365 days,\n")
        f.write("# after one misprint in Truth For Life (June 25, Psalm 119:74 for 119:73) settled by STEP Bible.\n")
        f.write("# month\tday\tfamily 1\tfamily 2\tprivate 1\tprivate 2 (King James verse numbers)\n")
        for key in expected:
            f.write(f"{key[0]}\t{key[1]}\t" + "\t".join(a[key]) + "\n")
    print(f"365 days agree; wrote {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
