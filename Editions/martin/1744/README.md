# Exodus 10, 2 Chronicles and Job from the 1744 printing

CrossWire's `FreBDM1744`, the source of this edition, has Ostervald's translation in Exodus 10, all
of 2 Chronicles and all of Job (1,921 verses; `../CORRECTIONS.md` section 1). No free
transcription of Martin's own text of these chapters was found, so they were transcribed for this
app from the printed book. Done 2026-12-09 by Opus (Claude Opus 5.5). **No French speaker has read
the result.**

## The book and the scans

*La Sainte Bible, qui contient le Vieux et le Nouveau Testament, revue sur les originaux… par David
Martin. Nouvelle édition revue et corrigée par Pierre Roques.* Bâle, Jean Rodolphe Im-Hoff, 1744.
The edition the rest of this text follows.

| Copy | Where | Used as |
|---|---|---|
| Universitätsbibliothek Basel | e-rara.ch, doi:10.3931/e-rara-98421, Public Domain Mark; page photographs and ALTO OCR (pages 70-71, 402-435, 467-494 of the scan) | the text, read from the photographs |
| Google's scan (library not named) | archive.org `la-sainte-bible-traduction-par-david-martin-revue-par-pierre-roques-1744`, Public Domain Mark; 600 ppi pages and ABBYY OCR (leaves 64-65, 398-431, 463-490) | second reading where the Basel photograph is unclear; its leaf 464 (printed page 456, Job 1:15 to 3:x) is a blank placeholder, so that page rests on the Basel copy alone |

Printed pages: Exodus 10 on 56-57, 2 Chronicles on 390-423, Job on 455-482. The printed verse
numbers give every chapter exactly the verses the edition's slots expect (Job 39 runs on to Job's
first answer and Job 40 into the Leviathan, as in the rest of this text), so nothing is renumbered.

## How it was read and checked

1. **Read.** Nine readers (Claude Opus 5.5 agents, one per group of chapters) transcribed every
   verse from enlarged tiles of the Basel pages, checking the Google pages where the photograph was
   unclear, into `diplomatic.tsv`: the 1744 spelling exactly as printed (*avoit, enfans, païs, &*),
   long s written as s, cross-references, note marks, chapter summaries, running heads and
   catchwords left out, words broken at a line end joined. Each listed its doubts and the
   printer's oddities.
2. **Checked against the OCR.** Each verse was aligned with both OCRs of its pages to catch
   skipped or doubled lines at tile and page joins.
3. **Checked against a second text.** The modernised result was compared word by word with the
   Martin text on dieu-en-ligne.com, whose source and licence are not stated. That text was used
   only to find places to read again, never copied. In the end 1,719 of the 1,921 verses are word
   for word the same; in the other 202 each difference is a
   spelling convention, a name, a misprint listed below, or that site's own variant, and all but the
   conventions were read on the page. Every remaining difference that was not a known spelling convention, and
   every doubt the readers listed (185 places), was read again on the page images of both
   copies by a second reader. Of the 185 places, the transcription had the print right in 182; two letters were corrected (2 Chronicles 6:26 *Israël*, 13:2 *Guibba*), and at Job 10:11 the two copies differ (below). The same check found 13 places where the modernised spelling was wrong (accents added to names, *jugée* read as *juge*, *pèche* and a few verb forms) and those are fixed.
4. **Misprints.** The printer's evident slips, the same in both copies, are corrected in
   `modern.tsv` and listed below; everything else, including Martin's grammar where it is old
   rather than wrong, stays as printed. `diplomatic.tsv` keeps the print unchanged.

## Spelling

The rest of this text is the 1744 printing in a partly modernised spelling (*avait, enfants,
pays, et*), with some old forms kept (*Eternel* without an accent, *trape, roide, encoignûre*).
`modern.tsv` puts the transcription into that same spelling:

- **Word by word, as the rest of Martin does.** The archive.org OCR of the other 63 books was
  aligned with CrossWire's text (518,726 word pairs). A printed word the alignment saw is written
  as CrossWire writes it; where CrossWire varies, the form it uses most (*coeur*, *boeufs*).
- **The same regular changes for words it did not see**: *oi* to *ai* in the endings and in
  *connoître, paroître*; *ï* to *y* or *i*; *-ans, -ens* to *-ants, -ents*; *ü, ë* to *u, e*;
  double consonants as modern French has them; and the result checked against the rest of Martin
  and the macOS French dictionary.
- **-és or -ez.** The print writes the plural participle and the second person plural alike
  (*vous allés*, *ils sont allés*): decided by grammar (after *vous*, or heading an imperative
  clause: *-ez*), and every case read by hand.
- **Joined and hyphenated forms** as the rest of Martin writes them: *lorsque, puisque, quoique,
  aussitôt, sitôt, bienheureux, longtemps, lui-même, soixante-dix*, the inverted pronoun
  hyphenated (*as-tu, ont-ils, écoutez-moi*), *cent/cents* and *vingt/vingts* by today's rule.
- **";" before speech becomes ":"** (*dit : va*), as CrossWire does in 94% of the aligned places.
- **Names** are left as printed (*Eliphas, Hathalie, Jemima*), with no accent added to a capital E.

`spelling.tsv` lists every printed word the modernisation changed, how often, where first, and by
which rule; `decisions.tsv` lists the hand decisions made verse by verse. The tools that did this
are not in the repository; the three files are the record.

## Printer's misprints corrected

| Where | Printed (spelt as in this text) | Now |
|---|---|---|
| 2CH 1:9 | maintenanc | maintenant |
| 2CH 2:2 | qui était commis | qui étaient commis |
| 2CH 6:1 | obscuritè | obscurité |
| 2CH 6:26 | Quant les cieux | Quand les cieux |
| 2CH 6:38 | aura mené captifs | aura menés captifs |
| 2CH 16:11 | Livre des Roi de | Livre des Rois de |
| 2CH 17:19 | dans tous le pays | dans tout le pays |
| 2CH 23:14 | soit mit à mort | soit mis à mort |
| 2CH 24:12 | ouvries | ouvriers |
| 2CH 24:27 | ces choses son écrites | ces choses sont écrites |
| 2CH 27:7 | et touts ses | et tous ses |
| 2CH 29:25 | commendement | commandement |
| 2CH 30:10 | jusquà | jusqu’à |
| 2CH 31:16 | failoit | fallait |
| 2CH 31:17 | selon leurs généalogie | selon leur généalogie |
| 2CH 32:3 | les aux des fontaines qui était | les eaux des fontaines qui étaient |
| 2CH 35:17 | et il célébrèrent | et ils célébrèrent |
| 2CH 36:17 | jeûnes hommes | jeunes hommes |
| JOB 1:13 | mangoient | mangeaient |
| JOB 2:9 | Béni Dieu | Bénis Dieu |
| JOB 3:25 | cragnois | craignais |
| JOB 4:2 | émpécher | empêcher |
| JOB 5:2 | mourit | mourir |
| JOB 5:16 | éspéré | espéré |
| JOB 5:24 | dans ta tentes | dans ta tente |
| JOB 6:10 | et quelle ne m’épargne | et qu’elle ne m’épargne |
| JOB 6:11 | grands meaux | grands maux |
| JOB 6:11 | et qu’elle en est | et quelle en est |
| JOB 7:11 | lamertume | l’amertume |
| JOB 7:11 | langoisse | l’angoisse |
| JOB 8:19 | qu’elle est la joie | quelle est la joie |
| JOB 10:10 | et me m’as-tu | et ne m’as-tu |
| JOB 12:7 | ; où les oiseaux | ; ou les oiseaux |
| JOB 12:21 | il ren lâche | il rend lâche |
| JOB 13:20 | devant face | devant ta face |
| JOB 14:11 | et un rivière | et une rivière |
| JOB 14:17 | Mes pèches | Mes péchés |
| JOB 19:23 | fussent écrit ! | fussent écrits ! |
| JOB 22:18 | de biens, Que le | de biens. Que le |
| JOB 27:6 | réprochera | reprochera |
| JOB 29:8 | le vieillards | les vieillards |
| JOB 33:24 | Garanti-le | Garantis-le |
| JOB 37:9 | vien du fond | vient du fond |
| JOB 38:26 | désert ou il | désert où il |
| JOB 38:28 | ? où qui est-ce | ? ou qui est-ce |

## Doubts for a French reader

None of these changes the sense much, but a French reader should look at them first.

- **Job 12:21** is printed *il ren lâche* in both copies. Read as *il rend lâche* (the misprint table
  above); *rends* would also be possible.
- **Job 10:11** the Basel copy prints *revétu*, the Google copy *revêtu*. Either way the text has
  *revêtu*.
- **2 Chronicles 6:26** the diaeresis of *Israël* is faint in both copies; **13:2** *Guibba*, the second
  *b* weak in the Basel copy and clear in Google's.
- **Kept as printed, though they read oddly:** 2 Chronicles 36:12 *Et fit ce qui déplaît* (no
  subject); 2 Chronicles 16:5, Job 19:26, 20:4, 20:6, 21:11 and 21:29 end with a comma; Job 24:13
  *ceux qui l'opposent à la lumière*; Job 24:25 ends with a full stop, not a question mark; Job 9:33
  *personne qui prît connaissance*; the second person singular *mettes, étonnes, tires,
  affectionnes* (Job 7, 13, 14).
- **Names** are as printed, so they are not always spelt as in the other books of this text
  (*Mispa* at 2 Chronicles 20:24 but *Mitspa* elsewhere, *Béer-sebah* and *Beersébah*, *Nécò*,
  *Hets-jonguéber*). Where a hyphen fell at a line end (*Hets-jonguéber*, *Béer-sebah*) the print
  cannot say whether the name is hyphenated; it is kept.
- **-és or -ez** was decided by grammar, and the places where the alignment with the rest of Martin
  disagreed were read by hand; *decisions.tsv* lists those changed verse by verse.
