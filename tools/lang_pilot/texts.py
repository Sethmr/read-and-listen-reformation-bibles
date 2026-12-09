"""Readers for the language-pilot candidate texts (eBible USFM zips and CrossWire SWORD zText zips).

Everything is read straight out of the downloaded archive in memory; nothing is unpacked and
nothing from the archive is executed. Callers run with `python3 -I`.

read(ident) returns a Text:
  verses    {(book, chapter, verse): plain text}, in reading order, markup removed
  raw       the same keys with the source markup left in
  titles    {(book, chapter): text} for what the source prints above verse 1 and outside it: psalm
            superscriptions, and a chapter's own title where the source has one (USFM sources)
  markup    Counter of every marker / element seen
  dropped   Counter of what was taken out of the verse text (footnotes, cross-references, headings)
  slots     SWORD only: {book: [verse slots per chapter]} from the module's versification
  front     the source's own statements about what edition it is
  book_meta {book: {"title": the book's printed title, "h"/"toc1"/"toc2"/"toc3": USFM names}} where given
  problems  anything the reader did not expect
"""
import collections
import html
import os
import re
import struct
import sys
import zipfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
RAW = os.path.join(ROOT, "data", "raw", "lang-pilot")
sys.path.insert(0, os.path.join(ROOT, "tools"))  # -I drops the script directory from the path
sys.dont_write_bytecode = True

from kjv_versification import KJV_VERSE_COUNTS  # noqa: E402

BOOKS = list(KJV_VERSE_COUNTS)
OSIS = ("Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh Esth Job Ps Prov Eccl Song "
        "Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah Mic Nah Hab Zeph Hag Zech Mal Matt Mark Luke John Acts Rom "
        "1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess 1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev").split()

EBIBLE = {"ita1885": "it", "fra_fob": "fr", "spaRV1909": "es", "enggnv": "en", "eng-kjv": "en"}
SWORD = {"ItaDio": "it", "FreBDM1744": "fr", "FreGeneve1669": "fr", "SpaRV1865": "es"}
# The two English references are the zips the English app is built from; read, never changed.
ENGLISH = {"enggnv": os.path.join(ROOT, "data", "raw", "ebible", "enggnv_usfm.zip"),
           "eng-kjv": os.path.join(ROOT, "data", "raw", "ebible-kjv", "eng-kjv_usfm.zip")}


class Text:
    def __init__(self, ident, lang, kind):
        self.id, self.lang, self.kind = ident, lang, kind
        self.verses, self.raw, self.titles = {}, {}, {}
        self.markup, self.dropped = collections.Counter(), collections.Counter()
        self.slots, self.front, self.problems = None, [], []
        self.bridges = []  # verse numbers given as a range in the source
        self.book_meta = {}  # names and titles the source itself gives each book

    def chapter_counts(self):
        """{book: {chapter: [verse numbers present, non-empty]}}"""
        out = collections.OrderedDict()
        for (b, c, v), t in self.verses.items():
            if t:
                out.setdefault(b, collections.OrderedDict()).setdefault(c, []).append(v)
        return out


def squash(s):
    return re.sub(r"\s+", " ", s).strip()


# ------------------------------------------------------------------ eBible USFM

PARA_TEXT = {"p", "m", "q1", "q2", "q3", "b", "pi", "mi", "nb", "li1", "pc"}      # their text belongs to the verse
PARA_HEAD = {"id", "h", "toc1", "toc2", "toc3", "mt1", "mt2", "mt3", "s1", "s2", "r", "cl", "ms1", "sp", "ide", "rem"}
CHAR = {"add", "qs", "nd", "wj", "bk", "it", "sc", "em", "tl", "qt", "k", "pn"}
MARK = re.compile(r"\\(\+?)([a-z]+\d?)(\*?)")


def read_ebible(ident):
    t = Text(ident, EBIBLE[ident], "usfm")
    path = ENGLISH.get(ident) or os.path.join(RAW, ident, f"{ident}_usfm.zip")
    with zipfile.ZipFile(path) as z:
        names = sorted(n for n in z.namelist() if n.endswith(".usfm"))
        t.front.append("files in archive: " + ", ".join(n for n in z.namelist() if not re.match(r"\d\d-[A-Z0-9]{3}", n)))
        for n in names:
            m = re.match(r"\d\d-([A-Z0-9]{3})", n)
            if not m or m.group(1) not in KJV_VERSE_COUNTS:
                t.front.append(f"extra file {n}: " + squash(z.read(n).decode("utf-8-sig", "replace"))[:600])
                continue
            _usfm_book(t, m.group(1), z.read(n).decode("utf-8-sig", "replace"), n)
    return t


def _usfm_book(t, book, src, fname):
    meta = {}
    for tag in ("h", "toc1", "toc2", "toc3", "mt1"):
        m = re.search(r"^\\%s[ \t]+(.+)$" % tag, src, flags=re.M)
        if m and squash(m.group(1)):
            meta["title" if tag == "mt1" else tag] = squash(m.group(1))
    t.book_meta[book] = meta
    for mk in MARK.finditer(src):
        t.markup[mk.group(1) + mk.group(2) + mk.group(3)] += 1
    # Notes first: they nest other markers and none of their text is Scripture.
    def note(kind):
        def sub(m):
            t.dropped[kind] += 1
            return ""
        return sub
    body = re.sub(r"\\x\s.*?\\x\*", note("cross-reference"), src, flags=re.S)
    body = re.sub(r"\\f\s.*?\\f\*", note("footnote"), body, flags=re.S)
    # Word-level attributes (Strong's numbers): keep the word.
    n_w = len(re.findall(r"\\\+?w\s", body))
    body = re.sub(r"\\\+?w\s+([^|\\]*)\|[^\\]*\\\+?w\*", r"\1", body)
    body = re.sub(r"\\\+?w\s+([^|\\]*)\\\+?w\*", r"\1", body)
    if n_w:
        t.dropped["Strong's number tags (word kept)"] += n_w
    chap = verse = None
    target = None  # "verse", "head", "title", "limbo"
    pos = 0
    pending_title = []
    title_from = "d"       # what opened the title being gathered: "d" (a psalm's \d line) or "p" (a paragraph)
    title_kind = "psalm title kept apart"
    # A paragraph that follows a section heading placed after a chapter's last verse so far. Whose it
    # is shows only at the next marker: a \v means it was the end of the verse before the heading;
    # a \c means the source printed the next chapter's title above its chapter number (Diodati's
    # "Il carico di Egitto." before \c 19).
    limbo = []
    after_heading = False

    def put(text):
        nonlocal pending_title, title_kind
        if not text.strip():
            return
        if target == "verse" and verse is not None:
            key = (book, chap, verse)
            t.verses[key] = t.verses.get(key, "") + text
        elif target == "title":
            if not pending_title:
                title_kind = "psalm title kept apart" if title_from == "d" else "chapter title kept apart"
            pending_title.append(text)
        elif target == "limbo":
            limbo.append(text)
        elif target == "head":
            pass
        else:
            t.problems.append(f"{book} {chap}: text outside any verse: {squash(text)[:60]!r}")

    def flush_title():
        nonlocal pending_title
        if pending_title:
            t.titles[(book, chap)] = squash(" ".join(pending_title))
            t.dropped[title_kind] += 1
            pending_title = []

    def settle_limbo(next_chapter=None):
        nonlocal limbo
        held, limbo = limbo, []
        if not held:
            return
        if next_chapter is None:
            key = (book, chap, verse)
            t.verses[key] = t.verses.get(key, "") + "".join(held)
        else:
            t.titles[(book, next_chapter)] = squash(" ".join(held))
            t.dropped["chapter title kept apart"] += 1

    for mk in MARK.finditer(body):
        put(body[pos:mk.start()])
        pos = mk.end()
        plus, name, star = mk.groups()
        if star or plus or name in CHAR:
            if name not in CHAR and name not in ("w",):
                t.problems.append(f"{fname}: unknown character marker \\{name}")
            continue  # character style: the text stays where it was going
        if name in ("c", "v"):
            flush_title()
        if name == "c":
            m = re.match(r"\s*(\d+)", body[pos:])
            settle_limbo(next_chapter=int(m.group(1)))
            chap, verse, target, after_heading = int(m.group(1)), None, "head", False
            pos += m.end()
        elif name == "v":
            settle_limbo()
            after_heading = False
            m = re.match(r"\s*(\d+)(?:[-,](\d+))?\s?", body[pos:])
            verse, target = int(m.group(1)), "verse"
            if m.group(2):
                t.bridges.append((book, chap, m.group(0).strip()))
            pos += m.end()
            t.verses.setdefault((book, chap, verse), "")
        elif name == "d":
            target, title_from = "title", "d"
        elif name in PARA_HEAD:
            if name == "id":
                t.front.append(f"\\id line: {squash(body[pos:pos + 200].splitlines()[0])}")
            if name in ("s1", "s2", "r", "ms1"):
                t.dropped["section heading" if name != "r" else "parallel-passage line"] += 1
                if name != "r" and verse is not None:
                    after_heading = True
            target = "head"
        elif name in PARA_TEXT:
            if chap is not None and verse is None:
                # A paragraph between \c and the chapter's first \v: any text in it is printed above
                # verse 1, like a psalm's title (Diodati's "Il carico di Damasco" over Isaiah 17).
                if target != "title":
                    target, title_from = "title", "p"
            elif after_heading:
                flush_title()
                target = "limbo"
            else:
                flush_title()
                # Before the first \c there is nowhere to put text; put() reports any.
                target = "verse" if verse is not None else None
        else:
            t.problems.append(f"{fname}: unknown marker \\{name}")
    put(body[pos:])
    settle_limbo()
    flush_title()
    for key in [k for k in t.verses if k[0] == book]:
        t.raw[key] = t.verses[key]
        t.verses[key] = squash(t.verses[key])


# ------------------------------------------------------------------ CrossWire SWORD zText

def calvin_counts():
    """Verse slots per chapter in SWORD's "Calvin" versification (French Geneva-family Bibles)."""
    src = open(os.path.join(RAW, "sword-canon", "canon_calvin.h"), encoding="utf-8", errors="replace").read()
    src = re.sub(r"/\*.*?\*/", "", src, flags=re.S)
    src = re.sub(r"//[^\n]*", "", src)
    nums = [int(x) for x in re.findall(r"\d+", re.search(r"vm_calvin\[\]\s*=\s*\{(.*?)\};", src, flags=re.S).group(1))]
    out, i = {}, 0
    for b in BOOKS:
        n = len(KJV_VERSE_COUNTS[b])
        out[b] = nums[i:i + n]
        i += n
    if i != len(nums):
        raise ValueError(f"canon_calvin.h: {len(nums)} chapter entries, expected {i}")
    return out


def read_sword(ident):
    t = Text(ident, SWORD[ident], "sword")
    with zipfile.ZipFile(os.path.join(RAW, ident, f"{ident}.zip")) as z:
        files = {os.path.basename(n): z.read(n) for n in z.namelist()}
    conf = files[f"{ident.lower()}.conf"].decode("utf-8", "replace")
    for key in ("Description", "Description_en", "About", "About_en", "TextSource", "Version", "SwordVersionDate",
                "DistributionLicense", "Versification"):
        m = re.search(rf"^{key}=(.*)$", conf, flags=re.M)
        if m:
            t.front.append(f"conf {key}: {m.group(1).strip()}")
    v11n = re.search(r"^Versification=(\w+)", conf, flags=re.M)
    v11n = v11n.group(1) if v11n else "KJV"
    counts = {"KJV": KJV_VERSE_COUNTS, "Calvin": None}[v11n]
    if counts is None:
        counts = calvin_counts()
    t.slots = {b: list(counts[b]) for b in BOOKS}
    for testament, books in (("ot", BOOKS[:39]), ("nt", BOOKS[39:])):
        bzs, bzv, bzz = (files[f"{testament}.{e}"] for e in ("bzs", "bzv", "bzz"))
        blocks = []
        for i in range(0, len(bzs), 12):
            off, csize, usize = struct.unpack("<III", bzs[i:i + 12])
            data = zlib.decompress(bzz[off:off + csize])
            if len(data) != usize:
                t.problems.append(f"{testament}: block {len(blocks)} size mismatch")
            blocks.append(data)
        entries = []
        for i in range(0, len(bzv), 10):
            blk, off, size = struct.unpack("<IIH", bzv[i:i + 10])
            entries.append(blocks[blk][off:off + size].decode("utf-8", "replace") if size else "")
        expect = 2 + sum(1 + len(counts[b]) + sum(counts[b]) for b in books)
        if len(entries) != expect:
            t.problems.append(f"{testament}: index has {len(entries)} entries, the {v11n} walk expects {expect}")
            continue
        for i in (0, 1):
            if _plain(t, entries[i], count=False):
                t.front.append(f"{testament} module heading: {_plain(t, entries[i], count=False)[:300]}")
        idx = 2
        for b in books:
            osis = OSIS[BOOKS.index(b)]
            head = entries[idx]
            idx += 1
            titles = [html.unescape(re.sub(r"<[^>]+>", " ", x)) for x in re.findall(r"<title[^>]*>(.*?)</title>", head, flags=re.S)]
            if titles:
                t.book_meta[b] = {"title": squash(" ".join(titles))}
            if titles and b in ("GEN", "MAT", "JHN", "PSA"):
                t.front.append(f"{b} book title: {squash(' '.join(titles))[:200]}")
            for c, n in enumerate(counts[b], 1):
                ch = entries[idx]
                idx += 1
                for tag in re.findall(r"<(/?\w+)", head if c == 1 else ""):
                    t.markup[tag] += 1
                for tag in re.findall(r"<(/?\w+)", ch):
                    t.markup[tag] += 1
                m = re.search(r'<chapter[^>]*osisID="([^"]+)"', ch)
                if m and m.group(1) != f"{osis}.{c}":
                    t.problems.append(f"walk out of step: slot for {b} {c} holds chapter {m.group(1)}")
                if _plain(t, ch, count=False):
                    t.dropped["text in a chapter-heading slot"] += 1
                for v in range(1, n + 1):
                    raw = entries[idx]
                    idx += 1
                    t.raw[(b, c, v)] = raw
                    t.verses[(b, c, v)] = _plain(t, raw, where=(b, c))
    return t


def _plain(t, raw, count=True, where=None):
    if count:
        for tag in re.findall(r"<(/?\w+)", raw):
            t.markup[tag] += 1

    def note(m):
        if count:
            t.dropped["cross-reference" if "crossReference" in m.group(1) else "footnote"] += 1
        return ""

    def title(m):
        attrs, inner = m.group(1), m.group(2)
        canonical = 'canonical="true"' in attrs or 'type="psalm"' in attrs
        if count:
            t.dropped["psalm title kept apart" if canonical else "section heading"] += 1
            if canonical and where:
                t.titles[where] = squash(html.unescape(re.sub(r"<[^>]+>", " ", inner)))
        return " "

    s = re.sub(r"<note([^>]*)>.*?</note>", note, raw, flags=re.S)
    s = re.sub(r"<title([^>]*)>(.*?)</title>", title, s, flags=re.S)
    s = re.sub(r"<[^>]+>", "", s)
    return squash(html.unescape(s))


def read(ident):
    return read_sword(ident) if ident in SWORD else read_ebible(ident)
