#!/usr/bin/env python3
"""Builds staging notes for the Old Testament and Revelation from CC0 EEBO-TCP transcriptions.

    python3 -I tools/build_notes_tcp.py

Sources (downloaded into data/raw/notes-source/, not tracked; see docs/notes-source/REPORT.md):
- A10675: the Geneva Bible of 1561 (STC 2095), Phase I, CC0 1.0. Old Testament notes; the 1599
  printings carry these 1560 notes in the Old Testament.
- A16102: Junius's commentary on Revelation in English, 1592 (STC 2988), Phase I, CC0 1.0. The
  1599 printings carry these Revelation notes.

Reads the Bible text in Geneva/Resources/bible-<ID>.json (read only) to place each note on a
word of the app's verse, and the proofreading (see docs/notes-source/PROOFREADING.md):
data/notes-tcp/pass1/NNN.tsv, the machine reading of each scan page, then
data/notes-tcp/corrections.tsv, a person's, which wins. Writes, all under data/notes-tcp/:
- notes-<ID>.json in the app's notes format (docs/DATA_FORMAT.md), plus staging fields the app
  ignores: "source" on the file, "flags" on a note that still needs a proofreader, and "checked"
  (or "argument_checked") naming who read a note against the scan;
- queue.tsv, one line per flagged note, the proofreading work list;
- SUMMARY.md, counts per book.

Nothing here writes to Geneva/: the staging files replace the shipped notes only after
proofreading and the legal gate.

What it does to the transcription, and nothing more:
- joins words the printer broke at a line end (EOLhyphen, EOLunhyphen);
- expands the abbreviation stroke (vpō -> vpon) to n or m, by which form the 1599 text knows;
- drops the 1560 stress accents on names (Obadiáh -> Obadiah), as the 1599 printing does;
- turns long s into s, "&" into "and" and "&c" into "etc.", as the app's 1599 text does;
- marks each illegible word (<gap>) as "…" and flags the note;
- joins a word split in two by the keyer when the first half is not a word and the whole is
  (listed in SUMMARY.md); every other unknown word is only flagged, never changed.

Notes kept: the lettered notes (a-z; numbers too in Revelation), which are the notes the app
shows today. Skipped and counted: "Or," variant readings (keys “ ”), cross references (*, ‖ and
unkeyed references), and the few () headings. An unkeyed note that reads like a gloss is kept
in Revelation with key "?" and flagged (A16102 drops some 1599 keys); in the Old Testament it
is only listed in the queue.

Treats the XML as untrusted text: regular expressions only, nothing evaluated. Standard
library only. Running it twice gives the same bytes.
"""
from __future__ import annotations

import collections
import csv
import difflib
import html
import json
import re
import sys
import unicodedata

stats_dups = []  # verses left with two notes on one key letter after the corrections
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from modern_letters import loose  # noqa: E402

RAW = ROOT / "data/raw/notes-source"
OUT = ROOT / "data/notes-tcp"
RES = ROOT / "Geneva/Resources"

OT = [
    ("Genesis", "GEN"), ("Exodus", "EXO"), ("Leviticus", "LEV"), ("Numbers", "NUM"),
    ("Deuteronomy", "DEU"), ("Joshua", "JOS"), ("Judges", "JDG"), ("Ruth", "RUT"),
    ("1 Samuel", "1SA"), ("2 Samuel", "2SA"), ("1 Kings", "1KI"), ("2 Kings", "2KI"),
    ("1 Chronicles", "1CH"), ("2 Chronicles", "2CH"), ("Ezra", "EZR"), ("Nehemiah", "NEH"),
    ("Esther", "EST"), ("Job", "JOB"), ("Psalms", "PSA"), ("Proverbs", "PRO"),
    ("Ecclesiastes", "ECC"), ("Song of Solomon", "SNG"), ("Isaiah", "ISA"),
    ("Jeremiah", "JER"), ("Lamentations", "LAM"), ("Ezekiel", "EZK"), ("Daniel", "DAN"),
    ("Hosea", "HOS"), ("Joel", "JOL"), ("Amos", "AMO"), ("Obadiah", "OBA"), ("Jonah", "JON"),
    ("Micah", "MIC"), ("Nahum", "NAM"), ("Habakkuk", "HAB"), ("Zephaniah", "ZEP"),
    ("Haggai", "HAG"), ("Zechariah", "ZEC"), ("Malachi", "MAL"),
]
A10675 = RAW / "tcp-A10675-full/A10675.xml"
A16102 = RAW / "tcp-A16102/A16102.xml"
SOURCE = {
    "A10675": {"tcp": "A10675", "work": "The Bible and Holy Scriptures (Geneva), 1561, STC 2095",
               "licence": "CC0 1.0 (EEBO-TCP Phase I)"},
    "A16102": {"tcp": "A16102", "work": "F. Junius, Apocalypsis: a briefe and learned commentarie, 1592, STC 2988",
               "licence": "CC0 1.0 (EEBO-TCP Phase I)"},
}
GAP = "…"
MACRON = "̄"
REF_WORD = re.compile(r"^(?:\d+[.,;:]?|[A-Z][a-z]{0,6}\.|[ivxlc]+\.|&|and|chap\.?|ver\.?|vers\.?)$", re.I)


# ---------------------------------------------------------------- lexicon

def key(word):
    """Spelling-blind key used both for the lexicon and for aligning 1561 words with 1599 words."""
    w = re.sub(r"[^A-Za-z]", "", word)
    if not w:
        return ""
    return loose(w).replace("v", "u").replace("j", "i")


def load_bible():
    bible = {}
    for f in sorted(RES.glob("bible-*.json")):
        d = json.loads(f.read_text(encoding="utf-8"))
        if "chapters" not in d:
            continue
        bible[d["id"]] = {str(c["n"]): {str(v["n"]): v["o"] for v in c["verses"]} for c in d["chapters"]}
    return bible


def load_lexicon(bible):
    words, keys = set(), set()
    for book in bible.values():
        for ch in book.values():
            for o in ch.values():
                for w in re.findall(r"[A-Za-z]+", o):
                    words.add(w.lower())
    dict_path = Path("/usr/share/dict/words")
    if dict_path.exists():
        for w in dict_path.read_text(encoding="utf-8", errors="replace").split():
            words.add(w.lower())
    for w in words:
        keys.add(key(w))
    return words, keys


# ---------------------------------------------------------------- text cleaning

def expand_macron(word, words):
    """vpō -> vpon; inco̅municable -> incommunicable. Picks n or m by what the lexicon knows."""
    parts = word.split(MACRON)
    if len(parts) == 1:
        return word
    options = [""]
    for i, part in enumerate(parts[:-1]):
        options = [o + part + x for o in options for x in ("n", "m")] if part and part[-1].lower() in "aeiouy" \
            else [o + part for o in options]
    options = [o + parts[-1] for o in options]
    for o in options:
        if re.sub(r"[^a-z]", "", o.lower()) in words:
            return o
    # No lexicon hit: m before b or p, else n.
    out = parts[0]
    for part in parts[1:]:
        if out and out[-1].lower() in "aeiouy":
            out += "m" if part[:1].lower() in ("b", "p") else "n"
        out += part
    return out


def clean(xml, words):
    """TEI fragment -> (plain text, number of illegible words)."""
    s = re.sub(r"\s*<g ref=\"char:EOL(?:un)?hyphen\"/>\s*", "", xml)
    s = re.sub(r"<g ref=\"char:cmbAbbrStroke\">[^<]*</g>", MACRON, s)
    gaps = len(re.findall(r"<gap\b", s))
    s = re.sub(r"<gap\b.*?</gap>", f" {GAP} ", s, flags=re.S)
    s = re.sub(r"<[^>]+>", " ", s)
    s = html.unescape(s).replace("ſ", "s").replace("VV", "W").replace("vv", "w")
    s = re.sub(r"\s+", " ", s).strip()
    s = re.sub(r"\s+" + MACRON, MACRON, s)
    s = re.sub(r"\S*" + MACRON + r"\S*", lambda m: expand_macron(m.group(0), words), s)
    s = s.replace(MACRON, "")
    # The 1560 printing marks stress on names (Obadiáh, Iaakób); the 1599 text does not.
    s = unicodedata.normalize("NFC", re.sub(r"[\u0300\u0301]", "", unicodedata.normalize("NFD", s)))
    s = re.sub(r"&\s*c\b\.?", "etc.", s)
    s = re.sub(r"\s*&\s*", " and ", s)
    s = re.sub(r"\s+([,.;:?!)])", r"\1", s)
    return s.strip(), gaps


def join_splits(text, keys, joins):
    """'coue red' -> 'couered' when 'coue' is no word and 'couered' is one."""
    toks = text.split(" ")
    out = []
    i = 0
    while i < len(toks):
        a = toks[i]
        if i + 1 < len(toks):
            b = toks[i + 1]
            ka, kb, kab = key(a), key(b), key(a + b)
            if (ka and kab and (ka not in keys or kb not in keys) and kab in keys
                    and re.fullmatch(r"[A-Za-z]+", a) and re.match(r"[A-Za-z]", b)):
                out.append(a + b)
                joins[f"{a} {b} -> {a + b}"] += 1
                i += 2
                continue
        out.append(a)
        i += 1
    return " ".join(out)


ABBREVIATIONS = set("""gen gene exo exod leu leuit nom nomb num deu deut deute iosh iudg iud ruth sam king kin
chro chron ezra nehe nehem est iob psal psa prou pro eccl eccles song isa ier iere iers lam ezek
eze dan hos hose ose ioel amos obad ionah mic mich nah hab habak zeph hag zech zach mal matt mat
mar mark luk luke iohn ioh act rom cor gal ephe eph phil col thes tim tit philem ebr heb iam pet
reu apoc chap ver vers etc ch ebr chal gre lat""".split())
INFLECTIONS = ("es", "s", "eth", "th", "ed", "d", "ing", "est", "ly", "nes", "ment", "ments")


def is_known(w, words, keys):
    lw = w.lower()
    if len(w) == 1 or lw in words or lw in ABBREVIATIONS or key(w) in keys:
        return True
    return any(lw.endswith(x) and len(lw) - len(x) >= 3 and
               (lw[: -len(x)] in words or key(lw[: -len(x)]) in keys or key(lw[: -len(x)] + "e") in keys)
               for x in INFLECTIONS)


def unknown_words(text, words, keys):
    return [w for w in re.findall(r"[A-Za-z]+", text) if not is_known(w, words, keys)]


def looks_like_reference(text):
    toks = text.replace(GAP, "").split()
    if not toks:
        return True
    refy = sum(1 for t in toks if REF_WORD.match(t))
    return len(toks) < 5 or refy / len(toks) > 0.5


# ---------------------------------------------------------------- alignment

def align(tcp_words, app_words):
    """Index in tcp_words -> index in app_words, for words that line up."""
    tk = [key(w) for w in tcp_words]
    ak = [key(w) for w in app_words]
    mapping = {}
    sm = difflib.SequenceMatcher(None, tk, ak, autojunk=False)
    for op, i1, i2, j1, j2 in sm.get_opcodes():
        if op == "equal":
            for d in range(i2 - i1):
                mapping[i1 + d] = j1 + d
        elif op == "replace":
            for i in range(i1, i2):
                best, score = None, 0.0
                for j in range(j1, j2):
                    r = difflib.SequenceMatcher(None, tk[i], ak[j]).ratio()
                    if r > score:
                        best, score = j, r
                if best is not None and score >= 0.6:
                    mapping[i] = best
    return mapping, sm.ratio()


def verse_ratio(tcp_text, app_text):
    return difflib.SequenceMatcher(None, [key(w) for w in tcp_text.split()],
                                   [key(w) for w in app_text.split()], autojunk=False).ratio()


# ---------------------------------------------------------------- parsing

NOTE_RE = re.compile(r"(<note\b[^>]*>.*?</note>)", re.S)
NOTE_PARTS = re.compile(r"<note\b([^>]*)>(.*?)</note>", re.S)


def book_slices(xml):
    starts = [(m.start(), m.group(1)) for m in re.finditer(r'<div n="([^"]+)" type="book"', xml)]
    for (s, name), (e, _) in zip(starts, starts[1:] + [(len(xml), None)]):
        yield name, xml[s:e]


def chapter_slices(book_xml):
    marks = list(re.finditer(r'<div n="(\d+)" type="(?:chapter|Psalm)"', book_xml))
    if not marks:
        # A one-chapter book (Obadiah) has no chapter division: the verses follow the argument.
        cut = book_xml.find("</argument>")
        cut = cut + len("</argument>") if cut >= 0 else 0
        return book_xml[:cut], [("1", book_xml[cut:])]
    head = book_xml[: marks[0].start()]
    out = []
    for m, nxt in zip(marks, marks[1:] + [None]):
        out.append((m.group(1), book_xml[m.start(): nxt.start() if nxt else len(book_xml)]))
    return head, out


def parse_paragraph(body, words, keys, joins):
    """-> (verse text without notes, [(position, key, note text, gaps)])"""
    pieces = NOTE_RE.split(body)
    tokens, notes = [], []
    for piece in pieces:
        m = NOTE_PARTS.fullmatch(piece)
        if m:
            attrs, inner = m.groups()
            k = re.search(r'\bn="([^"]*)"', attrs)
            text, gaps = clean(inner, words)
            text = join_splits(text, keys, joins)
            notes.append((len(tokens), k.group(1) if k else None, text, gaps))
        else:
            text, _ = clean(piece, words)
            text = re.sub(r"[¶*]", " ", text)
            tokens.extend(text.split())
    if tokens and re.fullmatch(r"\d+", tokens[0]):
        tokens = tokens[1:]
        notes = [(max(p - 1, 0), k, t, g) for p, k, t, g in notes]
    return " ".join(tokens), notes


def book_argument(head_xml, words, keys, joins):
    m = re.search(r"<argument>(.*?)</argument>", head_xml, re.S)
    if not m:
        return None, 0
    body = re.sub(r"<head>.*?</head>", "", m.group(1), flags=re.S)
    body = NOTE_RE.sub(" ", body)
    text, gaps = clean(body, words)
    return join_splits(text, keys, joins), gaps


def classify(k, text, book_id):
    """-> kept key, or None with the reason it is skipped."""
    if k is None:
        if looks_like_reference(text):
            return None, "reference"
        return ("?", None) if book_id == "REV" else (None, "unkeyed gloss")
    if re.fullmatch(r"[a-z]|\d+|\d+[a-z]", k):
        return k, None
    if k in ("“", "”"):
        return None, "variant reading"
    if k in ("*", "‖"):
        return None, "reference"
    return None, f"key {k}"


def build_book(book_id, src_id, head_xml, chapters, app_book, words, keys, stats, queue, joins):
    out = {"id": book_id}
    arg, arg_gaps = book_argument(head_xml, words, keys, joins) if book_id != "REV" else (None, 0)
    if arg:
        out["argument"] = arg
        if arg_gaps:
            queue.append([book_id, "", "", "argument", f"gaps:{arg_gaps}", arg[:160]])
            stats["argument gaps"] += arg_gaps
    out["source"] = SOURCE[src_id]
    out["chapters"] = {}
    for ch, ch_xml in chapters:
        app_ch = app_book.get(ch)
        if app_ch is None:
            stats["chapters missing in app text"] += 1
            continue
        ch_xml = re.sub(r"<argument>.*?</argument>", "", ch_xml, flags=re.S)
        ch_xml = re.sub(r"<head>.*?</head>", "", ch_xml, flags=re.S)
        verses = collections.OrderedDict()
        last = None
        for m in re.finditer(r"<p(?: n=\"(\d+)\")?>(.*?)</p>", ch_xml, re.S):
            n, body = m.groups()
            if n is None:
                n = last or "1"
            last = n
            text, notes = parse_paragraph(body, words, keys, joins)
            if n in verses:
                base = len(verses[n][0].split()) if verses[n][0] else 0
                verses[n] = ((verses[n][0] + " " + text).strip(), verses[n][1] + [(p + base, k, t, g) for p, k, t, g in notes])
            else:
                verses[n] = (text, notes)
        ch_out = {}
        for n, (text, notes) in verses.items():
            kept = []
            for pos, k, ntext, gaps in notes:
                kk, why = classify(k, ntext, book_id)
                if kk is None:
                    stats[f"skipped: {why}"] += 1
                    if why == "unkeyed gloss":
                        queue.append([book_id, ch, n, "-", "unkeyed gloss (check the scan for a key)", ntext[:160]])
                    continue
                kept.append((pos, kk, ntext, gaps))
            if not kept:
                continue
            target, flags_v = n, []
            if n not in app_ch:
                target = max(app_ch, key=int) if int(n) > max(map(int, app_ch)) else min(app_ch, key=int)
                flags_v.append(f"verse {n} not in app text")
            elif verse_ratio(text, app_ch[n]) < 0.35:
                best = max((v for v in (str(int(n) - 1), str(int(n) + 1)) if v in app_ch),
                           key=lambda v: verse_ratio(text, app_ch[v]), default=None)
                if best and verse_ratio(text, app_ch[best]) > verse_ratio(text, app_ch[n]) + 0.25:
                    target = best
                    flags_v.append(f"printed as verse {n}")
            app_words = app_ch[target].split(" ")
            mapping, _ = align(text.split(), app_words)
            for pos, kk, ntext, gaps in kept:
                note = {"k": kk}
                flags = list(flags_v)
                w = mapping.get(pos)
                if pos >= len(text.split()):
                    w = None
                elif w is None:
                    flags.append("no word match")
                if w is not None:
                    anchor = re.sub(r"[^\w'-]", "", app_words[w])
                    if anchor:
                        note["anchor"] = anchor
                    note["w"] = w
                note["text"] = ntext
                if gaps:
                    flags.append(f"gaps:{gaps}")
                if kk == "?":
                    flags.append("key lost")
                if flags:
                    note["flags"] = flags
                ch_out.setdefault(target, []).append(note)
        if ch_out:
            out["chapters"][ch] = {v: ch_out[v] for v in sorted(ch_out, key=int)}
    return out


# ---------------------------------------------------------------- corrections

def load_corrections():
    """Rows from pass1/NNN.tsv (the machine reading of each scan page, in page order), then from
    pass1/w1594-NNN.tsv (leaves the 1599 scan copy lacks, read in the 1594 printing), then from
    corrections.tsv (a person's). Within pass 1 the first row for a note and field wins: a note
    near a page edge can be listed by two pages. A person's row is applied after, so it wins."""
    rows, seen = [], set()
    # The 1599 scan pages first, then pages of a second printing read where the 1599 copy lacks a
    # leaf (w1594-NNN.tsv: the Barker 1594 quarto, by its scan leaf), then a person's rows.
    files = (sorted((OUT / "pass1").glob("[0-9][0-9][0-9].tsv"))
             + sorted((OUT / "pass1").glob("w1594-[0-9][0-9][0-9].tsv")) + [OUT / "corrections.tsv"])
    for path in files:
        if not path.exists():
            continue
        person = path.name == "corrections.tsv"
        with path.open(encoding="utf-8", newline="") as f:
            for row in csv.DictReader((line for line in f if not line.startswith("#")), delimiter="\t"):
                ident = (row["book"], row["chapter"], row["verse"], row["k"], row["field"],
                         row["value"] if row["field"] == "add" else "")
                if not person and ident in seen:
                    continue
                seen.add(ident)
                rows.append(row)
    return rows


def apply_corrections(books, rows, stats):
    """Each row: book chapter verse k field value checked_by scan_page. field is text, k, w,
    anchor, verse (move the note), drop (remove it), add (value is the text of a new note), or
    argument (the book's argument; chapter, verse and k empty). A corrected note loses its flags,
    since the proofreader has read it against the scan, and gains a staging field "checked"
    (who read it).

    Key letters: a page often renames a run of keys at once (q to r, r to s) because the 1599
    prints a note fewer or more than the 1561. So a k row and a drop row find their note by the
    letter it had before any row ran, and a text (or other) row finds it by its letter now,
    preferring a note that a k or add row gave that letter. Row order within a page then does not
    matter, and a renamed note is never taken for the one it was renamed onto."""
    unmatched = []
    for b in books.values():
        for vs in b["chapters"].values():
            for ns in vs.values():
                for n in ns:
                    n["_k0"] = n["k"]

    def pick(notes, key, field):
        if field == "k":
            c = [n for n in notes if n["_k0"] == key and not n.get("_rn")]
        elif field == "drop":
            c = [n for n in notes if n["k"] == key and not n.get("_rn")]
        else:
            c = [n for n in notes if n["k"] == key and n.get("_rn")]
        return (c or [n for n in notes if n["k"] == key] or [None])[0]

    for r in rows:
        b = books.get(r["book"])
        if b is not None and r["field"] == "argument":
            b["argument"] = r["value"]
            b["argument_checked"] = r.get("checked_by") or ""
            stats["corrections applied"] += 1
            continue
        ch = b["chapters"].setdefault(r["chapter"], {}) if b else None
        if ch is None:
            unmatched.append(r)
            continue
        if r["field"] == "add":
            ch.setdefault(r["verse"], []).append({"k": r["k"], "text": r["value"],
                                                  "checked": r.get("checked_by") or "",
                                                  "_k0": r["k"], "_rn": True})
            stats["corrections applied"] += 1
            continue
        notes = ch.get(r["verse"], [])
        hit = pick(notes, r["k"], r["field"])
        if hit is None:
            unmatched.append(r)
            continue
        f, v = r["field"], r["value"]
        if f == "drop":
            notes.remove(hit)
        elif f == "verse":
            notes.remove(hit)
            ch.setdefault(v, []).append(hit)
        elif f == "w":
            hit["w"] = int(v)
        elif f in ("text", "k", "anchor"):
            hit[f] = v
            if f == "k":
                hit["_rn"] = True
        else:
            unmatched.append(r)
            continue
        hit.pop("flags", None)
        hit["checked"] = r.get("checked_by") or ""
        stats["corrections applied"] += 1
    for bid, b in books.items():
        for ch in list(b["chapters"]):
            for v in list(b["chapters"][ch]):
                keys = collections.Counter(n["k"] for n in b["chapters"][ch][v])
                for n in b["chapters"][ch][v]:
                    n.pop("_k0", None)
                    n.pop("_rn", None)
                for k, c in keys.items():
                    if c > 1:
                        stats["duplicate keys after corrections"] += 1
                        stats_dups.append(f"{bid} {ch}:{v} {k}")
                if not b["chapters"][ch][v]:
                    del b["chapters"][ch][v]
            if not b["chapters"][ch]:
                del b["chapters"][ch]
    return unmatched


# ---------------------------------------------------------------- main

def main():
    for p in (A10675, A16102):
        if not p.exists():
            sys.exit(f"missing source {p.relative_to(ROOT)}: see docs/notes-source/REPORT.md")
    bible = load_bible()
    words, keys = load_lexicon(bible)
    stats_all, queue, joins, books, per_book = collections.Counter(), [], collections.Counter(), {}, {}

    xml = A10675.read_text(encoding="utf-8")
    slices = dict(book_slices(xml))
    for name, bid in OT:
        head, chapters = chapter_slices(slices[name])
        st = collections.Counter()
        books[bid] = build_book(bid, "A10675", head, chapters, bible[bid], words, keys, st, queue, joins)
        per_book[bid] = st
        stats_all.update(st)

    xml = A16102.read_text(encoding="utf-8")
    body = xml[xml.find('<div n="1" type="chapter"'):]
    _, chapters = chapter_slices(body)
    st = collections.Counter()
    books["REV"] = build_book("REV", "A16102", "", chapters, bible["REV"], words, keys, st, queue, joins)
    per_book["REV"] = st
    stats_all.update(st)

    # Unknown words: a word the lexicon does not know is flagged only when it is rare in the whole
    # transcription (one or two uses). Keying errors seldom repeat; 1560 spellings (shulde,
    # thogh, promes) recur hundreds of times.
    freq = collections.Counter()
    unk = {}
    for bid, d in books.items():
        for ch, vs in d["chapters"].items():
            for v, ns in vs.items():
                for i, n in enumerate(ns):
                    bad = unknown_words(n["text"], words, keys)
                    unk[(bid, ch, v, i)] = bad
                    freq.update(w.lower() for w in bad)
    for (bid, ch, v, i), bad in unk.items():
        rare = [w for w in bad if freq[w.lower()] <= 2]
        if rare:
            n = books[bid]["chapters"][ch][v][i]
            n.setdefault("flags", []).append("check:" + ",".join(rare[:8]))

    unmatched = apply_corrections(books, load_corrections(), stats_all)
    queue[:] = [q for q in queue if not (q[3] == "argument" and "argument_checked" in books[q[0]])]
    # An unkeyed 1561 gloss needed a person only to see whether the 1599 keys it. Once every page
    # of a book has been read (all its notes "checked"), pass 1 has added each lettered 1599 note
    # the 1561 lacks, so the book's unkeyed glosses leave the queue.
    done = {bid for bid, d in books.items()
            if all(n.get("checked") for vs in d["chapters"].values() for ns in vs.values() for n in ns)}
    queue[:] = [q for q in queue if not (q[3] == "-" and q[0] in done)]

    for bid, d in books.items():
        st = per_book[bid]
        for key_ in ("notes", "notes clean", "notes with illegible words", "illegible words in notes",
                     "notes with unknown words", "notes without a word match"):
            st[key_] = 0
        for ch, vs in d["chapters"].items():
            for v, ns in vs.items():
                for n in ns:
                    fl = n.get("flags", [])
                    st["notes"] += 1
                    if not fl:
                        st["notes clean"] += 1
                        continue
                    queue.append([bid, ch, v, n["k"], "; ".join(fl), n["text"][:160]])
                    for f in fl:
                        if f.startswith("gaps:"):
                            st["notes with illegible words"] += 1
                            st["illegible words in notes"] += int(f[5:])
                        elif f.startswith("check:"):
                            st["notes with unknown words"] += 1
                        elif f == "no word match":
                            st["notes without a word match"] += 1
    applied = stats_all["corrections applied"]
    stats_all = sum(per_book.values(), collections.Counter())
    stats_all["corrections applied"] = applied
    queue.sort(key=lambda r: (r[0] != "" and [b for _, b in OT + [("", "REV")]].index(r[0]),
                              int(r[1] or 0), int(r[2] or 0)))

    OUT.mkdir(exist_ok=True)
    for bid, d in books.items():
        (OUT / f"notes-{bid}.json").write_text(json.dumps(d, ensure_ascii=False, separators=(",", ":")) + "\n",
                                               encoding="utf-8")
    with (OUT / "queue.tsv").open("w", encoding="utf-8", newline="") as f:
        w = csv.writer(f, delimiter="\t", lineterminator="\n")
        w.writerow(["book", "chapter", "verse", "k", "issue", "text (first 160 characters)"])
        w.writerows(queue)

    current = {}
    for f in RES.glob("notes-*.json"):
        d = json.loads(f.read_text(encoding="utf-8"))
        current[d["id"]] = sum(len(ns) for vs in d["chapters"].values() for ns in vs.values())
    lines = ["# Staging notes from EEBO-TCP: counts", "",
             "Generated by `tools/build_notes_tcp.py`; do not edit by hand.", "",
             "| Book | Notes | Clean | With illegible words | Illegible words | With a rare unknown word | No word match | App today |",
             "|---|---:|---:|---:|---:|---:|---:|---:|"]
    for bid in [b for _, b in OT] + ["REV"]:
        s = per_book[bid]
        lines.append(f"| {bid} | {s['notes']} | {s['notes clean']} | {s['notes with illegible words']} | "
                     f"{s['illegible words in notes']} | {s['notes with unknown words']} | "
                     f"{s['notes without a word match']} | {current.get(bid, 0)} |")
    s = stats_all
    lines.append(f"| **All** | **{s['notes']}** | **{s['notes clean']}** | **{s['notes with illegible words']}** | "
                 f"**{s['illegible words in notes']}** | **{s['notes with unknown words']}** | "
                 f"**{s['notes without a word match']}** | |")
    lines += ["", "## Other counts", ""]
    for k in sorted(s):
        if k.startswith("skipped") or k in ("argument gaps", "chapters missing in app text", "corrections applied"):
            lines.append(f"- {k}: {s[k]}")
    lines.append(f"- corrections not matched to a note: {len(unmatched)}")
    lines += ["", f"## Keyer splits joined automatically ({sum(joins.values())})", ""]
    for j, c in sorted(joins.items(), key=lambda x: (-x[1], x[0])):
        lines.append(f"- {j}" + (f" ({c})" if c > 1 else ""))
    (OUT / "SUMMARY.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({k: s[k] for k in ("notes", "notes clean", "notes with illegible words",
                                        "illegible words in notes", "notes with unknown words",
                                        "notes without a word match")}, indent=1))
    print("queue lines", len(queue), "joins", sum(joins.values()), "unmatched corrections", len(unmatched))
    if stats_dups:
        print("two notes on one key letter:", ", ".join(stats_dups))


if __name__ == "__main__":
    main()
