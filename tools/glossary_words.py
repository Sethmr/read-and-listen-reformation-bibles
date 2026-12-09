#!/usr/bin/env python3
"""Counts the words of the English text, for choosing and checking the glossary.

    python3 -I tools/glossary_words.py                 # tools/reports/glossary-words.tsv

Reads Geneva/Resources/bible-*.json. A word is what the app's word split gives (single spaces),
lower-cased, with the punctuation around it taken off; the 1599 spelling (`o`) and the modern
letters (`m`) split into the same words in the same order, so each modern form is listed with
the 1599 spellings it stands for. The report has one line per modern form: count, form, 1599
spellings, and the first verse it is in.

tools/build_glossary.py checks the glossary itself against the text. Standard library only.
"""
from __future__ import annotations

import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Geneva" / "Resources"
REPORT = ROOT / "tools" / "reports" / "glossary-words.tsv"

# The same rule as GenevaCore's Glossary.normalize and the Kotlin port: lower case, curly
# apostrophes made straight, anything that is not a letter taken off both ends.
EDGE = re.compile(r"^[^a-z]+|[^a-z]+$")


def normalize(word: str) -> str:
    w = word.lower().replace("’", "'").replace("‘", "'")
    return EDGE.sub("", w)


def words():
    """(modern form, 1599 spelling, 'GEN 1:1') for every word of the text."""
    index = json.loads((RESOURCES / "bible-index.json").read_text(encoding="utf-8"))
    for book in index["books"]:
        data = json.loads((RESOURCES / f"bible-{book['id']}.json").read_text(encoding="utf-8"))
        for chapter in data["chapters"]:
            for verse in chapter["verses"]:
                o = verse["o"].split(" ")
                m = verse.get("m", verse["o"]).split(" ")
                assert len(o) == len(m), (book["id"], chapter["n"], verse["n"])
                for wo, wm in zip(o, m):
                    mo, oo = normalize(wm), normalize(wo)
                    if mo:
                        yield mo, oo, f"{book['id']} {chapter['n']}:{verse['n']}"


def main(argv: list[str]) -> int:
    count: Counter[str] = Counter()
    spellings: dict[str, Counter[str]] = defaultdict(Counter)
    first: dict[str, str] = {}
    for modern, old, ref in words():
        count[modern] += 1
        spellings[modern][old] += 1
        first.setdefault(modern, ref)
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    with REPORT.open("w", encoding="utf-8") as f:
        f.write("count\tmodern\t1599 spellings\tfirst verse\n")
        for form, n in sorted(count.items(), key=lambda x: (-x[1], x[0])):
            olds = ",".join(s for s, _ in spellings[form].most_common() if s != form)
            f.write(f"{n}\t{form}\t{olds}\t{first[form]}\n")
    print(f"{len(count)} forms, {sum(count.values())} words; wrote {REPORT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
