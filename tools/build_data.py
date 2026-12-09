"""Build Geneva/Resources/ from data/raw/ (see docs/DATA_FORMAT.md).

Run from the repo root:  python3 -I tools/build_data.py
Deterministic; exits non-zero when an invariant breaks. Reports go to tools/reports/.
"""

import collections
import hashlib
import html
import json
import os
import re
import struct
import sys
import zlib

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS)  # -I drops the script directory from the path.
sys.dont_write_bytecode = True  # keep tools/ free of __pycache__

from kjv_versification import KJV_VERSE_COUNTS  # noqa: E402
from modern_letters import ModernLetters, check_verse, loose  # noqa: E402

ROOT = os.path.dirname(TOOLS)
USFM_DIR = os.path.join(ROOT, "data/raw/ebible/usfm")
SWORD_DIR = os.path.join(ROOT, "data/raw/crosswire/sword/modules/comments/zcom/geneva")
SWORD_CONF = os.path.join(ROOT, "data/raw/crosswire/sword/mods.d")
OUT = os.path.join(ROOT, "Geneva/Resources")
REPORTS = os.path.join(TOOLS, "reports")
DICT_WORDS = "/usr/share/dict/words"

TEXT_ZIP_SHA = "6ed7356ea8bee3c042e168c8a1650aefed08f1bf24f158794506608b27715ebe"
NOTES_ZIP_SHA = "188d4806f837444e16dc7fb53341bb654d89f67e740a32e31c864ddbf1175e7f"

EXPECT_BOOKS, EXPECT_CHAPTERS, EXPECT_VERSES = 66, 1189, 31090
EXPECT_ENTRIES = {"ot": 24115, "nt": 8246}

# Alignment thresholds (similarity = share of the lemma's content words found in the verse).
MATCH_SIM = 0.25  # counted as a content match in the per-book rate
DROP_SIM = 0.15  # below this, a note is dropped if a nearby verse is a clearly better match
DROP_BETTER = 0.5
DP_WINDOW = 15  # max drift (in verses) between KJV and Geneva numbering inside one book
STEP_PENALTY = 0.6  # cost of mapping two KJV verses to one Geneva verse, or skipping one
LABEL_BONUS = 0.05  # small pull toward the same chapter:verse label

STOP = set(
    "the and of to a in that he i it his is be for unto shall with them they not all thou him was which "
    "but my me you ye your their will from are as by upon this have so when then there were out on an or "
    "at even her we us thee thy also hath had who what into one no she its our nor if do did let any these "
    "those than o lo now yet before after".split()
)


class BuildError(Exception):
    pass


def check(cond, msg):
    if not cond:
        raise BuildError(msg)


# ---------------------------------------------------------------- text (USFM)

def read_usfm():
    files = sorted(f for f in os.listdir(USFM_DIR) if f.endswith(".usfm"))
    check(len(files) == EXPECT_BOOKS, f"expected {EXPECT_BOOKS} USFM files, found {len(files)}")
    books = []
    for fname in files:
        with open(os.path.join(USFM_DIR, fname), encoding="utf-8-sig") as fh:
            text = fh.read()
        meta, chapters, chap = {}, [], None
        for line in text.splitlines():
            line = line.strip()
            if not line:
                continue
            m = re.match(r"\\(\w+)\s?(.*)$", line)
            check(m is not None, f"{fname}: line without a marker: {line[:60]!r}")
            tag, rest = m.group(1), m.group(2).strip()
            if tag in ("id", "h", "toc1", "toc2", "toc3", "mt1"):
                meta[tag] = rest.split()[0] if tag == "id" else rest
            elif tag == "c":
                chap = {"n": int(rest), "verses": []}
                chapters.append(chap)
            elif tag == "p":
                check(rest == "", f"{fname}: text after \\p")
            elif tag == "v":
                vm = re.match(r"(\d+)\s+(.*)$", rest)
                check(vm is not None and chap is not None, f"{fname}: bad verse line {line[:60]!r}")
                o = re.sub(r"\s+", " ", vm.group(2)).strip()
                check(o != "", f"{fname}: empty verse {chap['n']}:{vm.group(1)}")
                chap["verses"].append({"n": int(vm.group(1)), "o": o})
            else:
                raise BuildError(f"{fname}: unexpected marker \\{tag}")
        for key in ("id", "h", "toc1", "toc3"):
            check(key in meta, f"{fname}: missing \\{key}")
        for i, ch in enumerate(chapters, 1):
            check(ch["n"] == i, f"{meta['id']}: chapter {ch['n']} out of order")
            nums = [v["n"] for v in ch["verses"]]
            check(nums and all(b > a for a, b in zip(nums, nums[1:])), f"{meta['id']} {i}: verse numbers not increasing")
        books.append({"id": meta["id"], "name": meta["h"], "longName": meta["toc1"], "abbrev": meta["toc3"], "chapters": chapters})
    ids = [b["id"] for b in books]
    check(ids == list(KJV_VERSE_COUNTS), "USFM book order differs from the canonical 66-book order")
    n_ch = sum(len(b["chapters"]) for b in books)
    n_v = sum(len(c["verses"]) for b in books for c in b["chapters"])
    check(n_ch == EXPECT_CHAPTERS, f"expected {EXPECT_CHAPTERS} chapters, found {n_ch}")
    check(n_v == EXPECT_VERSES, f"expected {EXPECT_VERSES} verses, found {n_v}")
    return books


# ---------------------------------------------------------------- notes (SWORD zCom)

def read_sword(testament):
    def rd(ext):
        with open(os.path.join(SWORD_DIR, f"{testament}.{ext}"), "rb") as fh:
            return fh.read()

    bzs, bzv, bzz = rd("bzs"), rd("bzv"), rd("bzz")
    check(len(bzs) % 12 == 0 and len(bzv) % 10 == 0, f"{testament}: index sizes not whole records")
    blocks = []
    for i in range(0, len(bzs), 12):
        off, csize, usize = struct.unpack("<III", bzs[i:i + 12])
        data = zlib.decompress(bzz[off:off + csize])
        check(len(data) == usize, f"{testament}: block {len(blocks)} size mismatch")
        blocks.append(data)
    entries = []
    for i in range(0, len(bzv), 10):
        blk, off, size = struct.unpack("<IIH", bzv[i:i + 10])
        if size == 0:
            entries.append((None, ""))
            continue
        check(blk < len(blocks) and off + size <= len(blocks[blk]), f"{testament}: entry {len(entries)} out of range")
        raw = blocks[blk][off:off + size].rstrip(b"\x00")
        entries.append(((blk, off, size), raw.decode("utf-8")))
    check(len(entries) == EXPECT_ENTRIES[testament], f"{testament}: {len(entries)} index entries, expected {EXPECT_ENTRIES[testament]}")
    return entries


def walk_notes():
    """Map each index entry to its KJV (book, chapter, verse); collect the heading slots too."""
    ids = list(KJV_VERSE_COUNTS)
    verse_entries = []  # (book, c, v, ptr, raw)
    heading_entries = []  # (where, ptr, raw)
    for testament, books in (("ot", ids[:39]), ("nt", ids[39:])):
        entries = read_sword(testament)
        for i in (0, 1):
            if entries[i][1]:
                heading_entries.append((f"{testament} heading {i}", entries[i][0], entries[i][1]))
        idx = 2
        for b in books:
            if entries[idx][1]:
                heading_entries.append((f"{b} book heading", entries[idx][0], entries[idx][1]))
            idx += 1
            for c, n in enumerate(KJV_VERSE_COUNTS[b], 1):
                if entries[idx][1]:
                    heading_entries.append((f"{b} {c} chapter heading", entries[idx][0], entries[idx][1]))
                idx += 1
                for v in range(1, n + 1):
                    ptr, raw = entries[idx]
                    verse_entries.append((b, c, v, ptr, raw))
                    idx += 1
        check(idx == len(entries), f"{testament}: KJV walk ended at {idx}, index has {len(entries)}")
    return verse_entries, heading_entries


_KEY = r"[a-z]|\d{1,2}"


def plain(s):
    s = s.replace("<br />", " ")
    s = re.sub(r"<[^>]*>", "", s)
    s = html.unescape(s)
    if "}" in s and "{" not in s:
        s = s.replace("}", ")")  # the module's own typo for ")" (Rev 13:11 note 16)
    return re.sub(r"\s+", " ", s).strip()


def parse_entry(raw, problems, where):
    """Split one module entry into lemma, argument and the keyed notes."""
    br = raw.find("<br />")
    if br >= 0 and not raw[br + 6:].lstrip().startswith("<b>"):
        lemma, rest = raw[:br], raw[br + 6:]
    else:
        # A few entries lack the <br />: the lemma ends where the first note key starts,
        # after the last {marker}.
        last = max((m.end() for m in re.finditer(r"\{[^}]*\}", raw)), default=0)
        m = re.compile(r"(?:^|\s)\((" + _KEY + r")\)\s").search(raw, last)
        if m is None:
            problems.append((where, "no <br /> and no note key; whole entry kept as lemma, no notes"))
            return raw, None, []
        lemma, rest = raw[:m.start()], raw[m.start():]
    # A key missing its closing parenthesis: "(a To know whether ...".
    rest = re.sub(r"^(\s*)\((" + _KEY + r") (?=[A-Z])", r"\1(\2) ", rest)
    # Some notes print their key as {x} instead of (x).
    rest = re.sub(r"(^|\s|>)\{(" + _KEY + r")\}", r"\1(\2)", rest)
    # Keep "(l)" inside <b> cross-reference text from being read as a note key.
    rest = re.sub(r"<b>.*?</b>", lambda m: m.group(0).replace("(", "\x01"), rest, flags=re.S)
    parts = re.split(r"(?:^|(?<=\s)|(?<=>))\((" + _KEY + r")\)(?=[\s<]|$)", rest)
    lead = plain(parts[0].replace("\x01", "("))
    argument = None
    if lead:
        am = re.match(r"The Argument\s*[-\u2013\u2014:]?\s*(.*)$", lead, re.S)
        if am:
            argument = am.group(1).strip()
        elif where.endswith(" 1:1"):
            # Hebrews and Revelation open with an introduction that lacks the heading.
            argument = lead
            problems.append((where, f"untitled introduction taken as the book argument: {lead[:60]!r}"))
        else:
            problems.append((where, f"text before the first note key dropped: {lead[:80]!r}"))
    notes = []
    # A marker printed as (x) inside the lemma instead of {x}.
    lemma_keys = set(re.findall(r"\{(" + _KEY + r")\}", lemma))
    for i in range(1, len(parts), 2):
        k = parts[i]
        if k not in lemma_keys and re.search(r"\(" + k + r"\)", lemma):
            lemma = re.sub(r"\(" + k + r"\)", "{" + k + "}", lemma, count=1)
            lemma_keys.add(k)
    for i in range(1, len(parts), 2):
        text = plain(parts[i + 1].replace("\x01", "("))
        if not text:
            problems.append((where, f"note ({parts[i]}) has no text; dropped"))
            continue
        notes.append({"k": parts[i], "text": text})
    return lemma, argument, notes


def lemma_words(lemma):
    """Lemma as a word list, and for each note key the index of the word its marker precedes."""
    s = re.sub(r"<[^>]*>", " ", lemma)
    s = re.sub(r"\{(" + _KEY + r")\}", lambda m: f" \x00{m.group(1)}\x00 ", s)
    s = re.sub(r"\{[^}]*\}", " ", s)  # KJV margin readings such as {teach: Heb. whet}
    words, markers = [], []
    for tok in s.split():
        if tok.startswith("\x00") and tok.endswith("\x00"):
            markers.append((tok.strip("\x00"), len(words)))
        else:
            words.append(tok)
    return words, markers


# ---------------------------------------------------------------- similarity and alignment

def skel(word):
    """Consonant skeleton: forgives 1599 spelling (vowels, doubling, u/v, i/j, y)."""
    w = re.sub(r"[^a-z]", "", word.lower())
    if not w:
        return ""
    w = w.replace("v", "u").replace("j", "i").replace("y", "i")
    s = w[0] + re.sub(r"[aeiou]", "", w[1:])
    return re.sub(r"(.)\1+", r"\1", s)


def content_tokens(text):
    out = set()
    for w in re.findall(r"[A-Za-z]+", text):
        lw = w.lower().replace("v", "u").replace("j", "i")
        if lw in STOP or w.lower() in STOP or len(w) < 2:
            continue
        out.add(skel(w)[:5])
    return out


def sim(a, b):
    return len(a & b) / len(a) if a else 0.0


def align_book(bid, gen_verses, kjv_items):
    """Monotone alignment of KJV-keyed entries onto Geneva verses by content (dynamic programming).

    gen_verses: [(c, v, token_set)] in order. kjv_items: [(c, v, token_set or None)] in order.
    Returns for each KJV item the index into gen_verses.
    """
    n, m = len(kjv_items), len(gen_verses)
    label_at = {(c, v): j for j, (c, v, _) in enumerate(gen_verses)}

    def score(i, j):
        c, v, toks = kjv_items[i]
        s = sim(toks, gen_verses[j][2]) if toks else 0.0
        if label_at.get((c, v)) == j:
            s += LABEL_BONUS
        return s

    prev = {}
    for d in range(-DP_WINDOW, DP_WINDOW + 1):
        if 0 <= d < m:
            prev[d] = score(0, d)
    back = [{}]
    for i in range(1, n):
        cur, bk = {}, {}
        for d in range(-DP_WINDOW, DP_WINDOW + 1):
            j = i + d
            if not 0 <= j < m:
                continue
            best = None
            # same drift = next verse; d+1 = same Geneva verse again; d-1 = skip a Geneva verse.
            for pd, pen in ((d, 0.0), (d + 1, STEP_PENALTY), (d - 1, STEP_PENALTY)):
                if pd in prev and (best is None or prev[pd] - pen > best[0]):
                    best = (prev[pd] - pen, pd)
            if best is None:
                continue
            cur[d] = best[0] + score(i, j)
            bk[d] = best[1]
        check(cur, f"{bid}: alignment ran out of the drift window at KJV item {i}")
        prev = cur
        back.append(bk)
    # End must land on the last Geneva verse so the whole chapter range is used.
    d = (m - 1) - (n - 1)
    check(d in prev, f"{bid}: alignment cannot end on the last verse")
    path = [0] * n
    for i in range(n - 1, -1, -1):
        path[i] = i + d
        if i:
            d = back[i][d]
    check(all(b >= a for a, b in zip(path, path[1:])), f"{bid}: alignment not monotone")
    return path


# ---------------------------------------------------------------- anchors

def word_key(w):
    return re.sub(r"[^a-z]", "", w.lower())


def same_word(lemma_word, gen_word):
    a, b = word_key(lemma_word), word_key(gen_word)
    if not a or not b:
        return False
    if a == b:
        return True
    a2 = a.replace("v", "u").replace("j", "i").replace("y", "i")
    b2 = b.replace("v", "u").replace("j", "i").replace("y", "i")
    if a2 == b2:
        return True
    la, lb = loose(a2), loose(b2)
    if la == lb:
        return True
    # Inflection differences (anoynt / anointest), only for longer words.
    short, long_ = sorted((la, lb), key=len)
    if len(short) >= 5 and long_.startswith(short) and len(long_) - len(short) <= 3:
        return True
    sa, sb = skel(a), skel(b)
    # Skeletons only count when they carry enough letters to be specific, and the first
    # letters agree.
    return len(sa) >= 3 and sa == sb


def anchor_and_w(words, start, gen_words):
    """Anchor phrase from the lemma at `start`, and the Geneva word index it hangs on."""
    if start >= len(words):
        return None, None
    phrase = []
    for k in range(start, min(start + 4, len(words))):
        clean = words[k].strip("[](),.;:?!'\"")
        phrase.append(clean)
        if word_key(clean) not in STOP or re.search(r"[,.;:?!)]\]?$", words[k]):
            break
    anchor = " ".join(p for p in phrase if p) or None
    # Pick the word in the phrase to search for: the first content word, else the first word.
    target_k = next((k for k, p in enumerate(phrase) if word_key(p) and word_key(p) not in STOP), 0)
    target = phrase[target_k] if phrase else ""
    if not word_key(target):
        return anchor, None
    cands = [j for j, g in enumerate(gen_words) if same_word(target, g)]
    if not cands:
        return anchor, None
    li = start + target_k
    target_is_stop = word_key(target) in STOP
    if len(cands) > 1 or target_is_stop:
        def ctx(j):
            s = 0
            for off in (1, 2):
                if li - off >= 0 and j - off >= 0 and same_word(words[li - off], gen_words[j - off]):
                    s += 1
                if li + off < len(words) and j + off < len(gen_words) and same_word(words[li + off], gen_words[j + off]):
                    s += 1
            return s
        # A function word, or a word found more than once, needs a neighbouring word to agree.
        scored = sorted(((ctx(j), j) for j in cands), reverse=True)
        if scored[0][0] == 0 or (len(scored) > 1 and scored[0][0] == scored[1][0]):
            return anchor, None
        j = scored[0][1]
    else:
        j = cands[0]
    # Move back over the leading function words of the phrase while they also match.
    for k in range(target_k - 1, -1, -1):
        if j - 1 >= 0 and same_word(phrase[k], gen_words[j - 1]):
            j -= 1
        else:
            break
    return anchor, j


SPLIT_NEIGHBOUR = 0.6  # the lemma segment must match the neighbouring Geneva verse this well
SPLIT_OWN = 0.25  # and the verse it was placed on no better than this
SPLIT_SLACK = 8  # how many words past the segment length the facing end of the neighbour may run
SPLIT_HEAD = 4  # a lone last word must be found within this many words of the next verse's start
SPLIT_STOP = set("the and of to a in that he i it his is be for unto shall with them they not all thou him was "
                 "which but my me ye their from as by upon this so when then were hath have these those there shalt thee thy "
                 "are our your you also".split())


def split_token_list(text):
    """Finer than content_tokens (which folds died and dead together): first letter plus up
    to four consonants, words of three letters or more. In reading order."""
    out = []
    for w in re.findall(r"[a-z]+", text.lower().replace("v", "u").replace("j", "i")):
        if w in SPLIT_STOP or len(w) < 3:
            continue
        w = re.sub(r"(.)\1+", r"\1", w.replace("y", "i"))
        out.append(w[0] + re.sub(r"[aeiou]", "", w[1:])[:4])
    return out


def split_tokens(text):
    return set(split_token_list(text))


def split_target(words, p, anchor, matched, i, order, verse_text):
    """Where one KJV verse is split across two Geneva verses (Jer 4:3-4, 2 Co 5:14-15,
    Eph 3:17-18, Heb 1:1-2, Rev 12:18 / 13:1), a note whose marker sits in the part printed in
    the neighbouring Geneva verse belongs there. Called only for a note that found no word in
    its own verse. Returns the neighbour's (chapter, verse) or None.

    Evidence required (an audit found that looser tests mostly moved notes whose anchor word
    merely recurs nearby): the lemma on that side of the marker (at least two content words)
    matches the facing end of the neighbour (its last words for the verse before, its first
    words for the verse after) and barely the own verse; no content word of the anchor is in
    the own verse; the anchor is found in the neighbour; and the note does not move past a
    note that matched its own verse. A marker on the lemma's last content word has no second
    word to weigh and goes to tail_word_target instead."""
    own = split_tokens(verse_text[order[i]])
    anchor_toks = split_tokens(anchor or "")
    if not anchor_toks or anchor_toks & own:
        return None
    n_anchor = len((anchor or "").split())
    sides = []
    if i > 0 and not any(q < p for q in matched):
        seg = words[:p + n_anchor]
        extra = 0
        while len(split_tokens(" ".join(seg))) < 2 and extra < 3 and p + n_anchor + extra < len(words):
            extra += 1
            seg = words[:p + n_anchor + extra]
        nb = verse_text[order[i - 1]].split(" ")
        sides.append((order[i - 1], seg, nb[-(len(seg) + SPLIT_SLACK):]))
    if i + 1 < len(order) and not any(q > p for q in matched):
        start = p
        while len(split_tokens(" ".join(words[start:]))) < 2 and start > max(0, p - 3):
            start -= 1
        seg = words[start:]
        nb = verse_text[order[i + 1]].split(" ")
        sides.append((order[i + 1], seg, nb[:len(seg) + SPLIT_SLACK]))
    for target, seg, facing in sides:
        st = split_tokens(" ".join(seg))
        if len(st) < 2:
            continue
        if sim(st, split_tokens(" ".join(facing))) < SPLIT_NEIGHBOUR or sim(st, own) > SPLIT_OWN:
            continue
        if anchor_and_w(words, p, verse_text[target].split(" "))[1] is not None:
            return target
    return tail_word_target(words, p, anchor, matched, i, order, verse_text)


def tail_word_target(words, p, anchor, matched, i, order, verse_text):
    """The same split, for a marker on the last content word of the lemma: Ro 7:9 ends "sin
    revived, and I {s} died", and Geneva prints "But I died:" as the start of 7:10. With one
    content word on that side, split_target's two-word test cannot apply (reaching back for a
    second word takes one from the own verse), so the evidence here is where things sit. All of:
    the anchor is the only content word from the marker to the end of the lemma; no word of the
    own verse is that word in any spelling; the own verse ends on the content word that comes
    just before the anchor in the lemma (so the Geneva verse stops exactly where the lemma's
    lead-in stops); the anchor is found within the first SPLIT_HEAD words of the next verse; and
    no later note matched the own verse. Returns the next verse's (chapter, verse) or None."""
    if i + 1 >= len(order) or any(q > p for q in matched):
        return None
    tail = split_token_list(" ".join(words[p:]))
    if len(tail) != 1 or split_token_list(anchor or "") != tail:
        return None
    own_text = verse_text[order[i]]
    target = next(w for w in anchor.split() if split_token_list(w))
    if any(same_word(target, g) for g in own_text.split(" ")):
        return None
    lead, own = split_token_list(" ".join(words[:p])), split_token_list(own_text)
    if not lead or not own or lead[-1] != own[-1]:
        return None
    w = anchor_and_w(words, p, verse_text[order[i + 1]].split(" "))[1]
    return order[i + 1] if w is not None and w < SPLIT_HEAD else None


# ---------------------------------------------------------------- main

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def dump(path, obj):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")))


def build():
    # The attribution names these downloads by hash; refuse to build from anything else.
    check(sha256(os.path.join(ROOT, "data/raw/ebible/enggnv_usfm.zip")) == TEXT_ZIP_SHA, "enggnv_usfm.zip SHA-256 changed")
    check(sha256(os.path.join(ROOT, "data/raw/crosswire/Geneva.zip")) == NOTES_ZIP_SHA, "Geneva.zip SHA-256 changed")
    confs = sorted(f for f in os.listdir(SWORD_CONF) if f.endswith(".conf"))
    check(confs, "no SWORD .conf found")
    for f in confs:
        with open(os.path.join(SWORD_CONF, f), encoding="utf-8", errors="replace") as fh:
            check("DistributionLicense" not in fh.read(), f"{f} now states a licence; update ATTRIBUTION")
    books = read_usfm()
    rep = collections.defaultdict(list)

    with open(os.path.join(USFM_DIR, "copr.htm"), encoding="utf-8-sig") as fh:
        copr = fh.read()
    check("Public Domain" in copr, "copr.htm no longer states Public Domain")
    check("12 Dec 2025" in copr, "copr.htm source date changed; update the index 'source' string")

    # -- notes: walk, de-duplicate, parse
    verse_entries, heading_entries = walk_notes()
    by_ptr = collections.defaultdict(list)
    for e in verse_entries:
        if e[3] is not None:
            by_ptr[e[3]].append(e)

    gen_tok = {}
    for b in books:
        for ch in b["chapters"]:
            for v in ch["verses"]:
                gen_tok[(b["id"], ch["n"], v["n"])] = content_tokens(v["o"])

    # Several index slots point at the same stored text (often verse 1 of a chapter repeating
    # the last verse of the one before).
    keep_slot = set()
    for ptr, group in sorted(by_ptr.items()):
        if len(group) == 1:
            keep_slot.add(group[0][:3])
            continue
        # The first slot is the real one (the copies sit at verse 1 of the next chapter). The
        # content alignment below still checks where its notes land.
        best = group[0]
        keep_slot.add(best[:3])
        for e in group:
            if e is not best:
                rep["duplicate"].append(f"{e[0]} {e[1]}:{e[2]} repeats the text stored for {best[0]} {best[1]}:{best[2]}; slot ignored")
    for where, ptr, raw in heading_entries:
        if ptr in by_ptr:
            o = by_ptr[ptr][0]
            rep["duplicate"].append(f"{where} repeats the text stored for {o[0]} {o[1]}:{o[2]}; ignored")
        else:
            rep["dropped"].append(f"{where}: text in a heading slot, not a verse; dropped: {plain(raw)[:100]!r}")

    parsed = {}  # (b, c, v) -> (lemma, argument, notes)
    parse_problems = []
    for b, c, v, ptr, raw in verse_entries:
        if ptr is None or (b, c, v) not in keep_slot:
            continue
        parsed[(b, c, v)] = parse_entry(raw, parse_problems, f"{b} {c}:{v}")

    # -- alignment, book by book
    placed = collections.defaultdict(list)  # (b, gc, gv) -> [(kjv c, v, lemma, notes)]
    arguments = {}
    match_rate = {}
    for b in books:
        bid = b["id"]
        gen_list = [(ch["n"], v["n"], gen_tok[(bid, ch["n"], v["n"])]) for ch in b["chapters"] for v in ch["verses"]]
        kjv_list, kjv_keys = [], []
        for c, n in enumerate(KJV_VERSE_COUNTS[bid], 1):
            for v in range(1, n + 1):
                p = parsed.get((bid, c, v))
                toks = None
                if p is not None:
                    toks = content_tokens(" ".join(lemma_words(p[0])[0])) or None
                kjv_list.append((c, v, toks))
                kjv_keys.append((c, v))
        path = align_book(bid, gen_list, kjv_list)
        total = matched = 0
        for i, (c, v) in enumerate(kjv_keys):
            p = parsed.get((bid, c, v))
            if p is None:
                continue
            lemma, argument, notes = p
            if argument:
                check(bid not in arguments, f"{bid}: two Arguments")
                arguments[bid] = argument
            if not notes:
                continue
            j = path[i]
            gc, gv, gt = gen_list[j]
            toks = kjv_list[i][2]
            s = sim(toks, gt) if toks else 0.0
            total += 1
            if s >= MATCH_SIM:
                matched += 1
            # Is there a clearly better verse nearby? Then this note's place is doubtful.
            lo, hi = max(0, j - 5), min(len(gen_list), j + 6)
            best_j = max(range(lo, hi), key=lambda x: (sim(toks, gen_list[x][2]) if toks else 0.0, -abs(x - j)))
            best_s = sim(toks, gen_list[best_j][2]) if toks else 0.0
            if toks and len(toks) >= 4 and s < DROP_SIM and best_s >= DROP_BETTER:
                bc, bv, _ = gen_list[best_j]
                for n_ in notes:
                    rep["dropped"].append(
                        f"{bid} {c}:{v} ({n_['k']}): aligned to {gc}:{gv} with similarity {s:.2f} but {bc}:{bv} scores {best_s:.2f}; dropped")
                continue
            if (gc, gv) != (c, v):
                rep["remapped"].append(f"{bid} KJV {c}:{v} -> Geneva {gc}:{gv} (similarity {s:.2f}, {len(notes)} notes)")
            if s < MATCH_SIM:
                rep["weak"].append(f"{bid} {c}:{v} -> {gc}:{gv} similarity {s:.2f}: {' '.join(lemma_words(lemma)[0])[:90]}")
            placed[(bid, gc, gv)].append((c, v, lemma, notes))
        match_rate[bid] = (matched, total)

    # -- modern letters
    vocab = collections.Counter()
    for (b, c, v), (lemma, argument, notes) in parsed.items():
        for w in re.findall(r"[A-Za-z]+", " ".join(lemma_words(lemma)[0])):
            vocab[w.lower()] += 1
        for n_ in notes:
            # Scripture references ("Re 3:5", "Rev 1:1") would put abbreviations in the vocabulary.
            for w in re.findall(r"[A-Za-z]+", re.sub(r"\b[1-3]?\s?[A-Z][a-z]{0,4}\.?\s+\d+(?::\d+)?", " ", n_["text"])):
                vocab[w.lower()] += 1
        if argument:
            for w in re.findall(r"[A-Za-z]+", argument):
                vocab[w.lower()] += 1
    with open(DICT_WORDS, encoding="utf-8") as fh:
        dict_words = [w.strip() for w in fh if w.strip()]
    ml = ModernLetters(vocab, dict_words)
    verses_changed = 0
    for b in books:
        for ch in b["chapters"]:
            for v in ch["verses"]:
                m = ml.convert_verse(v["o"])
                if m != v["o"]:
                    v["m"] = m
                    verses_changed += 1

    # -- notes per book, with anchors
    total_notes = with_w = with_anchor = 0
    notes_out = {}
    for b in books:
        bid = b["id"]
        verse_text = {(ch["n"], v["n"]): v["o"] for ch in b["chapters"] for v in ch["verses"]}
        order = [(ch["n"], v["n"]) for ch in b["chapters"] for v in ch["verses"]]
        at = {cv: i for i, cv in enumerate(order)}
        dest = collections.defaultdict(list)  # (gc, gv) -> [(sort key, note)]
        for (pb, gc, gv) in sorted(k for k in placed if k[0] == bid):
            gen_words = verse_text[(gc, gv)].split(" ")
            for c, v, lemma, notes in placed[(pb, gc, gv)]:
                words, markers = lemma_words(lemma)
                marker_at = {}
                for key, pos in markers:
                    marker_at.setdefault(key, []).append(pos)
                staged = []  # (index, note, lemma position or None)
                for idx, n_ in enumerate(notes):
                    note = {"k": n_["k"]}
                    pos = marker_at.get(n_["k"], [])
                    p = pos.pop(0) if pos else None
                    if p is not None:
                        anchor, w = anchor_and_w(words, p, gen_words)
                        if anchor:
                            note["anchor"] = anchor
                        if w is not None:
                            note["w"] = w
                    else:
                        parse_problems.append((f"{bid} {c}:{v}", f"note ({n_['k']}) has no marker in the lemma; no anchor"))
                    note["text"] = n_["text"]
                    staged.append((idx, note, p))
                matched = [p for _, n_, p in staged if "w" in n_]
                for idx, note, p in staged:
                    target = (gc, gv)
                    if p is not None and "w" not in note:
                        moved = split_target(words, p, note.get("anchor"), matched, at[(gc, gv)], order, verse_text)
                        if moved is not None:
                            target = moved
                            rep["split"].append(f"{bid} KJV {c}:{v} ({note['k']}) {' '.join(words[p:p + 4])!r}: "
                                                f"Geneva {gc}:{gv} -> {moved[0]}:{moved[1]}")
                            _, w = anchor_and_w(words, p, verse_text[moved].split(" "))
                            if w is not None:
                                note = {k_: v_ for k_, v_ in note.items() if k_ != "text"} | {"w": w, "text": note["text"]}
                    dest[target].append(((c, v, idx), note))
        chapters = {}
        for gc, gv in order:
            if (gc, gv) not in dest:
                continue
            items = [n_ for _, n_ in sorted(dest[(gc, gv)], key=lambda t: t[0])]
            for note in items:
                total_notes += 1
                with_anchor += "anchor" in note
                if "w" in note:
                    check(0 <= note["w"] < len(verse_text[(gc, gv)].split(" ")), f"{bid} {gc}:{gv}: w out of range")
                    with_w += 1
            chapters.setdefault(str(gc), {})[str(gv)] = items
        doc = {"id": bid}
        if bid in arguments:
            doc["argument"] = arguments[bid]
        doc["chapters"] = chapters
        notes_out[bid] = doc
        for cs, vs in chapters.items():
            for vstr in vs:
                check((int(cs), int(vstr)) in verse_text, f"{bid}: note on missing verse {cs}:{vstr}")

    # -- write
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(REPORTS, exist_ok=True)
    for f in os.listdir(OUT):
        if re.fullmatch(r"(bible|notes)-[0-9A-Z]{3}\.json|bible-index\.json|ATTRIBUTION\.txt", f):
            os.remove(os.path.join(OUT, f))
    index = {
        "edition": "Geneva Bible, 1599",
        "source": "eBible.org enggnv (public domain), source files dated 2025-12-12",
        "books": [],
    }
    for ordinal, b in enumerate(books, 1):
        index["books"].append({
            "id": b["id"], "ordinal": ordinal, "name": b["name"], "longName": b["longName"], "abbrev": b["abbrev"],
            "testament": "OT" if ordinal <= 39 else "NT",
            "verseCounts": [len(ch["verses"]) for ch in b["chapters"]],
        })
        chapters = []
        for ch in b["chapters"]:
            vs = []
            for v in ch["verses"]:
                item = {"n": v["n"], "o": v["o"]}
                if "m" in v:
                    check_verse(v["o"], v["m"])
                    item["m"] = v["m"]
                vs.append(item)
            chapters.append({"n": ch["n"], "verses": vs})
        dump(os.path.join(OUT, f"bible-{b['id']}.json"), {"id": b["id"], "chapters": chapters})
        dump(os.path.join(OUT, f"notes-{b['id']}.json"), notes_out[b["id"]])
    dump(os.path.join(OUT, "bible-index.json"), index)
    with open(os.path.join(OUT, "ATTRIBUTION.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(ATTRIBUTION)

    # -- reports
    def write_lines(name, lines):
        with open(os.path.join(REPORTS, name), "w", encoding="utf-8", newline="\n") as fh:
            fh.write("\n".join(lines) + ("\n" if lines else ""))

    changes = sorted(ml.changes.items(), key=lambda kv: (-kv[1], kv[0][0]))
    write_lines("modern_letters_changes.tsv", ["word\tmodern\tcount\tbasis"] + [f"{o}\t{n}\t{c}\t{basis}" for (o, n, basis), c in changes])
    unsure = sorted(ml.unsure.items(), key=lambda kv: (-kv[1], kv[0][0]))
    write_lines("modern_letters_unsure.tsv", ["word\tcount\treason"] + [f"{w}\t{c}\t{r}" for (w, r), c in unsure])
    write_lines("notes_parse_problems.txt", [f"{w}: {p}" for w, p in parse_problems])
    for key in ("duplicate", "dropped", "remapped", "weak", "split"):
        write_lines(f"alignment_{key}.txt", rep[key])

    size = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if not f.startswith("."))
    all_m, all_t = sum(m for m, t in match_rate.values()), sum(t for m, t in match_rate.values())
    distinct_changed = len({(o, n) for (o, n, _b) in ml.changes})
    summary = [
        f"books {len(books)}, chapters {sum(len(b['chapters']) for b in books)}, verses {sum(len(c['verses']) for b in books for c in b['chapters'])}",
        f"modern letters: {verses_changed} verses changed, {distinct_changed} distinct words changed, "
        f"{sum(ml.changes.values())} word occurrences changed, {len(ml.unsure)} distinct words listed as unsure",
        f"notes: {total_notes} placed, {with_anchor} with anchor, {with_w} with w, {len(arguments)} book arguments",
        f"notes module entries with notes: {all_t}; lemma content match (similarity >= {MATCH_SIM}) {all_m}/{all_t} = {all_m / all_t:.4f}",
        f"duplicate slots ignored {len(rep['duplicate'])}, entries remapped {len(rep['remapped'])}, notes dropped {len(rep['dropped'])}, "
        f"weak matches kept {len(rep['weak'])}, notes moved to the other half of a split verse {len(rep['split'])}, "
        f"parse problems {len(parse_problems)}",
        f"Geneva/Resources size {size} bytes",
        "",
        "per-book lemma match rate (matched/entries with notes):",
    ] + [f"  {bid} {m}/{t} {m / t if t else 1:.3f}" for bid, (m, t) in match_rate.items()]
    write_lines("summary.txt", summary)
    print("\n".join(summary[:6]))
    return 0


ATTRIBUTION = f"""Geneva Bible, 1599

THE TEXT
Source: eBible.org, "Geneva Bible 1599" (translation code enggnv): the Geneva Bible in its
original 1599 spelling.
Licence: Public Domain. eBible.org states that this digital copy is "freely available
world-wide, with no copyright restrictions".

Modern letters: when the "Modern letters" setting is on, the only change made to the 1599 text
is the old use of the letters u and v, and i and j (heauen becomes heaven, vnto becomes unto,
Iesus becomes Jesus). No other spelling is changed. The switch was made ahead of time by a
cautious word-by-word check, so a few words may still show the old letters.

THE NOTES
Source: the marginal notes of the Geneva Bible, in the modern-spelling electronic edition
distributed by the CrossWire Bible Society (SWORD module "Geneva", "Geneva Bible Translation
Notes", version 1.1). The notes themselves date from the sixteenth century.
The edition is keyed to the King James verse numbers. Where those differ from the Geneva
numbers, each note was placed on the Geneva verse whose wording matches the note's own verse
text. Notes that could not be placed with confidence were left out.

THE VOICE
Narration: generated for this app with Kokoro text-to-speech (model Kokoro-82M by hexgrad, Apache-2.0), voice am_michael, from this app's own text. Synthetic speech; not a human reading. Old spellings are respelt for speech only, with the King James Version (eBible.org eng-kjv, public domain) as a spelling reference; the words shown and the words spoken are the same words. Encoded to HE-AAC for this app.

OLD WORDS
The meanings of old words were written for this app and checked, word by word, against
Webster's Revised Unabridged Dictionary (1913), which is in the public domain.

READING PLANS
The plans were made for this app from the chapters of this text. M'Cheyne's calendar is Robert
Murray M'Cheyne's "Daily Bread" (Edinburgh, 1842), in the public domain, checked against two
independent copies.
"""


if __name__ == "__main__":
    try:
        sys.exit(build())
    except (BuildError, AssertionError, ValueError) as exc:
        print(f"build_data: FAILED: {exc}", file=sys.stderr)
        sys.exit(1)
