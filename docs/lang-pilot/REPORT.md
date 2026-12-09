# Language pilot: Italian, French and Spanish siblings of the Geneva Bible app

2026-12-08. Research and samples only. Nothing was built into an app, published or uploaded.

## Short answer

All three are buildable with what we have. A complete public-domain text exists for each, the Kokoro voice reads each one, and every printed word can be given a time from the voice model itself, so no extra aligner is needed.

| | Text to use | Voices | Word marking | Biggest catch |
|---|---|---|---|---|
| **Spanish** | Reina-Valera 1865 | 3 | Works on every verse | Kokoro speaks Spain's Spanish by default; most readers are in Latin America. A one-line switch exists (clips included). |
| **Italian** | Diodati (eBible `ita1885`) | 2 | Works on every verse | About 100 typing slips in the text to fix; old conjunctions (*perciocchè*) need a native ear. |
| **French** | David Martin 1744 | 1 | Works, with a fallback on 4.5% of verses | The dirtiest text of the three, only one voice, and 658 names and words the voice reads by English rules until given a pronunciation list. |

Easiest first: Spanish, then Italian, then French.

**Listen:** open `docs/lang-pilot/samples/listen.html`. It plays all 16 clips and marks each word as it is spoken.

**What I could not judge:** I cannot hear. Whether a voice sounds natural, and whether an old word is said right, needs a native speaker of each language. What I report below about pronunciation comes from reading the phonemes the voice was given and from a speech recogniser run on the clips.

## 1. The texts

Seven texts were downloaded and audited. Full per-text results, including every chapter whose verse count differs from English, are in `docs/lang-pilot/audit/<id>.md`.

| Text | What it really is | Books | Verses | Chapters numbered differently from the English app / from KJV | Junk left in the text | Notes and extras |
|---|---|---|---|---|---|---|
| `ita1885` (eBible) | Diodati. Its files say only "Diodati Bible 1885"; eBible's catalogue says translated 1641, revised 1821. 19th-century spelling | 66 | 31,095 | 64 / 44 | None. 11 stray spaces | 17,701 cross-references, 1,678 section headings, 116 psalm titles, 125 footnotes, all cleanly marked |
| `ItaDio` (CrossWire) | Calls itself "1649" but is the same 19th-century text (94% of verses identical to `ita1885`) | 66 | 31,102 | 40 / 0 | 353 `(H35-30)` markers, a website credit inside Revelation 22:21, psalm titles run into verse 1 | None |
| `FreBDM1744` (CrossWire) | David Martin, 1744 revision, in modernised spelling. Copied from a website | 66 | 31,166 | 107 / 94 (62 are Psalms that count the title as verse 1) | 36 book endings carry `=====` rules and "This Website is Hosted by…"; 11 digit-for-letter slips (`1’offrande`, `0r`); 23 bracketed verses | 1,247 section headings |
| `fra_fob` (eBible) | Ostervald, **edition not stated anywhere in the files**. Not the 1744 or 1867 wording; a later revision | 66 | 31,107 | 45 / 9 | 11 stray `br` tags, a few slips (`II` for `Il`) | Strong's numbers on every word |
| `FreGeneve1669` (CrossWire) | The real 1669 Geneva text in original spelling (long s, `&`) | **27, New Testament only** | 7,957 | 12 / 10 | 4 underscores | None |
| `SpaRV1865` (CrossWire) | Valera 1602 as revised in 1865, accents updated to modern rules in 2018 | 66 | 31,098 | 40 / 0 | 1,659 paragraph marks (¶), 16 brackets; 4 verses folded into the one before | 126 psalm titles, 38 notes |
| `spaRV1909` (eBible) | Reina-Valera 1909, original accents (`á`, `fué`) | 66 | 31,084 | 41 / 12 | None; psalm titles run into verse 1; 18 numbered verses left empty | Strong's numbers |

No text has encoding damage: no replacement characters, no garbled accents, all in composed form. The only oddities are three stray characters in Martin.

The English app's own text already differs from the KJV scheme in 40 chapters. Each sibling app would carry its own verse counts, so these differences only matter if the apps ever link verses to each other.

### John 3:16 in each

- `ita1885`: Perciocchè Iddio ha tanto amato il mondo, ch'egli ha dato il suo unigenito Figliuolo, acciocchè chiunque crede in lui non perisca, ma abbia vita eterna.
- `FreBDM1744`: Car Dieu a tant aimé le monde, qu’il a donné son Fils unique, afin que quiconque croit en lui ne périsse point, mais qu’il ait la vie éternelle.
- `fra_fob`: identical to Martin in this verse.
- `FreGeneve1669`: Car Dieu a tellement aimé le monde, qu’il a donné ſon Fils unique, afin que quiconque croit en lui ne periſſe point, mais qu’il ait la vie eternelle.
- `SpaRV1865`: Porque de tal manera amó Dios al mundo, que haya dado a su Hijo unigénito; para que todo aquel que en él creyere, no se pierda, mas tenga vida eterna.
- `spaRV1909`: Porque de tal manera amó Dios al mundo, que ha dado á su Hijo unigénito, para que todo aquel que en él cree, no se pierda, mas tenga vida eterna.

Psalm 23:1 and Genesis 1:1 of the three recommended texts:

- Italian: *Il Signore è il mio pastore: nulla mi mancherà.* / *Nel principio Iddio creò il cielo e la terra.* (printed `IL` and `NEL`: 1,413 verses open with a word in capitals that must be lowered)
- French: *Psaume de David. L’Eternel est mon berger, je n’aurai point de disette.* / *Au commencement DIEU créa les cieux et la terre.*
- Spanish: *Jehová es mi pastor; no me faltará.* / *En el principio creó Dios los cielos y la tierra.*

### Recommendation per language

**Italian: `ita1885`.** It and `ItaDio` are the same text, and this copy is the clean one, with headings, cross-references and psalm titles properly separated. Neither is in 17th-century spelling (7 old `h-` forms in 742,000 words), but the wording is Diodati's: *Iddio* 2,680 times, *perciocchè* 3,701, *figliuolo* 5,695. Comparing the two copies word by word turns up about 190 words that occur once in `ita1885` and never in `ItaDio`; roughly half are typing slips (`familglia`, `pardre`, `preccato`), so the other copy can be used to correct this one.

**French: `FreBDM1744` (Martin), after cleaning.** Martin is a direct revision of the French Geneva Bible and the edition is known. Every defect found is mechanical and a script can remove it, but the text came off a website and has slips a script will not find (the sample passage has one: *crut* for *cru* in John 3:18), so it needs a proofreading pass. `fra_fob` is cleaner and is the fallback, but I would not ship it until someone identifies which Ostervald revision it is; if it is the 1996 one, "public domain" rests on eBible's word alone.

**Spanish: `SpaRV1865`.** It keeps older wording than the 1909 (*haya dado*, *creyere*) and its modern accents are exactly what the voice needs: given the 1909's `á`, the phonemiser says "a acentuada" out loud, and the 1909 has 20,912 of those. Cleaning is trivial.

### Older editions, checked and ruled out

- **French 1588:** only the scan with machine-read text on archive.org (`bible_geneve_1588`); not usable without retyping. **1669:** confirmed New Testament only.
- **Spanish 1569 / 1602:** no complete clean text found. The es.wikisource pages titled "Biblia Reina-Valera 1602" are redirects to its 1909 text. Its "Biblia del oso" is a scan with about 20 pages transcribed.
- **Italian 1607:** it.wikisource has Diodati's first edition for Genesis and seven chapters of Exodus only.
- French Wikisource has an "Ostervald 1867" that looks complete. Not downloaded or audited; a third French option if Martin proves too rough.

## 2. The voices

16 clips, 11.6 minutes in all, under `docs/lang-pilot/samples/<language>/`, named `<voice>-<passage>.m4a`. Each recommended text is read by every voice Kokoro has for the language (John 3:16-21 and Psalm 23), plus two experiments on John 3.

| Language | Voices | What the checks found |
|---|---|---|
| Spanish | `ef_dora` (woman), `em_alex`, `em_santa` (men) | The recogniser wrote down all 149 words of John 3 as printed, for all three voices. In Psalm 23 it differed only on same-sounding spellings (*yerba*/hierba, *cayado*/callado). |
| Italian | `if_sara` (woman), `im_nicola` (man) | No word flagged as wrong. The recogniser wrote the old conjunctions as modern phrases that sound the same (*acciocchè* as "a ciò che"). With `if_sara` it wrote *Figliuolo* as "figiuolo" every time, and with `im_nicola` it could not make out *Avvegnachè* (Psalm 23:4); listen to those two words. |
| French | `ff_siwis` (woman), the only one | No word flagged as wrong in John 3. In Psalm 23 it wrote *je n’aurai* as "j'honorai" and *oint* as "soin"; worth a listen. |

**Words the voice gets wrong, and whether modern spelling fixes it** (found by reading the phonemes for the whole Bible in each language, not only the samples):

- **Italian, `ch'egli`:** the phonemiser spells out "ci acca". Fixed in the samples by respelling for speech only, as the English app does. **`IL`, `NEL` in capitals:** read as letters. Fixed by lowering the capitals. **55 stray single letters** (`no l` for `nol`) are read as letter names; these are typing slips in the source.
- **Italian `perciocchè`, `acciocchè`, `poichè`:** the old grave accent gives an open *e*; modern spelling (*perciocché*) gives the closed one. Modern accents would change it. A native ear should say which sounds right.
- **Spanish `á`, `é`, `ó` as words (1909 only):** read as "a acentuada". The 1865 text does not have them.
- **Spanish accent:** by default *luz* is said "luth", as in Spain. Three extra clips (`…-john3-latin-american.m4a`) feed the same voices Latin American sounds instead. Which to ship is a real choice.
- **French, 658 different words (2,759 places), mostly Hebrew names** (*Moab*, *Jonathan*, *Béthel*) and a few ordinary words (*vécut*): the phonemiser decides they are English and reads them so. Modern spelling does not help; they need a pronunciation list, the same kind of work the English app's names took.
- **French in true 1669 spelling** (`ff_siwis-john3-1669-spelling.m4a`): several words per verse go wrong (*creu* said as "creux", *tenebres* without its vowels, *eſtes* with the s sounded). Modern spelling fixes all of them. So original-spelling editions are not usable for narration even where a text exists.

## 3. Word marking

**It works without another model.** Kokoro's pipeline only returns word times for English, but the model still predicts a duration for every phoneme in any language. The phoneme string keeps the spaces between words, so adding up the durations between spaces gives each word its start and end. No aligner was downloaded.

Measured on all 16 clips (2,147 words):

- **Does every printed word get a time?** Yes. Across the whole Bible, spoken and printed words pair one to one in 100% of Spanish verses, 99.97% of Italian (8 verses differ) and 95.5% of French. French differs because the phonemiser runs some words together (*parce que* in 671 places, *tout le temps* in 57); a fallback then splits the shared time between them by length, so they still get marked, a little less exactly.
- **Do the times line up?** Between verses the clips have true silence, so the moment sound starts is known exactly. At all 96 verse starts the first word's time fell between 5 ms before and 120 ms after it (typically 20 ms after). Against the recogniser's own word times, the typical gap was 25 to 50 ms, and 90% of words were within 65 to 160 ms. A mark that is 30 ms late is not visible.
- Four verses (two Italian, two French) are too long for one pass of the model and are split at a comma; handled.

By eye and ear this still wants Seth's own look at `listen.html`; I checked it against the waveform and a recogniser, not by watching.

## 4. What building one such app would take

- **Text build.** A build script per language in the shape of `tools/build_data.py`, with the cleaning listed above. Spanish: about a day. Italian: a few days with the slip correction. French: longer, because of proofreading.
- **No study notes.** The English app's notes come from a separate Geneva notes file; none of these texts has one. A sibling is text and narration (Italian would also have cross-references and headings).
- **Voice.** Pick one per language by ear. Write the spoken-form rules (Italian `ch'`, capitals) and, for French, the 658-word pronunciation list.
- **Narration.** English is 82 hours and 1.1 GB. By the samples' pace and by text length against English: Italian 76 to 83 hours, French 72 to 87, Spanish 65 to 75; about 0.9 to 1.25 GB each. The first 13 samples (9.6 minutes of audio) took 78 seconds to make, so a whole Bible is roughly ten hours of machine time, through `heavy-run`.
- **Screens.** Neither app has a translation table: roughly 130 phrases in the iOS code and 180 in the Android code are written inline (a quick count, not a list). They would first be moved into one, then translated, with a native check.
- **Store listing.** Name, subtitle, description, keywords and screenshots in the language; privacy and support pages too (legal gate applies).
- **A name per app.** Working ideas only, to be checked by a native speaker: *Bibbia Diodati: Leggi e Ascolta*, *Bible Martin 1744 : Lire et Écouter*, *Reina-Valera 1865: Leer y Escuchar*.
- **A native listener** for an hour per language before anything ships.

## What was not verified

- Pronunciation and naturalness by ear, in any of the three languages.
- "Public domain" is each publisher's own statement (eBible, CrossWire), kept beside each download. I did not check it independently. The Spanish 2018 accent update and the Martin website copy are the two with a recent hand in them.
- Which Ostervald revision `fra_fob` is.
- How many typing slips remain in Martin beyond the ones a script can see.
- The Latin American Spanish clips use sounds the voices may have heard less in training; whether they sound as good is for a listener.
- Word times on a phone, in an app. They were checked in the audio files and on the listen page.

## Files

- `tools/lang_pilot/`: `fetch.py`, `texts.py`, `audit.py`, `passages.py`, `speak.py`, `listen_check.py`, `page.py`. Each file's first lines say how to run it.
- `data/raw/lang-pilot/<id>/`: the downloads (not tracked) with `SOURCE.txt` and the publisher's licence statement (tracked).
- `docs/lang-pilot/audit/`: one audit per text and `summary.json`.
- `docs/lang-pilot/timing/`: whole-Bible phoneme checks (`g2p-*.json`) and the clip measurements (`listen-check.json`).
- `docs/lang-pilot/samples/`: `passages.json`, word times per clip (tracked); the `.m4a` clips and `listen.html` (not tracked, rebuilt by `speak.py` and `page.py`).
