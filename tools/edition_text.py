#!/usr/bin/env python3
"""Build one sibling edition's Bible text: Editions/<id>/Bundle/ from the download named in
Editions/<id>/edition.json (docs/SIBLINGS.md, docs/DATA_FORMAT.md).

  python3 -I tools/edition_text.py reinavalera

Writes bible-index.json, 66 bible-<ID>.json and ATTRIBUTION.txt, and a report in
tools/reports/<id>/text.txt. Deterministic: run twice, same bytes. Exits 1 when the download's
SHA-256, the expected counts or any check on the cleaned text fails. The English app is not built
by this script (tools/build_data.py builds it) and nothing English is read or written.

The source is read by the language pilot's readers (tools/lang_pilot/texts.py), straight out of
the zip: nothing is unpacked and nothing from the archive is run.
"""
import collections
import hashlib
import os
import re
import sys
import unicodedata

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS)                                   # -I drops the script directory from the path
sys.path.insert(0, os.path.join(TOOLS, "lang_pilot"))
sys.dont_write_bytecode = True

from edition_common import ROOT, EditionError, bundle_dir, check, dump, edition_dir, load, reports_dir  # noqa: E402
import texts  # noqa: E402

NNBSP = " "


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def source_path(module):
    if module in texts.SWORD:
        return os.path.join(texts.RAW, module, f"{module}.zip")
    check(module in texts.EBIBLE, f"tools/lang_pilot/texts.py does not know the source {module!r}; add it to EBIBLE or SWORD")
    return os.path.join(texts.RAW, module, f"{module}_usfm.zip")


# ---------------------------------------------------------------- cleaning

def lower_drop_caps(text, small):
    """A printed drop-cap carried into the text ("NEL principio", "IL Signore") becomes ordinary
    capitals. `small` lists the short words that go fully to lower case after the first word."""
    out = []
    for i, w in enumerate(text.split(" ")):
        core = re.sub(r"[^\w]", "", w)
        if len(core) >= 2 and core.isupper() and core.isalpha():
            low = w.lower()
            if i == 0:
                w = low[0].upper() + low[1:]
            elif core.lower() in small:
                w = low
            else:
                w = re.sub(r"[^\W\d_]", lambda m: m.group(0).upper(), low, count=1)
        out.append(w)
    return " ".join(out)


def cleaner(rules):
    """The cleaning named in edition.json "clean", as one function of a verse's text.

    strip             literal strings taken out (a paragraph mark, brackets round supplied words)
    replace           [pattern, replacement] regular expressions, applied in order
    rules             any of:
                        "no-space-before-punctuation"   "word ," becomes "word,"
                        "french-spacing"                a no-break thin space before ; : ! ? and inside guillemets
                        "lower-drop-caps"               see lower_drop_caps; needs "smallWords"
    """
    strip = rules.get("strip", [])
    replace = [(re.compile(p), r) for p, r in rules.get("replace", [])]
    named = set(rules.get("rules", []))
    unknown = named - {"no-space-before-punctuation", "french-spacing", "lower-drop-caps"}
    check(not unknown, f"edition.json clean.rules: unknown rule {sorted(unknown)}")
    small = set(rules.get("smallWords", []))

    def clean(s):
        for lit in strip:
            s = s.replace(lit, "")
        for pat, rep in replace:
            s = pat.sub(rep, s)
        s = re.sub(r"\s+", " ", s).strip()
        if "no-space-before-punctuation" in named:
            s = re.sub(r" ([,.;:!?)])", r"\1", s)
        if "french-spacing" in named:
            s = re.sub(r"[   ]+([;:!?»])", NNBSP + r"\1", s)
            s = re.sub(r"«[   ]+", "«" + NNBSP, s)
            s = re.sub(r" ([,.])", r"\1", s)
        if "lower-drop-caps" in named:
            s = lower_drop_caps(s, small)
        return unicodedata.normalize("NFC", s)

    return clean


# ---------------------------------------------------------------- build

def build(ident):
    cfg = load(ident)
    src = cfg["source"]
    path = source_path(src["module"])
    check(os.path.exists(path), f"missing download {os.path.relpath(path, ROOT)} (tools/lang_pilot/fetch.py fetches it)")
    digest = sha256(path)
    check(digest == src["sha256"], f"{os.path.basename(path)} SHA-256 is {digest}, edition.json says {src['sha256']}")

    t = texts.read(src["module"])
    # A problem the reader reports stops the build, unless edition.json lists it word for word in
    # source.knownProblems: someone looked at the source and found the text right all the same. A
    # listed problem that no longer occurs stops the build too, so the list cannot go stale.
    known = src.get("knownProblems", [])
    new_problems = [p for p in t.problems if p not in known]
    check(not new_problems, "the reader reported problems: " + "; ".join(new_problems[:5])
          + " (if the text is right all the same, list the exact line in source.knownProblems)")
    gone = [p for p in known if p not in t.problems]
    check(not gone, "source.knownProblems lists what the reader no longer reports: " + "; ".join(gone))
    clean = cleaner(cfg.get("clean", {}))
    report = [f"edition {ident}: {cfg['edition']}", f"source {src['module']} sha256 {digest}", ""]
    verses, supplied = supplement(ident, cfg, t.verses)
    if supplied:
        report[2:2] = [supplied]

    # -- verses, in canonical order; a verse slot the source leaves empty is left out
    books = collections.OrderedDict((b, collections.OrderedDict()) for b in texts.BOOKS)
    empty, changed = [], 0
    for (b, c, v), raw in verses.items():
        text = clean(raw)
        if not text:
            empty.append(f"{b} {c}:{v}")
            continue
        changed += text != re.sub(r"\s+", " ", raw).strip()
        books[b].setdefault(c, []).append([v, text])

    # -- titles the source keeps apart from verse 1: psalm titles, and in some sources a chapter's own
    titles = {}
    for (b, c), raw in t.titles.items():
        text = clean(raw)
        if text:
            titles[(b, c)] = text

    # -- hand corrections of typing slips: each must find its text exactly once. Verse 0 of a
    #    chapter is its title ("PSA 88:0").
    fixes = cfg.get("fixes", [])
    for fx in fixes:
        m = re.fullmatch(r"(\w{3}) (\d+):(\d+)", fx["ref"])
        check(m is not None, f"fixes: bad ref {fx['ref']!r}")
        b, c, v = m.group(1), int(m.group(2)), int(m.group(3))
        if v == 0:
            check((b, c) in titles, f"fixes: {b} {c} has no title")
            check(titles[(b, c)].count(fx["find"]) == 1,
                  f"fixes: {fx['ref']} has {titles[(b, c)].count(fx['find'])} of {fx['find']!r}, expected 1")
            titles[(b, c)] = titles[(b, c)].replace(fx["find"], fx["replace"])
            continue
        row = next((r for r in books.get(b, {}).get(c, []) if r[0] == v), None)
        check(row is not None, f"fixes: no verse {fx['ref']}")
        check(row[1].count(fx["find"]) == 1, f"fixes: {fx['ref']} has {row[1].count(fx['find'])} of {fx['find']!r}, expected 1")
        row[1] = row[1].replace(fx["find"], fx["replace"])

    title_mode = cfg.get("psalmTitles", "chapter")
    check(title_mode in ("chapter", "verse1", "drop"), "edition.json psalmTitles must be chapter, verse1 or drop")
    if title_mode == "verse1":
        for (b, c), text in titles.items():
            books[b][c][0][1] = text + " " + books[b][c][0][1]
        titles = {}
    elif title_mode == "drop":
        titles = {}

    # -- chapter titles the reader cannot find (the source marks one as a section heading, which
    #    is dropped): edition.json gives them, {"ISA 15": "Il carico di Moab."}. Never over one the
    #    reader did find.
    given = cfg.get("chapterTitles", {})
    for ref, text in given.items():
        m = re.fullmatch(r"(\w{3}) (\d+)", ref)
        check(m is not None, f"chapterTitles: bad ref {ref!r} (want \"ISA 15\")")
        b, c = m.group(1), int(m.group(2))
        check(c in books.get(b, {}), f"chapterTitles: no chapter {ref}")
        check((b, c) not in t.titles, f"chapterTitles: the source already gives {ref} a title: {t.titles.get((b, c))!r}")
        check(text and text == clean(text), f"chapterTitles: {ref}: the text is not as the cleaning rules leave it: {text!r}")
        titles[(b, c)] = text

    # -- checks on what is about to be written
    allowed_extra = set(cfg.get("clean", {}).get("allowedCharacters", ""))
    odd = collections.Counter()
    first_at = {}
    n_ch = n_v = n_words = 0
    for b, chapters in books.items():
        check(chapters, f"{b}: no text")
        check(list(chapters) == list(range(1, len(chapters) + 1)), f"{b}: chapters are {list(chapters)[:5]}..., not 1..n")
        for c, verses in chapters.items():
            nums = [v for v, _ in verses]
            check(nums and all(y > x for x, y in zip(nums, nums[1:])), f"{b} {c}: verse numbers not increasing")
            n_ch += 1
            for v, text in verses + ([[0, titles[(b, c)]]] if (b, c) in titles else []):
                check(text == text.strip() and "  " not in text, f"{b} {c}:{v}: stray spaces")
                check(all(text.split(" ")), f"{b} {c}:{v}: empty word")
                check(not re.search(r"[<>{}\\|_=]", text), f"{b} {c}:{v}: markup left in the text: {text[:80]!r}")
                check(unicodedata.is_normalized("NFC", text), f"{b} {c}:{v}: not in composed form")
                for ch in text:
                    if not (ch.isalnum() or ch in " ,.;:!?¿¡()-'’«»“”—" or ch == NNBSP or ch in allowed_extra):
                        odd[ch] += 1
                        first_at.setdefault(ch, f"{b} {c}:{v}")
                if v:
                    n_v += 1
                    n_words += len(text.split(" "))
    check(not odd, "characters the cleaning rules do not account for (strip them, or list them in clean.allowedCharacters): "
          + ", ".join(f"{ch!r} U+{ord(ch):04X} x{n} first at {first_at[ch]}" for ch, n in odd.most_common()))
    exp = cfg["expect"]
    got = {"books": len(books), "chapters": n_ch, "verses": n_v}
    check(got == exp, f"counts are {got}, edition.json expects {exp}")

    # -- index
    names = cfg["books"]
    check(list(names) == texts.BOOKS, "edition.json books must list the 66 USFM codes in canonical order")
    index = collections.OrderedDict()
    index["edition"] = cfg["edition"]
    index["source"] = src["line"]
    index["language"] = cfg["language"]
    for key in ("searchFold", "modernLetters", "ordinals"):
        if key in cfg.get("index", {}):
            index[key] = cfg["index"][key]
    # chapterEditions: chapters whose text is another translation's ({"JOB": "Ostervald",
    # "EXO 10": "Ostervald"}); the apps cite that name for them instead of the edition's.
    borrowed = cfg.get("index", {}).get("chapterEditions")
    if borrowed is not None:
        for ref, name in borrowed.items():
            m = re.fullmatch(r"(\w{3})(?: (\d+))?", ref)
            check(m is not None and m.group(1) in books, f"chapterEditions: bad ref {ref!r} (want \"JOB\" or \"EXO 10\")")
            check(m.group(2) is None or int(m.group(2)) in books[m.group(1)], f"chapterEditions: no chapter {ref}")
            check(isinstance(name, str) and name.strip() == name and name, f"chapterEditions: {ref}: empty or padded name")
        index["chapterEditions"] = borrowed
    unknown = set(cfg.get("index", {})) - {"searchFold", "modernLetters", "ordinals", "chapterEditions"}
    check(not unknown, f"edition.json index: unknown key {sorted(unknown)}")
    index["books"] = []
    seen_alias = {}
    for ordinal, b in enumerate(texts.BOOKS, 1):
        nb = names[b]
        entry = collections.OrderedDict()
        entry["id"] = b
        entry["ordinal"] = ordinal
        entry["name"] = nb["name"]
        entry["longName"] = nb.get("longName") or t.book_meta.get(b, {}).get("title") or nb["name"]
        entry["abbrev"] = nb["abbrev"]
        entry["testament"] = "OT" if ordinal <= 39 else "NT"
        entry["verseCounts"] = [len(vs) for vs in books[b].values()]
        if nb.get("aliases"):
            for a in nb["aliases"]:
                key = alias_key(a)
                check(key, f"{b}: alias {a!r} has no letters")
                check(seen_alias.setdefault(key, b) == b, f"alias {a!r} is given to both {seen_alias[key]} and {b}")
            entry["aliases"] = nb["aliases"]
        if nb.get("chapterName"):
            entry["chapterName"] = nb["chapterName"]
        index["books"].append(entry)

    # -- write
    out = bundle_dir(ident)
    os.makedirs(out, exist_ok=True)
    for f in os.listdir(out):
        if re.fullmatch(r"bible-[0-9A-Z]{3}\.json|bible-index\.json|ATTRIBUTION\.txt", f):
            os.remove(os.path.join(out, f))
    for b, chapters in books.items():
        doc = []
        for c, verses in chapters.items():
            ch = collections.OrderedDict(n=c)
            if (b, c) in titles:
                ch["t"] = titles[(b, c)]
            ch["verses"] = [{"n": v, "o": text} for v, text in verses]
            doc.append(ch)
        dump(os.path.join(out, f"bible-{b}.json"), {"id": b, "chapters": doc})
    dump(os.path.join(out, "bible-index.json"), index)
    with open(os.path.join(out, "ATTRIBUTION.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(attribution(cfg, os.path.basename(path), digest))
    # The Android app's credits also name its typefaces and libraries ("attribution.android").
    android = os.path.join(edition_dir(ident), "android", "assets", "data")
    os.makedirs(android, exist_ok=True)
    with open(os.path.join(android, "ATTRIBUTION.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(attribution(cfg, os.path.basename(path), digest, cfg["attribution"].get("android", [])))

    size = sum(os.path.getsize(os.path.join(out, f)) for f in os.listdir(out) if f.startswith("bible-"))
    report += [
        f"books {got['books']}, chapters {got['chapters']}, verses {got['verses']}, words {n_words}",
        f"verses changed by cleaning: {changed}",
        f"hand corrections applied: {len(fixes)}",
        f"psalm titles kept as chapter titles: {sum(1 for b, _ in titles if b == 'PSA')}" if title_mode == "chapter" else f"psalm titles: {title_mode}",
        f"taken out by the reader: " + ", ".join(f"{k} {n}" for k, n in sorted(t.dropped.items())),
        f"text files {size} bytes",
        "",
        f"verse slots the source leaves empty (left out; the numbers skip): {len(empty)}",
    ] + [f"  {e}" for e in empty]
    other = [(b, c) for b in texts.BOOKS for c in books[b] if (b, c) in titles and b != "PSA"]
    if other:
        # Read each one: the reader takes any text above a chapter's first verse for its title.
        report += ["", f"chapter titles outside the Psalms: {len(other)}"]
        report += [f"  {b} {c}: {titles[(b, c)]}" + ("  (given in edition.json)" if f"{b} {c}" in given else "") for b, c in other]
    if known:
        report += ["", f"reader problems accepted in source.knownProblems: {len(known)}"] + [f"  {p}" for p in known]
    with open(os.path.join(reports_dir(ident), "text.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(report) + "\n")
    print("\n".join(report[3:9]))
    return 0


def supplement(ident, cfg, source_verses):
    """edition.json "supplement": chapters whose text the download gets wrong, taken instead from a
    transcription kept in the edition folder, {"file": "1744/modern.tsv", "chapters": ["EXO 10",
    "JOB"]}. The file has one verse a line, "JOB 1:1<TAB>text", and must give exactly the verse
    numbers the download has for each listed chapter (so the numbering, the index and the narration
    slots stay as they are) and nothing else. Its text goes through the same cleaning as the
    download's. Returns the verses with those chapters replaced, and a report line."""
    sup = cfg.get("supplement")
    if not sup:
        return source_verses, None
    path = os.path.join(edition_dir(ident), sup["file"])
    check(os.path.exists(path), f"supplement: missing {os.path.relpath(path, ROOT)}")
    wanted = set()
    for ref in sup["chapters"]:
        m = re.fullmatch(r"(\w{3})(?: (\d+))?", ref)
        check(m is not None, f"supplement.chapters: bad ref {ref!r} (want \"JOB\" or \"EXO 10\")")
        b, c = m.group(1), m.group(2)
        chapters = {cc for (bb, cc, _) in source_verses if bb == b}
        check(chapters, f"supplement.chapters: the source has no book {b}")
        if c is None:
            wanted |= {(b, cc) for cc in chapters}
        else:
            check(int(c) in chapters, f"supplement.chapters: the source has no chapter {ref}")
            wanted.add((b, int(c)))
    given = {}
    with open(path, encoding="utf-8") as fh:
        for n, line in enumerate(fh, 1):
            line = line.rstrip("\n")
            if not line:
                continue
            m = re.fullmatch(r"(\w{3}) (\d+):(\d+)\t(.+)", line)
            check(m is not None, f"{sup['file']} line {n}: want \"BOOK C:V<TAB>text\"")
            key = (m.group(1), int(m.group(2)), int(m.group(3)))
            check(key[:2] in wanted, f"{sup['file']} line {n}: {key[0]} {key[1]} is not in supplement.chapters")
            check(key not in given, f"{sup['file']} line {n}: {key[0]} {key[1]}:{key[2]} given twice")
            given[key] = m.group(4)
    for b, c in sorted(wanted):
        have = sorted(v for (bb, cc, v) in source_verses if (bb, cc) == (b, c))
        got = sorted(v for (bb, cc, v) in given if (bb, cc) == (b, c))
        check(have == got, f"supplement: {b} {c} has {len(got)} verses {got[:2]}..{got[-2:]}, the source {len(have)}")
    out = collections.OrderedDict()
    for key, raw in source_verses.items():
        out[key] = given[key] if key[:2] in wanted else raw
    return out, f"supplement {sup['file']} sha256 {sha256(path)}: {len(wanted)} chapters, {len(given)} verses"


def alias_key(s):
    """As the apps fold a typed book name: lower case, accents off, letters and digits only."""
    s = unicodedata.normalize("NFD", s.lower())
    return "".join(ch for ch in s if ch.isalnum())


def attribution(cfg, file_name, digest, more=()):
    """ATTRIBUTION.txt in the form the About screen parses: a title line, then sections that each
    begin with a line in capitals; one paragraph per line, a blank line between paragraphs."""
    att = cfg["attribution"]
    lines = [cfg["edition"], ""]
    for section in list(att["sections"]) + list(more):
        check(section["heading"] == section["heading"].upper(), f"attribution heading {section['heading']!r} must be in capitals")
        lines.append(section["heading"])
        for p in section["paragraphs"]:
            p = p.replace("{file}", file_name).replace("{sha256}", digest).replace("{voice}", cfg["voice"]["voice"])
            check("{" not in p, f"attribution: unknown placeholder in {p[:60]!r}")
            lines.append(p)
            lines.append("")
    return "\n".join(lines).rstrip("\n") + "\n"


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python3 -I tools/edition_text.py <edition id>")
    try:
        sys.exit(build(sys.argv[1]))
    except (EditionError, AssertionError, ValueError, KeyError) as exc:
        print(f"edition_text: FAILED: {exc!r}" if isinstance(exc, KeyError) else f"edition_text: FAILED: {exc}", file=sys.stderr)
        sys.exit(1)
