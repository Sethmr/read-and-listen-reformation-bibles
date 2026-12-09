# Glossary of 1599 words

Seth approved a glossary for 1.1 on 2026-12-08 ("add it"), to the proposal "Press an old word
('wot', 'sith', 'bewray') and see its plain meaning", with the standing condition that no
addition may lower the quality of an existing feature. It belongs to the English edition only:
a sibling Bible gets no glossary file and so no glossary. This file is the design: how the words
were chosen, the data, the lookup, and the screen. Built on the branch `geneva-1.1-plans-glossary`
(2026-12-09) on iOS and Android; what differs from the first design is marked "As built".

## How the words were chosen

1. **Counted from the text.** `tools/glossary_words.py` counts every word of the English text
   (14,514 forms, 783,932 words) in the "Modern letters" form with the 1599 spellings each stands
   for, into `tools/reports/glossary-words.tsv`. The 1599 text splits into the same words as the
   modern letters, so the two line up word by word.
2. **Candidates.** A machine cannot tell an old word from an old spelling here: the macOS spell
   checker passes most old words ("wot", "sith") and fails most old spellings ("citie", "sayd",
   "shalbe"), and old senses of ordinary words ("prevent", "meat", "conversation") pass any
   checker. So the candidates are the archaic words and old senses of English Bibles, drawn up
   by hand, and the text decides which stay: every form must be a word of this text, with a
   spelling-tolerant search for the 1599 forms ("noysome", "almes", "loynes", "twaine").
3. **Kept**: words and senses a reader of today would not know, and that occur. **Left out**:
   1599 spellings of ordinary words ("hee", "sayd", "citie"); words still current in the same
   sense ("tower", "leper", "vile"); the pronouns and verb endings everyone reads ("thou",
   "hath", "loveth"); names; terms whose meaning is doctrine (the glossary gives no theology);
   and words whose old and new senses are mixed in the text so that one meaning would mislead
   ("let" is "allow" in most verses and "hinder" in a few; "meet" is both "fit" and "encounter").
   Where an old sense stands in only a few verses, the entry is limited to them: "draught" is a
   privy in Matthew 15:17 and Mark 7:19 and a haul of fish in Luke 5:4 and 5:9; "earing" is
   ploughing in Genesis 45:6 and Exodus 34:21 but an earring in Job 42:11, where it has no entry.
4. **Ranked by how often they occur** (the `count` of each entry: the words of the text it
   applies to). The file lists the most frequent first: "host" (army) 599, "spake" 550, "shew"
   475, "wherefore" 382, down to the words that occur once ("yesternight", "raca").

**The result (2026-12-08):** 266 entries, covering 7,998 words of the text; 6 of them limited to
some verses; 35 verbs that inflect; 34 entries for words that occur once. 265 senses are
confirmed in Webster 1913. One is not: "fleshhook" (a fork for meat), which the dictionary has
under no headword or compound; it is marked `confirmed: false`.

## The meanings and their source

Each meaning is a few plain words in the sense the Bible text uses: no theology, no commentary.
Every sense was checked against **Webster's Revised Unabridged Dictionary (1913)**, which is in
the public domain. `tools/build_glossary.py --fetch` looked each headword up at
websters1913.com (one page a second) and keeps the text of each entry, at most 4,000 characters,
in `data/raw/webster1913/excerpts.json` (see `SOURCE.md` there); the build then runs offline. An
entry is `confirmed` when the dictionary's entry holds one of the phrases written beside it, and
the passage found is kept as `evidence`. An entry that could not be confirmed says so, with the
reason, and is still in the file: the wiring phase decides whether to show it, mark it or leave
it out (see "Before release").

## The data

`Geneva/Resources/glossary.json` (bundled with the English app only), minified, written by
`tools/build_glossary.py` from the
hand-written `data/glossary/glossary-source.tsv`:

```json
{
  "schemaVersion": 1,
  "edition": "Geneva Bible, 1599",
  "language": "en",
  "source": "Written for this app; each sense checked against Webster's Revised Unabridged Dictionary (1913, public domain).",
  "entries": [
    { "word": "wot", "meaning": "know", "forms": ["wot", "wote"], "count": 3, "inflects": true,
      "source": { "dictionary": "Webster 1913", "headword": "Wot", "confirmed": true,
                  "evidence": "Wot (?), 1st & 3d pers. sing. pres. of Wit , to know. ..." } },
    { "word": "draught", "meaning": "privy, drain", "forms": ["draught"], "count": 2,
      "verses": ["MAT 15:17", "MRK 7:19"], "source": { "...": "..." } }
  ]
}
```

- `forms`: every spelling of the word in the text, the modern-letters forms first, then the 1599
  spellings the build found beside them ("unleavened", "vnleauened"). Lower case, as the lookup
  normalizes.
- `verses`: when present, the entry applies only in these verses, and there it wins over an
  entry of the same form that has no `verses`.
- `inflects`: a verb whose other old endings may be found by taking the ending off (below).
- A file of a newer schema, or one that does not read, gives no glossary; an entry whose `verses`
  cannot be read is left out rather than shown everywhere.

It is never copied to `Editions/`: a sibling has no file and so no glossary, no marks and no
setting. Android's asset sync lists `glossary.json`, which only the English data has.

## The lookup

`Glossary.entry(for: word, in: verse)` (GenevaCore) and `Glossary.entry(word, verse)` (Kotlin):

1. The word is normalized: lower case, curly apostrophes straight, anything that is not a letter
   taken off both ends ("Wot," -> "wot", "(bewray)" -> "bewray").
2. Its forms: every spelling the text has, in both letter forms, is listed in the file, so a word
   pressed in the text is always found this way when it has an entry. In a verse an entry is
   limited to, that entry wins.
3. Inflections the list does not hold ("wotteth", "wottest", "bewrayed"), only for the 35 verbs
   marked `inflects`: the endings -edst, -eth, -est, -ed, -en, -ing, -es are taken off (keeping at
   least three letters), with a doubled last letter undone ("wott" -> "wot") or an "e" put back.
   It is off for everything else because, tried on every word of the text, it found "folding"
   as a sheepfold, "whited" as a whit, "wittes" as "to wit" and "sithes" (scythes) as "since".
   A test runs every word of the text, in both spellings, and fails if a word is found only by
   this step unless it is on a list checked by hand. The list is empty: the two words the step
   found, "faineth" (Proverbs 26:18) and "tarest" (2 Chronicles 34:27), were checked and added
   to their entries as forms.
4. Anything else: nil, and the app does nothing.

## The screen (wiring phase)

**Press a word, see its meaning, without disturbing the verse actions.** Today a long press on
a verse opens the verse menu (highlight, bookmark, copy, share, notes, listen from here). That
stays exactly as it is. The glossary adds nothing to the long press and claims no new gesture on
ordinary words.

- **Old words are marked, quietly.** A word with an entry gets a fine dotted underline in the
  secondary colour (not the gold of a note marker), drawn only when the new setting "Mark old
  words" is on (Reading settings, on by default for the English app, absent in siblings). Off,
  the page is pixel-for-pixel what it is now.
- **A tap on a marked word** shows a small popover anchored to the word: the word as printed, its
  meaning, and nothing else ("wot — know"). A tap anywhere else, a page turn or a long press
  closes it. A tap on an unmarked word does what a tap does today (show or hide the controls),
  and so does a tap on a marked word when "Mark old words" is off.
- **The long press is untouched.** It still selects the verse and opens the verse menu, wherever
  the finger lands, marked word or not. The tap target for a marked word is the word's own
  glyph box (grown to 44 pt where the line spacing allows); a tap at the page's left or right
  edge still turns the page even on a marked word, because page turning comes first.
- **Listening**: no popover opens while the voice is playing and following; the mark is still
  drawn.
- **Hit testing** uses the word index the reader already has for word marking during listening
  (the same single-space split as `Note.wordIndex`), so the word under the finger maps to the
  verse and word index without a new layout pass. Look the word up with the verse, so limited
  senses are right.
- **VoiceOver**: a verse with marked words gets a custom action per word, "Meaning of wot", that
  speaks "wot: know". The verse's own reading is unchanged.
- **Dynamic Type and themes**: the popover uses the reader's font at the reader's size, with the
  theme's colours; at least 7:1 contrast.
- **As built, the verse menu**: a tap near the page's left or right edge still turns the page, so
  the long-press verse menu lists the verse's old words and their meanings under the verse text.
  Every marked word is then reachable, wherever it falls on the page.
- **As built, the popover** uses the system's own raised surface (light or dark with the theme),
  so it never reads as part of the page; on Android a small card in the theme's surface colour.
- **A list**: an "Old words" page (as built: in Reading settings, under the switch) lists the glossary alphabetically, with
  a search field, so a reader can browse it.

## Before release

- Seth decides how unconfirmed entries are shown (the build prints them; `source.confirmed` is
  false and `source.note` says why).
- The glossary's own text is written for this app and the dictionary is public domain, so the
  About screen needs only a line: "Old word meanings checked against Webster's Revised
  Unabridged Dictionary (1913)." No network use, no data collected: the glossary is one bundled
  file.

## What exists now

| What | Where |
|---|---|
| Word counts | `tools/glossary_words.py` -> `tools/reports/glossary-words.tsv` |
| Source and build | `data/glossary/glossary-source.tsv`, `tools/build_glossary.py` -> `Geneva/Resources/glossary.json` |
| Screens, iOS | marks in `ChapterTypesetter.swift`, the tap in `ReaderHostController.swift`, `OldWordPopover.swift`, `OldWordsView.swift`, the verse menu |
| Screens, Android | marks and popup in `ui/reader/ReaderScreen.kt`, `Typeset.kt`; settings, Old words page and verse sheet in `ui/Sheets.kt` |
| Dictionary excerpts | `data/raw/webster1913/excerpts.json`, `data/raw/webster1913/SOURCE.md` |
| Core, iOS | `GenevaCore/Sources/GenevaCore/Glossary.swift`; tests `GlossaryTests.swift` |
| Core, Android | `android/app/src/main/kotlin/com/manugames/geneva/core/Glossary.kt`; tests `GlossaryTests.kt` |
