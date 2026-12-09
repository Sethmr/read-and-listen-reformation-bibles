# Pass 1: reading the notes against the 1599 scan

The machine first pass of option A in [PROOFREADING.md](../../../docs/notes-source/PROOFREADING.md).
One file per scan page, `NNN.tsv`, named by the page of the Internet Archive PDF
`english-1599-geneva-bible` (975 pages; Genesis 1 is page 7). `tools/build_notes_tcp.py` reads
these files after `../corrections.tsv`. Where both have a row for the same note and field, the
row in `corrections.tsv` wins, because it is a person's.

## Inputs for one page

- **The packet** lists every staging note whose verse may fall on the page, with its current
  text (1561 wording from A10675, or 1592 from A16102 for Revelation), and the build's flags
  (`gaps:N` is the number of illegible words, shown as "…"). It runs a little past the page at
  both ends, so some of its notes belong to the neighbouring pages.
- **The images:** the outer 26% of each side of the page in three overlapping bands at the scan's
  own 500 ppi (`NNN-L1` to `L3`, `NNN-R1` to `R3`), and the whole page small (`NNN-page`) for
  where the notes run across the foot of the page.

## What to write

One row for each lettered note printed on this page (a to z; numbers too in Revelation),
tab-separated, with the header `book chapter verse k field value checked_by scan_page`:

- **field `text`.** The value is the note as this page prints it.
  - Keep its spelling exactly: *heauen*, *vpon*, *iudgeth*, *darkenesse*, *then* for *than*.
  - Long s becomes s, and joined letters (ligatures) become plain letters.
  - "&" becomes "and", and "&c." becomes "etc.", as in the app's Bible text.
  - Join a word broken at a line end. Keep the punctuation, and keep a reference that this
    page prints inside the note itself ("Psal. 128."). Leave out a reference that the 1599
    margin prints apart from the note as a cross reference, even where the packet's 1561 text
    ends with it (Genesis 1:26 "Wisd. 2.23").
  - Leave out the key letter itself.
- **checked_by** says how the row was read:
  - `claude-p1`: every word was read on the scan.
  - `claude-p1 unsure: <words>`: some words were guessed. Name them.
  - `claude-p1 cut: <words> from 1561`: the margin is cropped or damaged, so those words
    were taken from the packet. Use the packet's word in the page's spelling only when the
    spelling can be seen in the same note or nearby.
- **Other fields**, when the page disagrees with the packet:
  - `k`: same note, another key letter. The value is the page's letter. Then write the text
    row under the new letter.
  - `verse`: the note belongs to another verse of the same chapter. The value is that verse.
  - `add`: a lettered note on the page that is not in the packet. Put its verse in the verse
    column, from where its letter stands in the Bible text, and its text in value. checked_by
    starts `claude-p1 add`.
  - `argument`: the book's ARGVMENT, if it starts on this page and the packet has an argument
    row. Leave chapter, verse and k empty, and put the whole argument in value, read in the same
    way.
  - `drop`: a staging note the page does not print (checked on the neighbouring pages too).
    The value is empty; checked_by is `claude-p1 drop: <why>`.
  - Key letters: a `k` row (and a `drop` row) names the note by its staging letter, and a text
    row by the letter the page prints, so a run of renames can come in any order.
- **Skip:**
  - "Or," variant readings;
  - cross references (\*, ‖, and the bare book-and-verse lines);
  - "Ebr." notes (marked †);
  - the chapter summaries in the body.
- **Unreadable notes.** A note that the page prints, but that cannot be read where the 1561
  text also has gaps, gets no row. List it in a comment instead, such as
  `# unreadable: GEN 1 11 h (margin torn)`. It stays flagged until a second witness is used.
- **The last line** is a comment naming the packet notes this page does not show, such as
  `# not on page: GEN 1 20 p, GEN 1 21 q`, so that a later check can confirm that the
  neighbouring page has them.

## Leaves the 1599 scan copy lacks

The scan copy has lost four leaves (Deuteronomy 31:22 to 33:17, 1 Samuel 28:25 to 31:13, Ezra 8:6
to 10:22, Jonah 4:3 to Micah 4:7). Their notes are read in the 1594 Barker printing
(Internet Archive `english-1594-geneva-breeches-bible`, images in
`data/raw/notes-source/ia-1594-pages/nNNN.jpg`) into `w1594-NNN.tsv`, NNN being that scan's
leaf. The rules are the same, except that the text is in the 1594 spelling, scan_page is
`w1594-nNNN`, and checked_by starts `claude-p1 w1594`. The importer reads these files after
the 1599 pages. `tools/notes_scan/crop_img.sh` crops those images.

## Notes running across the page

Where a chapter ends, or at the foot of a column, the notes can run the full width of the
column instead of standing in the margin. Genesis 1:28 to 1:29 and 2:24 to 2:25 (page 8) do
this. The margin bands miss such lines, so look at `NNN-page` for them and crop them at full
resolution.

`tools/build_notes_tcp.py` does not make the images. The helpers in `tools/notes_scan/` (see its
README) make the packets, bands and crops from the untracked PDF, and
`tools/notes_scan/check_page.py N` checks a finished page file.
