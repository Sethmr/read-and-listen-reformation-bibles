#!/usr/bin/env python3
"""Builds the English glossary of 1599 words from its hand-written source.

    python3 -I tools/build_glossary.py            # uses the saved dictionary excerpts only
    python3 -I tools/build_glossary.py --fetch    # also looks up words not yet saved (network)

Reads data/glossary/glossary-source.tsv (one entry a line: word, meaning, forms in modern
letters, Webster 1913 headword(s), phrases that confirm the sense, verses the entry is limited
to, and "inflects" for a verb whose other old endings the app may find by taking one off) and
the English text in Geneva/Resources/. Writes Geneva/Resources/glossary.json, which the English app bundles (format:
docs/GLOSSARY.md), entries ordered by how often they occur.

For each entry it:
- checks that every form is a word of the text, and adds the 1599 spellings of each form
  (the `o` text splits into the same words as the `m` text, so they line up word by word);
- checks that every verse it is limited to holds one of its forms;
- counts the words of the text it applies to (an entry limited to verses applies only there,
  and in those verses it wins over an entry of the same form that is not limited);
- checks the sense in Webster's Revised Unabridged Dictionary (1913, public domain): the entry
  is `confirmed` when the dictionary's text for its headword holds one of its phrases, and the
  phrase found is kept as the evidence. Excerpts are kept in data/raw/webster1913/excerpts.json
  so the build runs offline; --fetch looks up what is missing at websters1913.com, one page a
  second, and treats what comes back as untrusted text.

Exits 1 if a form or a verse is not in the text. Running it twice gives the same bytes.
Standard library only.
"""
from __future__ import annotations

import html
import json
import re
import sys
import subprocess
import time
import urllib.request
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Geneva" / "Resources"
SOURCE = ROOT / "data" / "glossary" / "glossary-source.tsv"
OUT = ROOT / "Geneva" / "Resources" / "glossary.json"
EXCERPTS = ROOT / "data" / "raw" / "webster1913" / "excerpts.json"
SITE = "https://www.websters1913.com/words/"
EXCERPT_LIMIT = 4000

# The lookup rule of GenevaCore's Glossary.normalize and the Kotlin port.
EDGE = re.compile(r"^[^a-z]+|[^a-z]+$")


def normalize(word: str) -> str:
    w = word.lower().replace("’", "'").replace("‘", "'")
    return EDGE.sub("", w)


def read_text():
    """For each modern form: its 1599 spellings, and the verses it is in (each word once)."""
    spellings: dict[str, set[str]] = defaultdict(set)
    tokens: list[tuple[str, str]] = []  # (modern form, verse) for every word
    index = json.loads((RESOURCES / "bible-index.json").read_text(encoding="utf-8"))
    for book in index["books"]:
        data = json.loads((RESOURCES / f"bible-{book['id']}.json").read_text(encoding="utf-8"))
        for chapter in data["chapters"]:
            for verse in chapter["verses"]:
                ref = f"{book['id']} {chapter['n']}:{verse['n']}"
                o = verse["o"].split(" ")
                m = verse.get("m", verse["o"]).split(" ")
                for wo, wm in zip(o, m):
                    mo = normalize(wm)
                    if mo:
                        spellings[mo].add(normalize(wo))
                        tokens.append((mo, ref))
    return spellings, tokens


def load_excerpts() -> dict[str, str]:
    if EXCERPTS.is_file():
        return json.loads(EXCERPTS.read_text(encoding="utf-8"))
    return {}


def fetch(headword: str, phrases: list[str]) -> str:
    """The dictionary's text for one headword, as plain text, or "" when it has none: the first
    EXCERPT_LIMIT characters, and the passage around any of `phrases` found further on (a sense
    deep in a long entry, such as "to wit" under Wit). Uses the system's curl (this Mac's
    Python has no certificate store); the page is only parsed."""
    url = SITE + urllib.request.quote(headword)
    result = subprocess.run(["curl", "-sL", "-m", "30", "-A", "Mozilla/5.0 (glossary check)",
                             "-w", "\n%{http_code}", url], capture_output=True, check=True)
    page, _, status = result.stdout.decode("utf-8", "replace").rpartition("\n")
    if status.strip() == "404":
        return ""
    if status.strip() != "200":
        raise SystemExit(f"{headword}: HTTP {status.strip()}")
    m = re.search(r'<div class="result-content">(.*?)</div>', page, re.S)
    if not m:
        return ""
    text = re.sub(r"<[^>]+>", " ", m.group(1))
    text = html.unescape(re.sub(r"\s+", " ", text)).strip()
    kept = text[:EXCERPT_LIMIT]
    for phrase in phrases:
        if re.search(re.escape(phrase), kept, re.I):
            continue
        m = re.search(re.escape(phrase), text, re.I)
        if m:
            kept += " … " + text[max(0, m.start() - 300):m.end() + 300]
    return kept


def save_excerpts(excerpts: dict[str, str]) -> None:
    EXCERPTS.parent.mkdir(parents=True, exist_ok=True)
    EXCERPTS.write_text(json.dumps(dict(sorted(excerpts.items())), ensure_ascii=False, indent=0) + "\n",
                        encoding="utf-8")


def main(argv: list[str]) -> int:
    do_fetch = "--fetch" in argv
    spellings, tokens = read_text()
    entries = []
    for line in SOURCE.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        word, meaning, forms, headwords, checks, verses, inflects = (line.split("\t") + [""] * 7)[:7]
        entries.append({
            "word": word, "meaning": meaning, "forms": forms.split(), "headwords": headwords.split("/"),
            "checks": [c for c in checks.split(";") if c], "verses": verses.split(" ") if verses else [],
            "inflects": inflects.strip() == "inflects",
        })
    # verses come as "GEN 45:6" pairs: rejoin book and place
    for e in entries:
        v = e["verses"]
        e["verses"] = [f"{v[i]} {v[i + 1]}" for i in range(0, len(v), 2)]

    problems = []
    for e in entries:
        for form in e["forms"]:
            if form not in spellings:
                problems.append(f"{e['word']}: {form!r} is not a word of the text")
    verses_of: dict[str, set[str]] = defaultdict(set)
    for form, ref in tokens:
        verses_of[form].add(ref)
    for e in entries:
        for ref in e["verses"]:
            if not any(ref in verses_of[f] for f in e["forms"]):
                problems.append(f"{e['word']}: {ref} has none of its forms")
    if problems:
        print("\n".join(problems))
        return 1

    # Count: each word of the text goes to the entries it applies to.
    limited = defaultdict(list)    # form -> entries limited to verses
    general = defaultdict(list)    # form -> entries not limited
    for i, e in enumerate(entries):
        for form in e["forms"]:
            (limited if e["verses"] else general)[form].append(i)
    counts = [0] * len(entries)
    for form, ref in tokens:
        here = [i for i in limited.get(form, []) if ref in entries[i]["verses"]]
        for i in here or general.get(form, []):
            counts[i] += 1

    excerpts = load_excerpts()
    for e in entries:
        for hw in e["headwords"]:
            if hw not in excerpts and do_fetch:
                phrases = [c for x in entries if hw in x["headwords"] for c in x["checks"]]
                excerpts[hw] = fetch(hw, phrases)
                save_excerpts(excerpts)
                time.sleep(1)

    out_entries = []
    unconfirmed = []
    for i, e in enumerate(entries):
        text = " ".join(excerpts.get(hw, "") for hw in e["headwords"])
        found = None
        for phrase in e["checks"]:
            m = re.search(re.escape(phrase), text, re.I)
            if m:
                start = max(0, m.start() - 50)
                found = (phrase, text[start:m.end() + 50].strip())
                break
        forms = list(dict.fromkeys(e["forms"]))
        old = sorted({s for f in e["forms"] for s in spellings[f]} - set(forms))
        entry = {"word": e["word"], "meaning": e["meaning"], "forms": forms + old, "count": counts[i]}
        if e["verses"]:
            entry["verses"] = e["verses"]
        if e["inflects"]:
            entry["inflects"] = True
        entry["source"] = {
            "dictionary": "Webster 1913",
            "headword": "/".join(e["headwords"]),
            "confirmed": found is not None,
        }
        if found:
            entry["source"]["evidence"] = found[1]
        else:
            unconfirmed.append(e["word"])
            entry["source"]["note"] = ("headword not in the dictionary" if not text
                                       else "the dictionary's entry does not give this sense in so many words")
        out_entries.append(entry)
    out_entries.sort(key=lambda x: (-x["count"], x["word"], x["meaning"]))
    for e in out_entries:
        if e["count"] == 0:
            problems.append(f"{e['word']}: applies to no word of the text")
    if problems:
        print("\n".join(problems))
        return 1
    glossary = {
        "schemaVersion": 1,
        "edition": "Geneva Bible, 1599",
        "language": "en",
        "source": "Written for this app; each sense checked against Webster's Revised Unabridged Dictionary (1913, public domain).",
        "entries": out_entries,
    }
    OUT.write_text(json.dumps(glossary, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    words = sum(e["count"] for e in out_entries)
    print(f"{len(out_entries)} entries, {words} words of the text covered, "
          f"{len(out_entries) - len(unconfirmed)} confirmed, {len(unconfirmed)} not confirmed"
          + (f" ({', '.join(unconfirmed)})" if unconfirmed else ""))
    print(f"wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
