# Bundled data format (contract)

The app reads these files from one directory (the app bundle's resource root at run time, any
directory in tests). `tools/build_data.py` writes them into `Geneva/Resources/`. The Swift side
(`GenevaCore`) decodes exactly this. Change this file first if the contract has to change.

All files are UTF-8 JSON, minified, keys in the order shown.

## `bible-index.json`

```json
{
  "edition": "Geneva Bible, 1599",
  "source": "eBible.org enggnv (public domain), source files dated 2025-12-12",
  "books": [
    {
      "id": "GEN",
      "ordinal": 1,
      "name": "Genesis",
      "longName": "The First Book of Moses, called Genesis",
      "abbrev": "Gen",
      "testament": "OT",
      "verseCounts": [31, 25, 24]
    }
  ]
}
```

- `id` is the USFM book code (`GEN`, `EXO`, ... `REV`). 66 books, in canonical Protestant order.
- `ordinal` is 1...66. `testament` is `"OT"` or `"NT"`.
- `name` comes from USFM `\h`, `longName` from `\toc1`, `abbrev` from `\toc3`.
- `verseCounts[i]` is the number of verses in chapter `i + 1`.

### Keys only a sibling edition's index has

The English index has none of these, and the apps then use what is built in. A sibling edition
(docs/SIBLINGS.md) is built by `tools/edition_text.py` into `Editions/<id>/Bundle/` and may add,
after `source`:

```json
{
  "language": "es",
  "searchFold": "accents",
  "modernLetters": false,
  "ordinals": { "primera": "1", "segundo": "2" },
  "books": [
    { "id": "PSA", "...": "...", "aliases": ["sal", "salmo"], "chapterName": "Salmo" }
  ]
}
```

- `language`: the text's language code.
- `searchFold`: `"accents"` makes word search ignore accents ("jehova" finds "Jehová") and
  leaves u/v and i/j alone. Absent: the 1599 folding of v with u and j with i.
- `modernLetters`: `false` hides the "Modern letters" switch (the edition has no `m` texts).
- `ordinals`: words a reader may type before a numbered book, each mapped to `"1"`, `"2"` or
  `"3"`. Absent: the English ones ("first", "2nd", "iii").
- `aliases` on a book: what a reader may type for it in a reference search, lower case, without
  accents. When a book has this list the built-in English abbreviations are not used for it.
  The book's `name`, `abbrev` and `id` are always accepted as well.
- `chapterName` on a book: the word for one chapter where it is not the book's name
  ("Salmo 23"). Absent: "Psalm" for the Psalms, else the book's name.

## `bible-<ID>.json` (one per book, e.g. `bible-GEN.json`)

```json
{
  "id": "GEN",
  "chapters": [
    {
      "n": 1,
      "verses": [
        { "n": 1, "o": "In the beginning God created the heauen and the earth.", "m": "In the beginning God created the heaven and the earth." },
        { "n": 3, "o": "Then God said, Let there be light: And there was light." }
      ]
    }
  ]
}
```

- `o` is the 1599 text exactly as in the source, whitespace trimmed and runs of spaces collapsed.
- `m` is the same verse with modern letters (only u/v and i/j swapped). **Omitted when equal to `o`.**
- `o` and `m` always split into the same number of space-separated words, in the same order
  (the letter swap never adds, removes or joins a word). Word index `w` below relies on this.
- Verse numbers are the source's own. They are increasing within a chapter but may skip.
- A chapter may carry `"t"`, between `n` and `verses`: a title the text itself gives the chapter
  and prints above verse 1 (a psalm's superscription, `"t": "Salmo de David."`). It is shown
  under the chapter heading and spoken after it; it is not a verse, has no word times and is
  not searched. The English text has none.

## `notes-<ID>.json` (one per book; a book with no notes still gets a file with empty objects)

```json
{
  "id": "GEN",
  "argument": "Moses in effect declares three things ...",
  "chapters": {
    "1": {
      "1": [
        { "k": "a", "anchor": "beginning", "w": 2, "text": "First of all, and before any creature was, God made heaven and earth out of nothing." }
      ]
    }
  }
}
```

- `argument` is the book's introductory "Argument" where the notes give one, else omitted.
- `chapters` maps chapter number (string) to verse number (string) to the notes on that verse, in
  the order printed.
- `k` is the note's printed key (`a`, `b`, `1`, ...). `text` is plain text: no markup, scripture
  cross-references kept as readable text (`Ge 5:1`).
- `anchor` is the word or short phrase the note hangs on (from the notes' own lemma text), or
  omitted when the notes give none.
- `w` is the 0-based index of the word in this verse's text (`o`/`m` word split on single spaces)
  that the marker sits before, or omitted when no confident match exists. With no `w`, the marker
  goes at the end of the verse.
- A verse number in `chapters` always exists in the same chapter of `bible-<ID>.json`.

## Voice pack: `timing-<ID>.json` (one per book) and `<ID>-<NNN>.m4a`

A voice is a set of audio files plus, per book, one timing file. The player, the highlighting
and the page turning read only this, so another voice is another pack and no app change.
`tools/build_voice.py` generates it (speech and exact word times) from the spoken respelling that
`tools/spoken_text.py` writes; `tools/build_audio.py` is the older path that converts a downloaded
narration.

```json
{
  "id": "GEN",
  "voice": "kokoro-am_michael",
  "tracks": [
    {
      "file": "GEN-001",
      "ms": 262345,
      "verses": [
        [1, 1, 2800, [3120, 3180, 3200, 3260, 3280, 3681]]
      ]
    }
  ]
}
```

- `tracks` are in reading order. `file` is the audio file's name without its extension
  (`GEN-001.m4a` in the bundle); `ms` is its length in milliseconds. With this voice a track is
  exactly one chapter; the format does not require that.
- Each entry of `verses` is `[chapter, verse, startMs, words]`, in reading order. `startMs` is
  where to seek to start at that verse (the app seeks to 0 instead for a track's first verse, so
  the spoken chapter heading is heard). `words` is a flat list of `startMs, endMs` pairs, **one
  pair for every word of the verse** in order (the same word split as `w`: single spaces in
  `o`/`m`), so `words[2*i]` and `words[2*i+1]` time word `i`.
- Every verse of the book appears exactly once across the tracks. Times never run backwards
  within a track. The build fails if either is not true.
- Between a word's end and the next word's start nothing is spoken; the highlight stays on the
  last word spoken.

## `ATTRIBUTION.txt`

Plain text shown on the app's About screen: what each source is, where it came from, the file
names and SHA-256 of the downloads, and the licence statement each source carries (or the lack of
one for the notes).
