#!/usr/bin/env python3
"""Audit the language-pilot candidate texts and write docs/lang-pilot/audit/<id>.md + summary.json.

  python3 -I tools/lang_pilot/audit.py

For every candidate: books, chapters and verses present; every chapter whose verse count differs
from the English app's text (1599 Geneva, eBible enggnv) or from the standard KJV scheme; verses the
source leaves empty; a length comparison against the English text that catches verses run together
or shifted; markup that survives into the verse text; what was taken out (notes, cross-references,
headings); character inventory and encoding damage; signs of old spelling; the three sample verses;
and the source's own statements about its edition. Pairs in one language are compared verse by verse.
"""
import collections
import difflib
import json
import os
import re
import statistics
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

import texts  # noqa: E402
from texts import BOOKS, KJV_VERSE_COUNTS, ROOT  # noqa: E402

OUT = os.path.join(ROOT, "docs", "lang-pilot", "audit")
CANDIDATES = ["ItaDio", "ita1885", "FreBDM1744", "fra_fob", "FreGeneve1669", "SpaRV1865", "spaRV1909"]
PAIRS = [("ItaDio", "ita1885"), ("FreBDM1744", "fra_fob"), ("SpaRV1865", "spaRV1909"), ("FreGeneve1669", "FreBDM1744")]
SAMPLES = [("JHN", 3, 16), ("PSA", 23, 1), ("GEN", 1, 1)]

EXPECTED = {
    "it": "àèéìíòóùúÀÈÉÌÍÒÓÙÚ’‘“”«»—–",
    "fr": "àâäçéèêëîïôöùûüÿœæÀÂÄÇÉÈÊËÎÏÔÖÙÛÜŒÆ’‘“”«»—–  ",
    "es": "áéíóúüñÁÉÍÓÚÜÑ¿¡’‘“”«»—–",
}
# Words and forms that mark an older state of the language (counted whole-word, case ignored).
ARCHAIC = {
    "it": {
        "Iddio": r"iddio", "perciocchè": r"perciocch[eèé]", "conciossiachè": r"conciossiach[eèé]",
        "acciocchè": r"acciocch[eèé]", "figliuolo/-i": r"figliuol\w*", "eziandio": r"eziandio",
        "avea, aveano": r"avea(?:no)?", "17th-century h- (huomo, havere, habbia)": r"huom\w*|hav\w+|habb\w+|hebb\w+",
        "et / & for e": r"et|&",
    },
    "fr": {
        "-oit/-oient verbs (étoit, avoit)": r"[ée]toi(?:t|ent)|avoi(?:t|ent)|disoi(?:t|ent)|faisoi(?:t|ent)|seroi(?:t|ent)|auroi(?:t|ent)",
        "long s (ſ)": r"\w*ſ\w*", "& for et": r"&", "enfans, tems, parens": r"enfans|tems|parens|vivans|long-tems",
        "Eternel without accent": r"Eternel", "point (ne ... point)": r"point",
    },
    "es": {
        "accented á é ó ú as words": r"[áéóú]", "fué, vió, dió, fuí": r"fu[éí]|vió|dió",
        "crió (created)": r"crió", "future subjunctive -ere/-are (creyere, hiciere)": r"\w+(?:iere|yere|aren|ieren)",
        "Jesu Cristo (two words)": r"jesu(?=\scristo)", "17th-century forms (vn, aya, dixo, à)": r"vn|aya|dixo|à|assi",
    },
}
CASED = {"Eternel without accent", "long s (ſ)"}   # ſ folds to s when case is ignored
LEFTOVER = [
    ("backslash marker", r"\\\w*"), ("angle bracket", r"[<>]"), ("pipe or strong=", r"\||strong="),
    ("HTML entity", r"&\w+;|&#\d+;"), ("square bracket", r"[\[\]]"), ("curly bracket", r"[{}]"),
    ("asterisk, hash, underscore, equals", r"[*#_=]"), ("pilcrow", r"¶"), ("digit", r"\d+"),
    ("slash", r"/"), ("dagger or section sign", r"[†‡§]"),
]
MOJIBAKE = re.compile(r"[ÃÂ][\u0080-¿¡-¿]|â€|Ã©|Ã¨|ï¿½")


def words(s):
    return re.findall(r"[^\W\d_]+(?:[’'][^\W\d_]+)*", s)


def loose(s):
    s = unicodedata.normalize("NFD", s.lower().replace("ſ", "s"))
    return "".join(ch for ch in s if ch.isalpha() or ch == " ")


def pearson(a, b):
    if len(a) < 3:
        return 1.0
    ma, mb = statistics.fmean(a), statistics.fmean(b)
    num = sum((x - ma) * (y - mb) for x, y in zip(a, b))
    den = (sum((x - ma) ** 2 for x in a) * sum((y - mb) ** 2 for y in b)) ** 0.5
    return num / den if den else 1.0


def audit(t, gnv, kjv):
    L, S = [], {"id": t.id, "lang": t.lang, "kind": t.kind}
    cc = t.chapter_counts()
    full = [v for v in t.verses.values() if v]
    S["books"] = len(cc)
    S["chapters"] = sum(len(c) for c in cc.values())
    S["verses"] = len(full)
    S["words"] = sum(len(words(v)) for v in full)
    S["chars"] = sum(len(v) for v in full)
    L += [f"# {t.id}: text audit", "", f"Source kind: {t.kind}. Language: {t.lang}.", "",
          "## What it says it is", ""]
    ids = [x for x in t.front if x.startswith("\\id line")]
    rest = [x for x in t.front if not x.startswith("\\id line")]
    L += [f"- {x}" for x in rest]
    if ids:
        L += [f"- \\id lines of the 66 books, e.g. `{ids[0][10:]}`, `{ids[39][10:]}`" +
              (" — none names an edition or year" if not any(re.search(r"\d{4}", x) for x in ids) else "")]
    L += [""]
    L += ["## Completeness", "",
          f"- Books with text: **{S['books']}** of 66" + ("" if S["books"] == 66 else " — missing: " + ", ".join(b for b in BOOKS if b not in cc)),
          f"- Chapters with text: **{S['chapters']}** of 1189",
          f"- Verses with text: **{S['verses']}** (English app, 1599 Geneva: 31,090; KJV scheme: 31,102)",
          f"- Words: {S['words']:,}; characters: {S['chars']:,}", ""]

    # ---- chapter-by-chapter verse counts
    gcc = gnv.chapter_counts()
    diffs, empty, gaps = [], [], []
    for b in BOOKS:
        for c, n_kjv in enumerate(KJV_VERSE_COUNTS[b], 1):
            have = cc.get(b, {}).get(c, [])
            n_gnv = len(gcc[b][c])
            slots = t.slots[b][c - 1] if t.slots else None
            if not have:
                continue
            if t.slots:
                missing = [v for v in range(1, slots + 1) if not t.verses.get((b, c, v))]
            else:
                last = max([v for (b2, c2, v) in t.verses if b2 == b and c2 == c] + have)
                missing = [v for v in range(1, last + 1) if not t.verses.get((b, c, v))]
            if missing:
                empty.append((b, c, missing))
            n = slots if slots else max(have)
            if n != n_kjv or n != n_gnv:
                diffs.append((b, c, n, n_gnv, n_kjv))
    S["chapters_differing_from_english_app"] = sum(1 for d in diffs if d[2] != d[3])
    S["chapters_differing_from_kjv"] = sum(1 for d in diffs if d[2] != d[4])
    S["empty_verses"] = sum(len(m) for _, _, m in empty)
    psalm = sum(1 for d in diffs if d[0] == "PSA" and d[2] != d[4])
    L += ["## Verse counts against the English versification", "",
          f"Chapters whose last verse number differs from the English app's text: **{S['chapters_differing_from_english_app']}**; "
          f"from the KJV scheme: **{S['chapters_differing_from_kjv']}** (of which Psalms: {psalm}).", ""]
    if t.slots:
        L += ["This is a SWORD module, so its verses sit in the slots of the versification its .conf names; "
              "a count here is the number of slots, and a verse the module leaves blank is listed under "
              "\"Empty verses\".", ""]
    if diffs:
        L += ["| Chapter | this text | English app (Geneva) | KJV |", "|---|---|---|---|"]
        L += [f"| {b} {c} | {n} | {g} | {k} |" for b, c, n, g, k in diffs] + [""]
    else:
        L += ["No differences.", ""]
    L += ["### Empty or missing verses", ""]
    L += [f"- {b} {c}: {', '.join(map(str, m))}" for b, c, m in empty] or ["None."]
    L += [""]
    if t.bridges:
        L += ["### Verses joined under one number in the source", ""] + [f"- {b} {c}:{r}" for b, c, r in t.bridges] + [""]
    S["bridged"] = len(t.bridges)

    # ---- shape against the English text (catches verses run together, shifted numbering)
    odd_chapters, odd_verses = [], []
    for b in BOOKS:
        for c in cc.get(b, {}):
            mine = [(v, len(t.verses[(b, c, v)])) for v in cc[b][c]]
            ref = {v: len(kjv.verses.get((b, c, v), "")) for v in cc[b][c]}
            pairs = [(m, ref[v]) for v, m in mine if ref.get(v)]
            if len(pairs) >= 8:
                r = pearson([p[0] for p in pairs], [p[1] for p in pairs])
                if r < 0.3:
                    odd_chapters.append((b, c, r))
            if pairs:
                med = statistics.median(p[0] / p[1] for p in pairs)
                for v, m in mine:
                    if ref.get(v) and ref[v] >= 25 and (m / ref[v] > 2.4 * med or m / ref[v] < med / 2.6):
                        odd_verses.append((b, c, v, m, ref[v]))
    S["chapters_out_of_shape"] = len(odd_chapters)
    S["verses_out_of_shape"] = len(odd_verses)
    L += ["## Shape against the English text", "",
          "Verse lengths compared with the KJV verse of the same number. A chapter is listed when the lengths "
          "stop tracking each other (correlation under 0.3: numbering shifted by a verse, as in Psalms "
          "that count the title as verse 1, or, in poetry, nothing at all); a verse is listed when it is about 2.5 times longer or shorter than "
          "expected (two verses under one number, or a verse split).", "",
          f"Chapters: **{len(odd_chapters)}**. Verses: **{len(odd_verses)}**.", ""]
    L += [f"- chapter {b} {c}: correlation {r:.2f}" for b, c, r in odd_chapters]
    L += [f"- verse {b} {c}:{v}: {m} characters here, {k} in English: {t.verses[(b, c, v)][:110]}" for b, c, v, m, k in odd_verses[:60]]
    if len(odd_verses) > 60:
        L += [f"- … and {len(odd_verses) - 60} more"]
    L += [""]

    # ---- markup
    L += ["## Markup in the source", "", "Markers or elements, with counts: " +
          ", ".join(f"`{k}` {v}" for k, v in t.markup.most_common()), "",
          "Taken out of the verse text by the reader: " + (", ".join(f"{k} {v}" for k, v in t.dropped.most_common()) or "nothing"), ""]
    S["footnotes"] = t.dropped.get("footnote", 0)
    S["cross_references"] = t.dropped.get("cross-reference", 0)
    S["headings"] = t.dropped.get("section heading", 0)
    S["psalm_titles_apart"] = len(t.titles)
    S["added_word_tags"] = t.markup.get("add", 0) + t.markup.get("transChange", 0)
    L += ["### Left in the verse text after cleaning", ""]
    left_total = 0
    for name, pat in LEFTOVER:
        hits = [(k, m.group(0)) for k, v in t.verses.items() for m in re.finditer(pat, v)]
        if hits:
            left_total += len(hits)
            ex = "; ".join(f"{k[0]} {k[1]}:{k[2]} `{t.verses[k][max(0, t.verses[k].find(h) - 25):t.verses[k].find(h) + 25]}`" for k, h in hits[:4])
            L += [f"- {name}: {len(hits)} — {ex}"]
    S["leftover_markup"] = left_total
    if not left_total:
        L += ["Nothing."]
    caps = [(k, v) for k, v in t.verses.items() if re.match(r"[^\W\d_]{2,}\b", v) and v.split()[0].strip(",.;:").isupper() and len(v.split()[0].strip(",.;:")) > 1]
    S["verses_opening_in_capitals"] = len(caps)
    L += ["", f"Verses that open with a word in capitals (a printed drop-cap carried into the text): **{len(caps)}**" +
          (" — e.g. " + "; ".join(f"{k[0]} {k[1]}:{k[2]} `{v[:28]}`" for k, v in caps[:4]) if caps else ""), ""]
    if t.problems:
        L += ["### Reader problems", ""] + [f"- {p}" for p in t.problems] + [""]
    S["reader_problems"] = len(t.problems)

    # ---- characters
    inv = collections.Counter(ch for v in full for ch in v if ord(ch) > 126 or ord(ch) < 32)
    unexpected = {ch: n for ch, n in inv.items() if ch not in EXPECTED[t.lang]}
    moji = [(k, m.group(0)) for k, v in t.verses.items() for m in MOJIBAKE.finditer(v)]
    qmark = [(k, m.group(0)) for k, v in t.verses.items() for m in re.finditer(r"\w\?\w", v)]
    not_nfc = sum(1 for v in full if unicodedata.normalize("NFC", v) != v)
    straight = sum(v.count("'") for v in full)
    curly = sum(v.count("’") for v in full)
    space_punct = sum(len(re.findall(r" [,.;:!?]", v)) for v in full)
    S.update(replacement_chars=inv.get("�", 0), mojibake=len(moji), question_mark_inside_word=len(qmark),
             not_nfc=not_nfc, unexpected_chars={f"U+{ord(k):04X} {unicodedata.name(k, '?')}": n for k, n in unexpected.items()},
             straight_apostrophes=straight, curly_apostrophes=curly, space_before_punctuation=space_punct)
    L += ["## Characters and encoding", "",
          f"- U+FFFD replacement characters: **{inv.get(chr(0xfffd), 0)}**",
          f"- Mojibake sequences (Ã©, â€ and the like): **{len(moji)}**" + (" — " + "; ".join(f"{k} {h}" for k, h in moji[:5]) if moji else ""),
          f"- Question mark inside a word (a lost letter): **{len(qmark)}**" + (" — " + "; ".join(f"{k[0]} {k[1]}:{k[2]} {h}" for k, h in qmark[:5]) if qmark else ""),
          f"- Verses not in composed (NFC) form: **{not_nfc}**",
          f"- Apostrophes: {straight:,} straight, {curly:,} curly",
          f"- Space before , . ; : ! ?: {space_punct:,}",
          "- Every character outside plain ASCII: " + ", ".join(f"`{ch}` U+{ord(ch):04X} ×{n}" for ch, n in inv.most_common()),
          "- Not expected for this language: " + (", ".join(f"`{ch}` U+{ord(ch):04X} {unicodedata.name(ch, '?')} ×{n}" for ch, n in sorted(unexpected.items(), key=lambda x: -x[1])) or "none"), ""]
    for ch, n in sorted(unexpected.items(), key=lambda x: -x[1])[:8]:
        k = next(k for k, v in t.verses.items() if ch in v)
        i = t.verses[k].find(ch)
        L += [f"  - `{ch}` first at {k[0]} {k[1]}:{k[2]}: `{t.verses[k][max(0, i - 30):i + 30]}`"]
    L += [""]

    # ---- spelling
    joined = " ".join(full)
    L += ["## How old the spelling is", ""]
    S["samples"] = {}
    for b, c, v in SAMPLES:
        txt = t.verses.get((b, c, v), "")
        S["samples"][f"{b} {c}:{v}"] = txt
        L += [f"- {b} {c}:{v}: {txt or '(not in this text)'}"]
    if ("PSA", 23) in t.titles:
        L += [f"- PSA 23 title (kept apart from verse 1 by the source): {t.titles[('PSA', 23)]}"]
    L += ["", "Old forms, counted over the whole text:", ""]
    S["archaic"] = {}
    for name, pat in ARCHAIC[t.lang].items():
        n = len(re.findall(rf"(?<![^\W\d_])(?:{pat})(?![^\W\d_])", joined, flags=0 if name in CASED else re.I))
        S["archaic"][name] = n
        L += [f"- {name}: {n:,}"]
    L += [""]
    return L, S


def compare(a, b):
    keys = [k for k in a.verses if a.verses[k] and b.verses.get(k)]
    same = close = 0
    ratios, examples = [], []
    for i, k in enumerate(keys):
        x, y = loose(a.verses[k]).split(), loose(b.verses[k]).split()
        if x == y:
            same += 1
            ratios.append(1.0)
            continue
        if i % 5:
            continue
        r = difflib.SequenceMatcher(None, x, y, autojunk=False).ratio()
        ratios.append(r)
        if r >= 0.9:
            close += 1
        if len(examples) < 3 and 0.5 < r < 0.9 and k[0] in ("GEN", "JHN", "ROM", "PSA"):
            examples.append((k, a.verses[k], b.verses[k]))
    return {"shared_verses": len(keys), "identical_ignoring_case_accents_punctuation": same,
            "identical_share": round(same / len(keys), 3) if keys else 0,
            "mean_word_similarity_sampled": round(statistics.fmean(ratios), 3) if ratios else 0,
            "examples": [{"ref": f"{k[0]} {k[1]}:{k[2]}", a.id: x, b.id: y} for k, x, y in examples]}


def only_here(a, b):
    """Lower-case words of 5+ letters that a has exactly once and b never: mostly typing slips when the
    two texts are close, mostly real vocabulary when they are not. Capitalised words (names) are left out."""
    def vocab(t):
        c = collections.Counter()
        for v in t.verses.values():
            for w in words(v.replace("’", "'")):
                for part in w.split("'"):
                    if len(part) >= 5 and part.islower():
                        c[part] += 1
        return c
    va, vb = vocab(a), vocab(b)
    lone = sorted(w for w, n in va.items() if n == 1 and w not in vb)
    return len(va), lone


def main():
    os.makedirs(OUT, exist_ok=True)
    gnv, kjv = texts.read("enggnv"), texts.read("eng-kjv")
    loaded, summary = {}, {"english": {"enggnv_words": sum(len(words(v)) for v in gnv.verses.values()),
                                       "enggnv_chars": sum(len(v) for v in gnv.verses.values()),
                                       "enggnv_verses": len(gnv.verses)}}
    for ident in CANDIDATES:
        t = loaded[ident] = texts.read(ident)
        lines, s = audit(t, gnv, kjv)
        summary[ident] = s
        with open(os.path.join(OUT, f"{ident}.md"), "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
        print(f"{ident}: {s['books']} books, {s['chapters']} chapters, {s['verses']} verses, {s['empty_verses']} empty, "
              f"{s['chapters_differing_from_kjv']} chapters differ from KJV, {s['leftover_markup']} leftover marks, "
              f"{s['reader_problems']} reader problems", flush=True)
    summary["pairs"] = {}
    for a, b in PAIRS:
        summary["pairs"][f"{a} vs {b}"] = compare(loaded[a], loaded[b])
        for x, y in ((a, b), (b, a)):
            n_vocab, lone = only_here(loaded[x], loaded[y])
            summary[x].setdefault("words_only_here_once", {})[f"against {y}"] = {"distinct_words": n_vocab, "count": len(lone), "sample": lone[::max(1, len(lone) // 40)][:40]}
            with open(os.path.join(OUT, f"{x}.md"), "a", encoding="utf-8") as fh:
                fh.write(f"## Words found once here and never in {y}\n\nOf {n_vocab:,} distinct lower-case words of five letters or more, "
                         f"**{len(lone):,}** occur once here and nowhere in {y}. Where the two texts are close this is mostly typing slips; "
                         f"where they are separate translations it is mostly real vocabulary.\n\nEvery {max(1, len(lone) // 40)}th of them: "
                         + ", ".join(lone[::max(1, len(lone) // 40)][:40]) + "\n\n")
        print(a, "vs", b, {k: v for k, v in summary["pairs"][f"{a} vs {b}"].items() if k != "examples"}, flush=True)
    with open(os.path.join(OUT, "summary.json"), "w", encoding="utf-8") as fh:
        json.dump(summary, fh, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
