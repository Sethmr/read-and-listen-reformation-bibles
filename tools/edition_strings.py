#!/usr/bin/env python3
"""Write one sibling edition's interface strings for both platforms from one translation file,
and check that nothing the code shows is left without a translation.

  python3 -I tools/edition_strings.py reinavalera
  python3 -I tools/edition_strings.py reinavalera --stringsdata .build/dd-es     # also check against an iOS build

Reads
  Editions/<id>/phrases.json                      {"reviewed": false, "phrases": {English: translation}}
  Editions/phrases-notes.json                     the phrases every edition must give, and the English-only ones
  android/app/src/main/res/values/strings.xml     the Android base table (English): name -> phrase
Writes
  Editions/<id>/Bundle/Localizable.xcstrings      iOS string catalog: English key, one translation
  Editions/<id>/Bundle/AppShortcuts.xcstrings     Siri's phrases for the App Shortcuts ("appShortcuts" in
                                                  phrases.json), keyed as in Geneva/App/AppShortcuts.swift
  Editions/<id>/Widgets/Localizable.xcstrings     the widget extension's catalog: the phrases listed under
                                                  "widget" in phrases-notes.json
  Editions/<id>/Widgets/widget-samples.json       the widget's first-launch and gallery snapshots, in the
                                                  edition's own book names and text (docs/WIDGETS.md)
  Editions/<id>/android/res/values/strings.xml    Android: every base name, translated, plus app_name

A phrase is keyed the way Xcode keys it: the English text, with %@ where text is put in and %lld
where a whole number is. The Android base table writes the same phrases with %1$s and %1$d; this
script converts between the two. A translation that must reorder the things put in numbers every
one of them by its English position (%1$@, %2$lld).

Until a native speaker has read phrases.json ("reviewed": true), every entry is written with the
catalog state "needs_review" and the Android file opens with a comment saying so.

Exits 1 when: phrases.json lacks a phrase listed in phrases-notes.json or used by the Android base
table; a translation's placeholders differ from the English ones; a Siri phrase lacks
${applicationName} or changes the ${...} names; or, with --stringsdata, the iOS compiler extracted a
phrase from the code that is neither translated nor listed as English-only, or the widget
extension shows a phrase not listed under "widget".
"""
import argparse
import glob
import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS)
sys.dont_write_bytecode = True

from edition_common import ROOT, EditionError, bundle_dir, check, edition_dir, load  # noqa: E402

BASE = os.path.join(ROOT, "android", "app", "src", "main", "res", "values", "strings.xml")
NOTES = os.path.join(ROOT, "Editions", "phrases-notes.json")
SPEC = re.compile(r"%(?:(\d+)\$)?(@|lld)")
SIRI_SPEC = re.compile(r"\$\{([A-Za-z]+)\}")
ANDROID_SPEC = re.compile(r"%(\d+)\$([sd])")
# The line of Bible text shown as a type sample: each edition shows its own Genesis 1:1.
SAMPLE = "In the beginning God created the heaven and the earth."


def specs(s):
    """The placeholders of a phrase as [(position, kind)], positions counted from 1."""
    found = [(m.group(1), m.group(2)) for m in SPEC.finditer(s)]
    check(s.count("%") == len(found), f"a stray % in {s!r}")
    numbered = [n is not None for n, _ in found]
    check(all(numbered) or not any(numbered), f"number every placeholder or none: {s!r}")
    return [(int(n) if n else i + 1, kind) for i, (n, kind) in enumerate(found)]


def android_to_key(value):
    """The Android base value as the iOS key: %1$s -> %@, %2$d -> %lld (positions must run 1, 2, 3)."""
    order = [int(m.group(1)) for m in ANDROID_SPEC.finditer(value)]
    check(order == list(range(1, len(order) + 1)), f"Android base string must use %1$, %2$ in order: {value!r}")
    key = ANDROID_SPEC.sub(lambda m: "%@" if m.group(2) == "s" else "%lld", value)
    check(key.count("%") == len(order), f"a stray % in the Android base string {value!r}")
    return key


def to_android(translation):
    out, i = [], 0
    pos = 0
    for m in SPEC.finditer(translation):
        pos += 1
        n = int(m.group(1)) if m.group(1) else pos
        out.append(translation[i:m.start()] + f"%{n}$" + ("s" if m.group(2) == "@" else "d"))
        i = m.end()
    text = "".join(out) + translation[i:]
    text = escape(text).replace("\\", "\\\\").replace("'", "\\'").replace('"', '\\"')
    if text[:1] in "@?":
        text = "\\" + text
    return text


def base_table():
    """[(name, phrase key)] for the Android base strings that are to be translated."""
    out = []
    for el in ET.parse(BASE).getroot().findall("string"):
        if el.get("translatable") == "false":
            continue
        raw = el.text or ""
        value = raw.replace("\\'", "'").replace('\\"', '"').replace("\\\\", "\\")
        out.append((el.get("name"), android_to_key(value)))
    return out


def write_json(path, doc):
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(doc, fh, ensure_ascii=False, indent=2, sort_keys=True)
        fh.write("\n")


def excerpt(text, limit=160):
    """As WidgetSnapshot.excerpt: the opening words, cut at a word with an ellipsis when long."""
    text = text.strip()
    if len(text) <= limit:
        return text
    cut = text[:limit]
    if " " in cut:
        cut = cut[:cut.rindex(" ")]
    return cut.strip(" .,;:!?\u00bb\u00ab\u2019\u201d") + "\u2026"


def widget_samples(ident, phrases):
    """The widget's two snapshots before the app has written one (GenevaWidgets.swift,
    `EditionSamples`): Genesis 1:1 at first launch, and for the gallery Psalm 23:1 with a day of
    M'Cheyne's calendar, the same day the English gallery shows. The day's title is left empty for
    the widget to name in the edition's language."""
    bundle = bundle_dir(ident)
    index = json.load(open(os.path.join(bundle, "bible-index.json"), encoding="utf-8"))
    books = {b["id"]: b for b in index["books"]}

    def chapter_name(book):
        b = books[book]
        return b.get("chapterName") or b["name"]

    def verse(book, chapter, number):
        doc = json.load(open(os.path.join(bundle, f"bible-{book}.json"), encoding="utf-8"))
        ch = next(c for c in doc["chapters"] if c["n"] == chapter)
        return next(v for v in ch["verses"] if v["n"] == number)["o"]

    def place(book, chapter, number):
        return {"ref": {"book": book, "chapter": chapter, "verse": number},
                "title": f"{chapter_name(book)} {chapter}:{number}",
                "chapterTitle": f"{chapter_name(book)} {chapter}",
                "excerpt": excerpt(verse(book, chapter, number))}

    def snapshot(at, plan=None):
        doc = {"schemaVersion": 1, "edition": index["edition"], "theme": "night", "place": at}
        if plan:
            doc["plan"] = plan
        return doc

    readings = [("1CH", 4, True), ("REV", 9, False), ("HAG", 1, False), ("JHN", 19, False)]
    plan = {"id": "mcheyne", "name": phrases["M'Cheyne's calendar"], "dayTitle": "",
            "readings": [{"title": f"{books[b]['name']} {c}", "start": {"book": b, "chapter": c, "verse": 1}, "done": d}
                         for b, c, d in readings],
            "finishedReadings": 1373, "totalReadings": 1460, "isPaused": False, "isFinished": False}
    return {"firstLaunch": snapshot(place("GEN", 1, 1)), "sample": snapshot(place("PSA", 23, 1), plan)}


def build(ident, stringsdata):
    cfg = load(ident)
    lang = cfg["language"]
    with open(os.path.join(edition_dir(ident), "phrases.json"), encoding="utf-8") as fh:
        doc = json.load(fh)
    phrases = dict(doc["phrases"])
    with open(NOTES, encoding="utf-8") as fh:
        notes = json.load(fh)
    needed = list(notes["phrases"])
    english_only = set(notes.get("englishOnly", {}).get("phrases", []))
    widget_phrases = list(notes.get("widget", []))
    siri_needed = list(notes.get("appShortcuts", {}))
    siri = dict(doc.get("appShortcuts", {}))

    # The type sample is the edition's own text, not a translation.
    gen = json.load(open(os.path.join(bundle_dir(ident), "bible-GEN.json"), encoding="utf-8"))
    phrases[SAMPLE] = gen["chapters"][0]["verses"][0]["o"]

    problems = []
    for key in needed:
        if key not in phrases and key != SAMPLE:
            problems.append(f"phrases.json lacks: {key!r}")
    base = base_table() if os.path.exists(BASE) else []
    for name, key in base:
        if key not in phrases:
            problems.append(f"phrases.json lacks the Android string {name}: {key!r}")
    for key, value in phrases.items():
        if not value.strip():
            problems.append(f"empty translation: {key!r}")
            continue
        want, got = specs(key), specs(value)
        if sorted(want) != sorted(got):
            problems.append(f"placeholders differ: {key!r} -> {value!r}")
        # App Intents summaries ("Open ${book} ${chapter}") name their parameters this way.
        if sorted(SIRI_SPEC.findall(key)) != sorted(SIRI_SPEC.findall(value)):
            problems.append(f"parameter names differ: {key!r} -> {value!r}")
    for key in widget_phrases:
        if key not in phrases:
            problems.append(f"phrases.json lacks the widget phrase {key!r}")
    for key in siri_needed:
        value = siri.get(key, "")
        if not value.strip():
            problems.append(f"phrases.json lacks the Siri phrase {key!r} (under \"appShortcuts\")")
            continue
        if "${applicationName}" not in value:
            problems.append(f"a Siri phrase must name the app with ${{applicationName}}: {key!r} -> {value!r}")
        if sorted(SIRI_SPEC.findall(key)) != sorted(SIRI_SPEC.findall(value)):
            problems.append(f"Siri placeholders differ: {key!r} -> {value!r}")
    for key in siri:
        if key not in siri_needed:
            problems.append(f"a Siri phrase in phrases.json is not in phrases-notes.json: {key!r}")
    if stringsdata:
        files = glob.glob(os.path.join(stringsdata, "**", "*.stringsdata"), recursive=True)
        check(files, f"no .stringsdata files under {stringsdata}; build the iOS target there first")
        extracted, in_widget, in_siri = set(), set(), set()
        for f in files:
            for table, rows in json.load(open(f, encoding="utf-8")).get("tables", {}).items():
                keys = {row["key"] for row in rows}
                if table == "AppShortcuts":
                    in_siri |= keys
                    continue
                extracted |= keys
                if re.search(r"Widgets\.build", f):
                    in_widget |= keys
        in_widget = {k for k in in_widget if any(c.isalpha() for c in SPEC.sub("", k))}
        for key in sorted(in_siri - set(siri_needed)):
            problems.append(f"a Siri phrase in the code is not under \"appShortcuts\" in Editions/phrases-notes.json: {key!r}")
        for key in sorted(in_widget - set(widget_phrases)):
            problems.append(f"the widget extension shows a phrase not listed under \"widget\" in "
                            f"Editions/phrases-notes.json: {key!r}")
        # A key with no letters of its own ("%lld", "%@ %lld") is a number or a name being shown, not a phrase.
        extracted = {k for k in extracted if any(c.isalpha() for c in SPEC.sub("", k))}
        for key in sorted(extracted - set(phrases) - english_only):
            problems.append(f"the iOS code shows a phrase with no translation: {key!r} "
                            f"(translate it in phrases.json, or list it under englishOnly in Editions/phrases-notes.json)")
        print(f"iOS: {len(extracted)} phrases extracted by the compiler, {len(extracted & set(phrases))} translated, "
              f"{len(extracted & english_only)} English-only")
    check(not problems, f"{len(problems)} problems:\n  " + "\n  ".join(problems))

    state = "translated" if doc.get("reviewed") else "needs_review"
    catalog = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
    for key in sorted(phrases):
        catalog["strings"][key] = {"localizations": {lang: {"stringUnit": {"state": state, "value": phrases[key]}}}}
    write_json(os.path.join(bundle_dir(ident), "Localizable.xcstrings"), catalog)

    shortcuts = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
    for key in sorted(siri_needed):
        shortcuts["strings"][key] = {"localizations": {lang: {"stringUnit": {"state": state, "value": siri[key]}}}}
    write_json(os.path.join(bundle_dir(ident), "AppShortcuts.xcstrings"), shortcuts)

    widgets = os.path.join(edition_dir(ident), "Widgets")
    os.makedirs(widgets, exist_ok=True)
    widget_catalog = {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
    for key in sorted(widget_phrases):
        widget_catalog["strings"][key] = {"localizations": {lang: {"stringUnit": {"state": state, "value": phrases[key]}}}}
    write_json(os.path.join(widgets, "Localizable.xcstrings"), widget_catalog)
    write_json(os.path.join(widgets, "widget-samples.json"), widget_samples(ident, phrases))

    if base:
        res = os.path.join(edition_dir(ident), "android", "res", "values")
        os.makedirs(res, exist_ok=True)
        lines = ['<?xml version="1.0" encoding="utf-8"?>',
                 "<!-- Written by tools/edition_strings.py from Editions/%s/phrases.json. Do not edit by hand. -->" % ident]
        if not doc.get("reviewed"):
            lines.append("<!-- NOT YET CHECKED BY A NATIVE SPEAKER. -->")
        lines.append("<resources>")
        lines.append(f'    <string name="app_name">{to_android(cfg["android"].get("displayName") or cfg["ios"]["displayName"])}</string>')
        for name, key in base:
            lines.append(f'    <string name="{name}">{to_android(phrases[key])}</string>')
        lines.append("</resources>")
        with open(os.path.join(res, "strings.xml"), "w", encoding="utf-8", newline="\n") as fh:
            fh.write("\n".join(lines) + "\n")
    print(f"{ident}: {len(phrases)} phrases ({state}); iOS catalog written"
          + (f"; Android {len(base)} strings written" if base else "; no Android base table yet"))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("edition")
    ap.add_argument("--stringsdata", help="an iOS derived-data folder: check the phrases the compiler extracted")
    args = ap.parse_args()
    try:
        build(args.edition, args.stringsdata)
    except EditionError as exc:
        sys.exit(f"edition_strings: FAILED: {exc}")
