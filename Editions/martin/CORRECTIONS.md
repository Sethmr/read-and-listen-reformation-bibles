# Bible Martin 1744: every change made to the source text

Written 2026-12-08 by Opus (Claude Opus 5.5) from `Editions/martin/edition.json`, which is the source of truth: the build applies exactly what is listed there. No French speaker has checked any of it.

Source: CrossWire SWORD module `FreBDM1744` version 2.0 (2021-02-17), SHA-256 `96fe27fb3e8ee0ba4ffa2b747d1848ca2411258767ee410c7393563446045628`, copied by CrossWire from earnestlycontending.com.

## 1. What the source is not, and what replaces it

**Exodus 10, all of 2 Chronicles (822 verses) and all of Job (1,070 verses) are not Martin in the source.** Every one of those 1,921 verses is identical, after spacing and apostrophes, to the Ostervald text eBible publishes as `fra_fob` (they also carry its typography: `Éternel` with an accent, `œ`, lower-case `roi` and `prophète`, straight quotation marks in Job). No other book is more than 15% identical to `fra_fob`. Version 1.0 kept them and said so in each chapter (Seth, 2026-12-09).

**From 1.0.1 those 79 chapters are Martin's own text,** transcribed for this app from the 1744 printing and read by the build from `1744/modern.tsv` (`edition.json` `supplement`); the source's text for them is not used. How the transcription was made and checked, the printer's misprints corrected in it, and how its spelling was brought into line with the rest of this text: `1744/README.md`. The cleaning rules below apply to it as to the rest, and no hand correction below touches it.

## 2. Cleaning rules (applied to every verse)

| Rule | Places | First at |
|---|---|---|
| strip `[`: square brackets round words the translators supplied (opening) | 23 | |
| strip `]`: the same (closing) | 23 | |
| strip `µ`: a stray micro sign (1 Kings 7:39) | 1 | |
| website rule lines (=====) at 36 book endings | 36 | ECC 12:16 |
| "Retournez au Début" links at chapter endings | 112 | 2KI 25:30 |
| "This Website is Hosted by…" lines (0 left: each comes after a "Retournez au Début" link, which the rule above cuts to the end of the verse) | 0 |  |
| the subscription after 2 Timothy 4:22 | 1 | 2TI 4:22 |
| the subscription after Titus 3:15 | 1 | TIT 3:15 |
| a stray control character (U+0096) for the hyphen in Jésus-Christ | 1 | 1CO 2:2 |
| straight apostrophes made curly | 65 | 2PE 1:7 |
| a space left after a hyphen by line wrapping (quatre- vingt, vas- tu) | 370 | GEN 5:17 |
| a space left before a hyphen | 1 | ACT 7:2 |
| a space added before ; : ! ? where the typist left none | 197 | GEN 14:16 |
| a missing apostrophe of elision restored (qu il, d eau, n ai) | 43 | GEN 30:1 |
| a space after an opening parenthesis | 7 | 1CH 1:12 |
| a space before a closing parenthesis | 4 | 1SA 14:18 |

Then the build's `french-spacing` rule puts a narrow no-break space before ; : ! ? » and after «, and takes the space out before , and .

## 3. Hand corrections

93 corrections, each of which must find its text exactly once (a stale one stops the build). Found by the macOS French spell checker run over all 22,884 distinct words, a search for words one letter away from a much commoner word in Martin's own text, and searches for split, glued and mis-capitalised words; each candidate was read in context and compared with Ostervald (`fra_fob`) at the same reference. Martin's old words and old spellings were left alone (*avint, siége, côteaux, poëtes, meuriers, fauxbourgs, bouveaux, pesnes, tû, remène, viandis, dixme, hérault*), and so were the names: about 1,100 rare names the spell checker does not know were not proofread beyond the one-letter search.

| Reference | Was | Now | Why |
|---|---|---|---|
| EXO 35:21 | `1’offrande` | `l’offrande` | digit 1 for the letter l; Ostervald: l'offrande |
| 1SA 9:9 | `0r c’était` | `Or c’était` | digit 0 for the letter O |
| 1SA 11:13 | `0n ne fera` | `On ne fera` | digit 0 for the letter O |
| PSA 136:17 | `I1 a frappé` | `Il a frappé` | digit 1 for the letter l |
| JER 39:18 | `dit 1’Eternel` | `dit l’Eternel` | digit 1 for the letter l |
| MRK 1:15 | `1’Evangile` | `l’Evangile` | digit 1 for the letter l |
| ACT 8:9 | `peup1e` | `peuple` | digit 1 for the letter l |
| 1CO 3:15 | `1’oeuvre` | `l’oeuvre` | digit 1 for the letter l |
| HEB 10:7 | `voic1` | `voici` | digit 1 for the letter i |
| HEB 13:8 | `aujourd’hu1` | `aujourd’hui` | digit 1 for the letter i |
| PSA 102:1 | `l’Eternel. 2.Eternel` | `l’Eternel. Eternel` | the verse number "2." left inside the text where the website ran the title and the first verse together; numbering left as the source has it |
| MAT 23:34 | `et +vous` | `et vous` | stray plus sign |
| REV 3:15 | `¨ô si` | ` ô si` | stray diaeresis in place of the space before ô |
| DEU 24:8 | `commandé..` | `commandé.` | doubled full stop |
| 1CH 5:8 | `Necò` | `Nébo` | "Necò" occurs nowhere else; Martin spells the town Nébo 11 times elsewhere; Ostervald: Nébo; KJV: Nebo |
| 1CH 8:12 | `Onò` | `Ono` | "Onò" occurs nowhere else; Martin has Ono 4 times; Ostervald: Ono |
| HAG 1:2 | `l’Erternel` | `l’Eternel` | letter r doubled into the word; "Eternel" 6,438 times elsewhere |
| HAG 1:2 | `ecore` | `encore` | missing n |
| HAG 1:5 | `Maintenat` | `Maintenant` | missing n |
| HAG 1:9 | `desssus` | `dessus` | tripled s |
| NUM 30:16 | `après gu’il` | `après qu’il` | g for q |
| ACT 10:34 | `que DIeu` | `que Dieu` | capital I for i |
| 2CO 4:2 | `de Dieul` | `de Dieu` | stray l after the word |
| LUK 23:3 | `ss-tu` | `Es-tu` | "ss" for "Es"; Ostervald: Es-tu |
| ACT 16:28 | `Mals Paul` | `Mais Paul` | l for i |
| NUM 4:37 | `semon le commandement` | `selon le commandement` | m for l; Ostervald has "suivant" in another wording, Martin uses "selon le commandement" throughout |
| REV 3:9 | `ceux dela Synagogue` | `ceux de la Synagogue` | missing space |
| GEN 29:12 | `frére` | `frère` | wrong accent |
| 3JN 1:1 | `leque j’aime` | `lequel j’aime` | missing l |
| ACT 16:14 | `nous ouit` | `nous ouït` | missing diaeresis; "ouït" 14 times elsewhere |
| ACT 4:20 | `vues et ouies` | `vues et ouïes` | missing diaeresis; "ouïes" 12 times elsewhere |
| DEU 3:29 | `vis à viss` | `vis à vis` | doubled s |
| ACT 28:6 | `aucn mal` | `aucun mal` | missing u |
| ISA 48:20 | `Bapylone` | `Babylone` | p for b |
| EZK 48:18 | `du côlé` | `du côté` | l for t |
| EZK 48:18 | `sanctitiée` | `sanctifiée` | t for f |
| ACT 12:20 | `Chambel-lan` | `Chambellan` | line-break hyphen left inside the word |
| ACT 17:31 | `cer-taine` | `certaine` | line-break hyphen left inside the word |
| ACT 13:41 | `quel-qu’un` | `quelqu’un` | line-break hyphen left inside the word |
| 1SA 11:4 | `Guib-ha` | `Guibha` | line-break hyphen left inside the name; "Guibha" 37 times elsewhere |
| PSA 137:4 | `d’étrangèrs` | `d’étrangers` | stray accent |
| ISA 7:13 | `ecoutez maintenant` | `Ecoutez maintenant` | lower-case e without its accent at the head of the speech; Martin prints a capital E without accent (Ecoutez) elsewhere |
| LAM 3:61 | `leur opprobe` | `leur opprobre` | missing r |
| JER 49:28 | `Nébucanetsar` | `Nébucadnetsar` | missing d; "Nébucadnetsar" 86 times elsewhere |
| NUM 31:6 | `d’Eiéazar` | `d’Eléazar` | i for l; "Eléazar" 71 times elsewhere |
| 1SA 18:12 | `rétiré` | `retiré` | stray accent |
| JER 52:16 | `l’hôlel` | `l’hôtel` | l for t; Martin's title is "prévôt de l’hôtel" elsewhere in this chapter |
| NEH 12:36 | `Esdras le cribe` | `Esdras le scribe` | missing s |
| ACT 17:26 | `halbiter` | `habiter` | stray l |
| NAM 1:9 | `retounera` | `retournera` | missing r |
| EXO 1:4 | `Nephtali` | `Nephthali` | missing h; "Nephthali" 51 times elsewhere, this spelling nowhere else |
| 1SA 25:29 | `faisseau` | `faisceau` | s for c; Ostervald: faisceau |
| JAS 1:20 | `n’acccomplit` | `n’accomplit` | tripled c |
| NAM 2:4 | `couront` | `courront` | missing r |
| ACT 27:1 | `Légionappelée` | `Légion appelée` | missing space |
| ACT 28:7 | `possesions` | `possessions` | missing s |
| ISA 42:1 | `manifestra` | `manifestera` | missing e |
| 2KI 15:29 | `Roi des. Assyriens` | `Roi des Assyriens` | stray full stop |
| NUM 26:16 | `deHéri` | `de Héri` | missing space |
| NEH 7:45 | `enfantsde` | `enfants de` | missing space |
| ZEC 14:5 | `vous vous enfuites` | `vous vous enfuîtes` | missing circumflex (passé simple) |
| ISA 32:14 | `inacceccibles` | `inaccessibles` | c for s twice |
| ISA 49:7 | `dit lesernel` | `dit l’Eternel` | "lesernel" for "l’Eternel"; Ostervald: l'Éternel |
| 1CH 4:28 | `Hatsar-stuhal` | `Hatsar-suhal` | stray t; Martin spells the town Hatsar-suhal in Jos 15:28 and 19:3 |
| MRK 14:65 | `souffets` | `soufflets` | missing l |
| MIC 7:11 | `tempslà` | `temps-là` | missing hyphen |
| EZR 2:58 | `vingtdouze` | `vingt-douze` | missing hyphen |
| ISA 46:8 | `voustransgresseurs` | `vous transgresseurs` | missing space |
| PSA 119:17 | `que.je vive` | `que je vive` | stray full stop |
| 1KI 22:22 | `l’Eterneldit` | `l’Eternel dit` | missing space |
| 2KI 2:24 | `Eliséeregarda` | `Elisée regarda` | missing space |
| 2KI 25:23 | `savoirIsmaël` | `savoir Ismaël` | missing space |
| COL 4:7 | `notreSeigneur` | `notre Seigneur` | missing space |
| EZK 48:11 | `autresLévites` | `autres Lévites` | missing space |
| NAM 1:2 | `LeDieu` | `Le Dieu` | missing space |
| PSA 95:3 | `Dieu Fortet grand` | `Dieu Fort et grand` | missing space |
| EXO 14:15 | `mArchent` | `marchent` | stray capital A (as if "arche" had been capitalised by a search-and-replace) |
| EXO 18:20 | `mArcher` | `marcher` | stray capital A (same) |
| EXO 21:19 | `mArche` | `marche` | stray capital A (same) |
| EXO 23:23 | `mArchera` | `marchera` | stray capital A (same) |
| HEB 9:5 | `gLoire` | `gloire` | stray capital L |
| JER 22:11 | `iI n’y` | `il n’y` | capital I for l |
| EZK 7:20 | `II avait` | `Il avait` | capital I for l |
| LEV 19:6 | `II se mangera` | `Il se mangera` | capital I for l |
| NUM 9:14 | `II y aura` | `Il y aura` | capital I for l |
| PRO 16:25 | `II y a` | `Il y a` | capital I for l |
| GEN 29:8 | `ait oté` | `ait ôté` | missing circumflex; "ôté" 47 times elsewhere |
| GEN 30:15 | `m’avoir oté` | `m’avoir ôté` | missing circumflex |
| GEN 30:15 | `m’otes` | `m’ôtes` | missing circumflex |
| GEN 37:21 | `otons` | `ôtons` | missing circumflex |
| GEN 31:16 | `otées` | `ôtées` | missing circumflex |
| PSA 133:1 | `Voici, oh` | `Cantique de Mahaloth, de David. Voici, oh` | the psalm's title was lost from verse 1: the source holds it only, scrambled ("Cantique de serviteur, rends-moi Mahaloth, de David."), in the chapter-heading slot the reader drops; restored in the form Martin gives the other Mahaloth psalms of David (122:1, 124:1, 131:1) |
| GEN 30:23 | `a oté mon` | `a ôté mon` | missing circumflex |

## 4. Doubtful readings left as they are

| Reference | Text | Doubt |
|---|---|---|
| 2 Sam 15:31 | *assoli le conseil d'Achithophel* | Probably *assoti* (make foolish); not changed without a printed Martin. |
| Zeph 2:14 | *logeront dans ses porteaux* | Not a known word; perhaps *portaux*. Ostervald has another wording. |
| 2 Cor 4:16 | *notre homme extérieur déchée* | Perhaps *déchoie*. |
| Rom 16:25 | *le mystère qui a été tû* | Old spelling of *tu* (past participle of *taire*); left. |
| John 3:18 | (the pilot's *crut* for *cru*) | Real-word slips like this cannot be found by the methods above. |

## 5. Numbering left as the source has it

- Calvin versification: 62 psalms count the title as verse 1.
- Psalm 69: verse 1 is the title, verse 2 holds the first two verses, slot 37 is empty.
- Psalm 102: the title and the first verse are one verse (a stray *2.* between them is removed), slot 29 empty. Psalms 108 and 140 likewise put the title in verse 1, slot 14 empty.
- The SWORD reader's one complaint (the chapter tag of Haggai 1 says `Hag.2`) is a mislabel only: the slot holds Haggai 1. Listed under `source.knownProblems`.

## 6. Not done

- No French speaker has read the text, the corrections or the doubts.
- The chapter summaries (54) and section headings (1,247) the website added are dropped by the reader, as for every edition.
