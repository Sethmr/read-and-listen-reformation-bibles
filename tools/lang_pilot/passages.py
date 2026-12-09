#!/usr/bin/env python3
"""Clean the recommended text of each language the way an app build would, and export it.

  python3 -I tools/lang_pilot/passages.py

Writes
  .build/lang-pilot/text-<id>.json            every verse, cleaned (not tracked; for the whole-text checks)
  docs/lang-pilot/samples/passages.json       John 3:16-21 and Psalm 23, printed and spoken form

"Printed" is what a reader would see. "Spoken" is the same words respelt where the voice's
phonemiser is known to trip (see RESPELL); the two always have the same number of space-separated
words, which is what lets a time be given to every printed word.
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

import texts  # noqa: E402
from texts import BOOKS, ROOT  # noqa: E402

RECOMMENDED = {"it": "ita1885", "fr": "FreBDM1744", "es": "SpaRV1865"}
# Extra clips of John 3 only: what true 1669 spelling does to the voice, and the Spanish text spoken
# with Latin American sounds (no "th" for z and c) instead of the Castilian ones Kokoro uses by default.
EXTRA = {"fr-1669": "FreGeneve1669", "es-419": "SpaRV1865"}
NNBSP = " "
SMALL = {"it": {"il", "lo", "la", "le", "gli", "un", "in", "di", "da", "ed", "or", "ma", "se", "ne", "al", "del", "che", "non", "con", "per"},
         "fr": {"le", "la", "les", "un", "et", "or", "de", "du", "en", "il", "ne", "je", "tu", "au", "ce", "si"},
         "es": {"el", "la", "los", "las", "un", "en", "de", "es", "se", "no", "su", "mi", "al", "del", "que", "son", "por"}}


def decap(text, lang):
    """Printed drop-caps: "NEL principio", "IL Signore", "E IL Signore", "O SIGNORE" -> ordinary capitals."""
    out = []
    for i, w in enumerate(text.split(" ")):
        core = re.sub(r"[^\w]", "", w)
        if len(core) >= 2 and core.isupper() and core.isalpha():
            low = w.lower()
            if i == 0:
                w = low[0].upper() + low[1:]
            elif core.lower() in SMALL[lang]:
                w = low
            else:
                w = re.sub(r"[^\W\d_]", lambda m: m.group(0).upper(), low, count=1)
        out.append(w)
    return " ".join(out)


def clean(ident, lang, s):
    if ident == "FreBDM1744":
        s = re.sub(r"\s*={3,}.*$", "", s)                                   # rule lines scraped from the source site
        s = re.sub(r"\s*Retournez au Début.*$", "", s)                      # "back to top" link text
        s = re.sub(r"\s*This Website is Hosted by.*$", "", s)
        s = s.replace("[", "").replace("]", "")
        s = re.sub(r"[\u0080-\u009f¨µ]", "", s)
    if ident == "SpaRV1865":
        s = s.replace("¶", "").replace("[", "").replace("]", "")
    if ident == "FreGeneve1669":
        s = s.replace("_", "")
    if ident == "ita1885":
        s = re.sub(r" ([,.;:!?)])", r"\1", s)                               # 11 stray spaces
    s = re.sub(r"\s+", " ", s).strip()
    if lang.startswith("fr"):
        # French sets a thin space before ; : ! ? -- keep it, but as a no-break one so the mark stays with its word.
        s = re.sub(r"[   ]+([;:!?»])", NNBSP + r"\1", s)
        s = re.sub(r"«[   ]+", "«" + NNBSP, s)
        s = re.sub(r" ([,.])", r"\1", s)
    return decap(s, lang[:2])


# Spoken respellings: (pattern, replacement). Each keeps the word count.
RESPELL = {
    # espeak spells the letters of "ch'" ("ci acca"); "k" before the vowel gives the same sound as che elided.
    "it": [(r"\b([Cc])h['’](?=[aeiouàèéìòùh])", lambda m: "k" if m.group(1) == "c" else "K"),
           (r"(\w)cch['’](?=[aeiouàèéìòùh])", r"\1kk")],
    "fr": [], "es": [],
    # Purely typographic in 1669: long s and the ampersand. The old spellings themselves are left alone.
    "fr-1669": [("ſ", "s"), (r"&", "et")],
}


def spoken(lang, printed):
    s = printed.replace(NNBSP, "").replace("’", "'")
    for pat, rep in RESPELL.get(lang, []):
        s = re.sub(pat, rep, s)
    return s


def main():
    os.makedirs(os.path.join(ROOT, ".build", "lang-pilot"), exist_ok=True)
    out = {}
    for lang, ident in {**RECOMMENDED, **EXTRA}.items():
        t = texts.read(ident)
        verses = {}
        for (b, c, v), raw in t.verses.items():
            if raw:
                verses.setdefault(b, {}).setdefault(str(c), []).append([v, clean(ident, lang, raw)])
        titles = {f"{b} {c}": x for (b, c), x in t.titles.items()}
        with open(os.path.join(ROOT, ".build", "lang-pilot", f"text-{ident}.json"), "w", encoding="utf-8") as fh:
            json.dump({"id": ident, "lang": lang, "order": [b for b in BOOKS if b in verses], "books": verses, "titles": titles},
                      fh, ensure_ascii=False)
        passages = {"john3": [x for x in verses["JHN"]["3"] if 16 <= x[0] <= 21]}
        if lang in RECOMMENDED:
            passages["psalm23"] = verses["PSA"]["23"]
        out[lang] = {"text": ident, "passages": {
            name: [{"v": v, "printed": p, "spoken": spoken(lang, p)} for v, p in vs] for name, vs in passages.items()}}
        for name, vs in out[lang]["passages"].items():
            for x in vs:
                assert len(x["printed"].split(" ")) == len(x["spoken"].split(" ")), (lang, name, x)
        print(ident, sum(len(ch) for bk in verses.values() for ch in bk.values()), "verses;",
              {k: len(v) for k, v in passages.items()})
    dst = os.path.join(ROOT, "docs", "lang-pilot", "samples")
    os.makedirs(dst, exist_ok=True)
    with open(os.path.join(dst, "passages.json"), "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
