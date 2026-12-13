# Sibling apps: one codebase, one Bible per app

Seth, 2026-12-08: "I was thinking of 1 app per language". Each sibling carries its language's own
Reformation-era Bible, not a translation of the Geneva. The first sibling is Spanish,
Reina-Valera 1865. This file is the design (what is shared, what is per app, and why) and the
recipe (the steps to add the next Bible, with the commands). Italian (Diodati) and French
(David Martin) follow the recipe; what is special to each is in "Notes for the next two".

## Words used here

- **Edition**: one Bible as one app. It has a short id used everywhere: the folder name, the
  Android flavor, the scripts' first argument. `geneva` is the English app; `reinavalera` is the
  first sibling. Use `diodati` for Italian and `martin` for French.
- **Shared code**: everything under `Geneva/` (iOS), `GenevaCore/` and `android/app/src/main/`.

## The rule that shapes everything

The English app must not change: bundle id `com.manugames.geneva`, the saved-data format, the
files in its bundle, its tests, its version. So nothing English moves. `Geneva/Resources/` stays
where it is, `tools/build_data.py` and `tools/build_voice.py` are not touched, and every change to
shared code is one of two kinds:

1. A phrase that was written in the code is now looked up in a string table. The English app
   has no table on iOS and the English table on Android, so it shows the same phrase as before.
2. A fact that was fixed in the code (the word "Psalm", the list of book abbreviations, the
   letter folding in search) can now be given by the edition's data. The English data gives none
   of them, so the English app takes the same built-in values as before.

## Where an edition lives

```
Editions/
  phrases-notes.json      Every interface phrase with a note on where it appears (the translator's brief).
  <id>/
    edition.json          The language configuration: source, cleaning, names, voice, ids. Not bundled.
    phrases.json          The interface in this language: {English phrase: translation}.
    Bundle/               Everything the iOS target bundles for this edition.
      bible-index.json, bible-<ID>.json, ATTRIBUTION.txt   written by tools/edition_text.py (tracked)
      timing-<ID>.json                                     written by tools/edition_voice.py (tracked)
      Audio/<ID>-<NNN>.m4a                                 written by tools/edition_voice.py (not tracked)
      Localizable.xcstrings                                written by tools/edition_strings.py
      AppIcon.icon/                                        written by tools/make_app_icon.swift
      NowPlayingArtwork.png                                written by tools/make_app_icon.swift
    android/
      res/values/strings.xml                               written by tools/edition_strings.py
      res/drawable/ic_launcher_*.xml                       written by tools/make_app_icon.swift
      assets/data/ATTRIBUTION.txt                          written by tools/edition_text.py
```

The English app's data stays in `Geneva/Resources/`; it has no `Editions/geneva/` folder.
Nothing under `Bundle/` or `android/` is edited by hand: change `edition.json` or `phrases.json`
and run the script again.

## iOS: one target per app

`Geneva.xcodeproj` has one app target per edition (`Geneva`, `ReinaValera`). A target is the
smallest thing in Xcode that can have its own bundle id, name, icon, version and file list, and a
second target leaves the `Geneva` target's settings untouched.

- The sibling target takes the `Geneva/` folder (all the code) **except** `Geneva/Resources/` and
  `Geneva/AppIcon.icon`, and takes `Editions/<id>/Bundle/` instead. Both are
  file-system-synchronized groups, so a new source file still joins every app without editing the
  project file. The English files are left out by the target's `EXCLUDED_SOURCE_FILE_NAMES`
  (`$(SRCROOT)/Geneva/Resources/*`, `…/*/*`, `$(SRCROOT)/Geneva/AppIcon.icon`). Found by building
  on 2026-12-08: naming the `Resources` folder in the group's membership exceptions does not leave
  its files out, and the `*` in a pattern does not cross a slash, so a third level of folders
  under `Geneva/Resources` would need a third pattern.
- Its own build settings: `PRODUCT_BUNDLE_IDENTIFIER`, `INFOPLIST_KEY_CFBundleDisplayName`,
  `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, `DEVELOPMENT_LANGUAGE` (the app's language).
  `Config/Info.plist` and `Config/Geneva.entitlements` are shared: the iCloud key-value store id
  is built from the bundle id, so each app gets its own store.
- `GenevaCore` is one package linked by every target.

## Android: one product flavor per app

`android/app/build.gradle.kts` has a flavor dimension `edition` with one flavor per app, listed in
`editions` at the top of the file. The flavor sets the `applicationId` and version, takes its
Bible data from `Editions/<id>/Bundle/` (the `geneva` flavor keeps `Geneva/Resources/`), and lays
`Editions/<id>/android/res` and `assets` over `src/main`, so the edition's strings, icon and
credits win. The code namespace stays `com.manugames.geneva` for every flavor.

The cost to the English app is a change of task names, not of output: `assembleDebug` became
`assembleGenevaDebug`, `testDebugUnitTest` became `testGenevaDebugUnitTest`, and the release
bundle is `packageGenevaReleaseBundle`. `android/tools/bundle_release.sh` takes the edition
(default `geneva`) and writes `app/build/outputs/bundle/<id>Release/app-<id>-release.aab`.
`android/tools/check_bundle.py` checks a bundle of any edition against that edition's own data
(its books, timing files and recordings, its Bible's name, its application id in the launcher
shortcuts, the narration packs' sizes against its `narration-sizes.json`);
`android/tools/check_bundle_selftest.py` proves each check fails on broken input.

The two narration asset packs (`narration_ot`, `narration_nt`) are shared modules whose files are
links made by `android/tools/link_audio.sh <id>`. They hold whichever edition was linked last, so
a release bundle is made for one edition at a time (`bundle_release.sh` links first).

The packs are **on-demand** for every edition (docs/NARRATION_DOWNLOAD.md, "Android"): a store
install has no audio, and the app offers the narration on first launch, stating its size, and
downloads it through Google Play only on the reader's yes. The size comes from
`data/narration-sizes.json`, which the Gradle task `narrationSizes<Edition>` writes from that
edition's `Audio/` folder and timing files at build time (or copies from the edition's committed
`narration-sizes.json` when the audio is not on the Mac). The card's phrases are in every
edition's `phrases.json` like any other. A debug APK still carries its sample chapters inside it
and never offers the download; `-Pgeneva.debugAudio=false` builds one without them.

## What is per app, and where it is set

| Thing | Where | English app |
|---|---|---|
| Text, verse numbering | `Editions/<id>/Bundle/bible-*.json`, from `tools/edition_text.py` | `Geneva/Resources/`, `tools/build_data.py` |
| Edition name ("Reina-Valera 1865"): citations, lock screen, shared notes | `edition` in `bible-index.json` | same key |
| Book names, long names, abbreviations | `bible-index.json` | same keys |
| Abbreviations accepted in search ("jn", "sal", "1 co"), ordinal words ("primera") | `aliases` on each book and `ordinals` in `bible-index.json` | absent: the built-in English lists |
| The word for one psalm ("Salmo 23") | `chapterName` on the Psalms book | absent: "Psalm" |
| Psalm titles ("Salmo de David.") | `t` on a chapter in `bible-<ID>.json`: set under the heading, spoken after it | absent |
| Search folding | `searchFold: "accents"` in `bible-index.json` (á finds a; u/v and i/j are separate letters) | absent: the 1599 u/v and i/j folding |
| "Modern letters" switch | hidden when `modernLetters` is `false` in `bible-index.json` | absent: shown |
| Geneva marginal notes | present only when `notes-*.json` files are bundled | Debug only, as before |
| Narration and word times | `Editions/<id>/Bundle/Audio/`, `timing-*.json`, from `tools/edition_voice.py` | `tools/build_voice.py` |
| Credits on the About screen | `ATTRIBUTION.txt`, from `attribution` in `edition.json` | `tools/build_data.py` |
| Interface language | `Editions/<id>/phrases.json` | the phrases in the code (iOS), `src/main/res/values/strings.xml` (Android) |
| App name under the icon | target build setting / flavor `app_name` (`ios.displayName` in `edition.json`) | "Geneva" |
| Icon | `Editions/<id>/Bundle/AppIcon.icon`, `Editions/<id>/android/res/drawable/` | `Geneva/AppIcon.icon` |
| Bundle id, application id, version | target build settings / the `editions` list in `build.gradle.kts` | unchanged |

Everything else is shared: the reader, pagination, listening and word marking, search, saved
items and their file format, settings, themes, accessibility, the debug launch arguments. The
new optional data keys are specified in `docs/DATA_FORMAT.md`.

## One interface language per app

A sibling shows its own language whatever the phone is set to: the Spanish app is in Spanish on
an English phone. Each app carries exactly one language and so the stores list exactly one.

- **One translation file.** `Editions/<id>/phrases.json` maps each English phrase to its
  translation. A phrase is keyed the way Xcode keys it: the English text, with `%@` where text is
  put in and `%lld` where a whole number is. `tools/edition_strings.py <id>` writes both
  platforms' tables from it and fails if a phrase is missing or its placeholders differ.
- **iOS.** The phrases stay in the code in English, as Apple's string catalogs expect (English
  is the catalog's source language and the phrase is its own key). `Text("…")` and the other
  SwiftUI controls look a literal up by themselves; anything built as a `String` uses
  `String(localized:)`. Phrases held in `GenevaCore` (the names of themes and settings, the
  listening problems) go through `phrase(_:)`, which looks in the app's table, so the package
  needs no resources of its own. The sibling's `Localizable.xcstrings` compiles to one `.lproj`,
  which is what makes the app single-language. The English target has no table and shows the
  phrases as written.
- **Android.** `src/main/res/values/strings.xml` holds every phrase in English, and the code
  reads them through `str(R.string.…)` (`ui/Labels.kt`). A flavor's `values/strings.xml` replaces
  them all. Because it replaces the default values (it is not a `values-es` folder), the app does
  not follow the phone's language.
- **English-only phrases.** The Geneva notes screens and the "Modern letters" switch exist only
  in the English app. Their phrases are listed under `englishOnly` in
  `Editions/phrases-notes.json` (iOS) or marked `translatable="false"` (Android) and are not
  translated.
- **Counted phrases** ("1 verse", "12 verses") are two separate entries, singular and plural.
  That is right for English, Spanish and Italian, and close for French, which also uses the
  singular for zero. A language with more plural forms would need the catalog's plural variations.
- **The sample line in Reading settings** is the edition's own Genesis 1:1, put in by the script.

Translations are not written by the model that writes the code (Seth's standing rule). An Opus
agent produces them. Until a native speaker has read them, `phrases.json` says
`"reviewed": false`, every catalog entry carries the state `needs_review`, and the Android file
opens with a comment saying so.

## The data pipeline

Scripts in `tools/`, each taking the edition id, each safe to run again, none touching English
files:

| Script | What it does |
|---|---|
| `edition_text.py <id>` | Reads the download named in `edition.json` (through the pilot's readers in `tools/lang_pilot/texts.py`: a CrossWire SWORD zip or an eBible USFM zip, read in memory, nothing unpacked or run), cleans it by the rules in `edition.json`, writes the index, the 66 book files and the credits. Checks the download's SHA-256 and the expected counts; exits 1 on any difference; the same bytes every run. Report: `tools/reports/<id>/text.txt`. |
| `edition_voice.py <id> check` | No audio. Phonemises every verse as it would be spoken and lists what a listener would trip on. Report: `tools/reports/<id>/voice-check.json`. |
| `edition_voice.py <id> speak` | Speaks each chapter with the Kokoro voice in `edition.json`. Word times come from the model's own phoneme durations (Kokoro's pipeline returns word times only for English). A chapter whose spoken text has not changed is skipped, so the run can be stopped and started again. |
| `edition_voice.py <id> assemble --audio` | Adds the pauses, sets the loudness, encodes (HE-AAC, 32 kbit/s), writes `timing-<ID>.json`. Fails if a verse is missing or a printed word has no time. A book gets a timing file only when all its chapters are spoken. |
| `edition_strings.py <id>` | Writes the iOS catalog and the Android strings from `phrases.json`. |

Each edition keeps its own verse numbering; no edition's verses are linked to another's. A verse
slot the source leaves empty is left out and the numbers skip (the apps already allow that).
No sibling ships study notes: the pipeline writes no `notes-*.json`, and the app hides every notes
control when those files are absent, as the English store build does.

---

# The recipe: adding the next Bible

Worked through once for `reinavalera`. `<id>` below is the new edition's id, `<Target>` its Xcode
target name (`Diodati`), `<lang>` its language code. Steps marked **mechanical** need no
decisions; steps marked **judgement** say what to decide and how to check it.

Rules that bind (from Seth and this repo): simulator and emulator builds only; no bundle id
registered, no store record, no upload without Seth's yes and the `legal-gate` skill; heavy
builds (`xcodebuild`, Gradle) only through `$HEAVY_RUN` in
the background; one Android emulator at a time under `/tmp/tideward-android-emulator.lock`,
audio off; commits carry no attribution lines; the English app's version and tests are not
changed; every word in the new language comes from an Opus agent and is marked unchecked.

## 0. Read first

`docs/lang-pilot/REPORT.md` (which text, which voice, what is wrong with each) and
`docs/lang-pilot/audit/<source>.md` (the audit of the text you will import). Run
`cd GenevaCore && swift test` and `./gradlew :app:testGenevaDebugUnitTest` (both through
`heavy-run`) before you change anything, so a failure later is known to be yours.

## 1. The source (mechanical)

The pilot downloaded the three recommended texts into `data/raw/lang-pilot/<source>/`
(`ita1885`, `FreBDM1744`, `SpaRV1865`; the zips are not tracked, `SOURCE.txt` and the licence
statement are). If the zip is missing, `python3 -I tools/lang_pilot/fetch.py` downloads them all
again. Take the SHA-256 from `SOURCE.txt`. A source the pilot did not read needs one line in
`tools/lang_pilot/texts.py` (`EBIBLE` or `SWORD`).

## 2. `Editions/<id>/edition.json` (judgement, with Opus)

Copy `Editions/reinavalera/edition.json` and change every value. The keys:

| Key | What |
|---|---|
| `id`, `language`, `edition` | The id; the language code; the Bible's name as cited ("Reina-Valera 1865"). |
| `source.module`, `source.sha256`, `source.line` | The pilot's source id; the zip's SHA-256; one line shown nowhere but kept in the index. |
| `source.knownProblems` | Optional. Exact lines of problems the reader reports that you checked in the raw source and found harmless (French: one mislabelled chapter tag in Haggai). The build stops on any problem not listed, and on a listed one that no longer occurs. Say in the commit what you checked. |
| `expect` | Books, chapters and verses the build must find. Run the build once with a guess, read the counts it reports, check them against the audit, then write them here. |
| `clean.strip` | Literal strings taken out of every verse (Spanish: `¶`, `[`, `]`). |
| `clean.replace` | `[pattern, replacement]` regular expressions, applied in order. |
| `clean.rules` | Any of `no-space-before-punctuation`, `french-spacing`, `lower-drop-caps` (the last needs `clean.smallWords`, the short words that go fully to lower case). These are the pilot's cleaning steps under names. |
| `clean.allowedCharacters` | Characters to allow beyond letters, digits and ordinary punctuation. The build stops on any other character and names the first verse it is in: decide for each whether to strip it or allow it. |
| `psalmTitles` | `chapter` (kept apart as the chapter's title; use when the source marks titles), `verse1` (run into verse 1) or `drop`. It governs every title the reader finds, not only psalms: from an eBible source the reader also takes text printed above a chapter's first verse, or after a heading just before the next chapter number, as that chapter's title (Diodati's "Il carico di Damasco" over Isaiah 17). The report lists each title outside the Psalms: read them. |
| `chapterTitles` | Optional. Titles the reader cannot find because the source marks them as section headings, which are dropped: `{"ISA 15": "Il carico di Moab."}`. Kept as chapter titles whatever `psalmTitles` says; refused where the source already gives a title. |
| `fixes` | Typing slips: `{"ref": "GEN 1:1", "find": "…", "replace": "…"}`. Each must find its text exactly once, so a stale fix stops the build. Verse 0 is the chapter's title (`"PSA 88:0"`). |
| `index.searchFold`, `index.modernLetters`, `index.ordinals` | `"accents"`; `false`; the words typed before a numbered book, from Opus. |
| `books` | For each of the 66 USFM codes in order: `name`, `abbrev`, `aliases` (what a reader types in search), `spoken` (how the narrator says a numbered book; omit when it is the name), and on `PSA` `chapterName`. `longName` is taken from the source's own book title unless given here. From Opus. |
| `voice` | `voice` (Kokoro voice), `langCode` (Kokoro's letter: `e` Spanish, `i` Italian, `f` French), `sounds` (the espeak language: `es`, `es-419`, `it`, `fr-fr`), `speed`. |
| `spoken.headings` | What the narrator says at the head of a chapter: `chapter`, `singleChapter`, `psalm`, with `{book}` and `{n}`. From Opus. |
| `spoken.respell`, `spoken.words`, `spoken.phonemes` | Fixes for the voice only; see step 5. |
| `attribution` | The credits, as sections of paragraphs, in the app's language. `attribution.android` adds the Android app's two sections (typefaces, libraries). From Opus, translated from the English in `Geneva/Resources/ATTRIBUTION.txt` and `android/app/src/main/assets/data/ATTRIBUTION.txt`, with the text section rewritten for this source and what was cleaned. `{voice}` is filled in. |
| `ios`, `android`, `icon`, `store` | Target name, bundle id, name under the icon; flavor and application id; the icon's word and year; the store title (30 characters at most). |
| `notChecked`, `doubts` | Who wrote the words and what they were unsure of. Keep both until a native speaker has been through the file. |

**The Opus brief** that produced the Spanish values asked for, in one JSON file: the 66 books
(name, abbreviation, aliases with no alias under two books, spoken form), the three heading
templates, the ordinal words, the credits translated from the English with labels kept
("Source:", "Licence:", "Narration:"), the edition name, the store title with its character
count and alternatives, the name under the icon, and a list of doubts. Give it the audience, say
that no native speaker has checked it, and have it check its own JSON. `edition_text.py` stops
if two books share an alias.

## 3. Build the text (mechanical, then judgement on what it reports)

```bash
python3 -I tools/edition_text.py <id>
```

It stops with a plain message on the first thing wrong. Typical first-run stops: a character the
rules do not account for (add it to `clean.strip` or `clean.allowedCharacters`), markup left in a
verse (a `clean.replace` rule), counts that differ from `expect`. When it passes, read
`tools/reports/<id>/text.txt` (verses changed by cleaning, empty slots) and open a few book files
at the places the audit names. Run it twice and compare `shasum Editions/<id>/Bundle/*.json`.

## 4. The interface in the language (Opus, then mechanical)

Give an Opus agent `Editions/phrases-notes.json` and ask for `{"phrases": {English: translation},
"doubts": […]}` with every key unchanged and every placeholder kept (the Spanish brief: one term
for one thing everywhere; button names quoted inside sentences must match the buttons; adapt the
search examples to this language's abbreviations, which must be ones in `edition.json`; short
labels). Save it as `Editions/<id>/phrases.json` with `"reviewed": false`. Then:

```bash
python3 -I tools/edition_strings.py <id>
```

## 5. The voice: check before speaking (judgement)

The Python environment and the voice files are already in `.build/tts` (README, "Rebuild the
voice pack"; the pilot fetched every voice for the three languages).

```bash
HF_HOME=$PWD/.build/tts/hf HF_HUB_OFFLINE=1 .build/tts/venv/bin/python -I tools/edition_voice.py <id> check
```

About a minute. Read `tools/reports/<id>/voice-check.json` and fix in `edition.json` → `spoken`:

- **`words_spoken_much_longer_than_spelt`**: the phonemiser is spelling letters out. Fix with
  `respell` (a regular expression over the verse that keeps the number of words) or `words`
  (`{"word": "respelling"}`, whole word, any capitals). Words printed in capitals are already
  spoken as ordinary words. A `respell` rule is a `[pattern, replacement]` pair of strings: where
  the pilot's rule in `tools/lang_pilot/passages.py` uses a function (to keep a capital), write
  two rules, one for each case.
- **`words_read_as_another_language`**: names the phonemiser reads by English rules. Fix the
  common ones with `words` (respell the name so the language's own rules say it right) or with
  `phonemes` (`{"word": "phoneme string"}`, used where a verse's spoken and printed words pair
  one to one). Work from the top of the list: it is sorted by how often the word occurs.
- **`how_words_were_paired`**: verses not `one-to-one` are still marked, with a word's time
  shared out by length. A few per cent is acceptable (French); the cause is listed under
  `words_run_together_by_the_phonemiser`.

Run `check` again after each change until the lists are short enough to hand to a listener.
Spanish needed nothing: 31,098 of 31,098 verses pair one to one and no word was flagged.

## 6. Speak a sample, then assemble (mechanical)

```bash
HF_HOME=$PWD/.build/tts/hf HF_HUB_OFFLINE=1 nice -n 10 .build/tts/venv/bin/python -I tools/edition_voice.py <id> speak --books JHN 3JN JUD REV GEN EXO PSA
```

```bash
python3 -I tools/edition_voice.py <id> assemble --audio
```

Run `speak` in the background. The Android debug build carries thirteen chapters from those
seven books and Romans (the list is `syncDebugAudio` in `android/app/build.gradle.kts`) and takes
whichever of them exist, so a smaller sample still builds; it then has fewer places to listen
from. Keep 3 John, Jude and Revelation in the sample even when time is short: they are 24
chapters and give the book change and the end of the Bible. Spanish (Genesis, Psalms, John and
those three): 9.8 times faster than real time on this Mac, 2 to 3 GB of memory, one process, 56
minutes.

**The whole Bible** is the same command without `--books`. Do not start it until Seth has chosen
the voice's sounds for the language and a native listener has heard the sample: it is hours of
machine time. See "The full narration run".

## 7. The icon (mechanical)

```bash
swift tools/make_app_icon.swift --word <WORD> --year <year> --out docs/icon/family/<lang>-<year> --icon Editions/<id>/Bundle/AppIcon.icon --artwork Editions/<id>/Bundle/NowPlayingArtwork.png --android Editions/<id>/android/res
```

`--artwork` writes the flat picture the lock screen shows while a chapter is read aloud. It is a
plain PNG because UIKit cannot load an Icon Composer icon as an image (`UIImage(named: "AppIcon")`
raises an exception on iOS 26 and later). The English one is `Geneva/Resources/NowPlayingArtwork.png`,
inside the folder a sibling target leaves out, so each app shows its own.

The words and years are in `docs/icon/README.md`. The year is Seth's to confirm.

## 8. The iOS target (mechanical)

```bash
python3 -I tools/edition_target.py <id>
```

It adds the target to `Geneva.xcodeproj/project.pbxproj` from `edition.json` (`ios.target`,
`ios.bundleId`, `ios.displayName`, `language`): the code of the `Geneva` folder without its
`Resources` and `AppIcon.icon`, the folder `Editions/<id>/Bundle`, version 1.0 (1). It refuses to
run twice for one edition and leaves the `Geneva` target as it is. Do not edit the project file by
hand, and never while another session's build is reading it. To try a target without touching the
real project, copy `Geneva.xcodeproj` to an untracked name beside it and pass `--project`.

The project file and `android/app/build.gradle.kts` are shared by every edition, so two sessions
must not hold uncommitted edits to them at once. Take them one edition at a time: run the script,
add the Gradle line of step 9, commit both files straight away (before building), and say so to
the session waiting behind you. A build failure after that is fixed in a later commit.

```bash
xcodebuild -project Geneva.xcodeproj -list
```

Both targets and a scheme for each must be listed.

## 8b. The extensions and 1.2 settings (mechanical)

```bash
python3 -I tools/edition_strings.py <id>
```

```bash
python3 -I tools/edition_extensions.py <id>
```

The first writes `Editions/<id>/Widgets/` (the widget's catalog and gallery samples) and
`Bundle/AppShortcuts.xcstrings` (Siri's phrases, from `"appShortcuts"` in `phrases.json`). The
second adds the widget extension `<Target>Widgets` and the narration downloader
`<Target>NarrationDownloader`, embeds both, and gives the app iOS 26, `APP_SHORTCUTS`,
`NARRATION_PACKS=1`, a Release build without `*.m4a`, and its own `Config/<Target>.entitlements`
(CarPlay audio, App Group `group.<bundle id>`, iCloud key-value store). Then build the packs and
the size file:

```bash
python3 -I tools/build_asset_packs.py --audio Editions/<id>/Bundle/Audio --data Editions/<id>/Bundle --out data/asset-packs/<id>
```

and check the edition with `python3 -I tools/check_release.py --edition <id>`. Before a device
or store build the parent registers `<bundle id>`, `<bundle id>.widgets`,
`<bundle id>.NarrationDownloader` and `group.<bundle id>`, with CarPlay Audio on the app id.

## 9. The Android flavor (mechanical)

Add one line to `editions` in `android/app/build.gradle.kts`:

```kotlin
Edition("<id>", "com.manugames.<id>", 1, "1.0", "../Editions/<id>"),
```

## 10. Tests for the edition (mechanical)

Copy `GenevaCore/Tests/GenevaCoreTests/SiblingEditionTests.swift` and
`android/app/src/test/kotlin/com/manugames/geneva/SiblingEditionTests.kt` to new files for the
edition and change the expected values: counts, names, a psalm title, references a reader of that
language would type, a search that depends on accents, a verse that opens with the language's own
punctuation. They are skipped when the edition's `Bundle/` is not built. Keep the Swift suite off
the main actor, as the Spanish one is: reading a whole Bible there holds up the other suites'
main-actor timers.

`pageTurnIsSavedAfterADebounce` (AppModelTests) fails about one run in six on a busy Mac and did
so before any sibling work (six runs of commit `521a5ae`: one failure). A run that fails only
there is run again, not debugged.

## 11. Build and run (mechanical)

All through `heavy-run`, in the background. `$HEAVY_RUN` below is that wrapper (the maintainer's
build queue, `~/Projects/manu/tools/heavy/heavy-run`); leave it unset anywhere else and each command
runs directly.

```bash
cd GenevaCore && $HEAVY_RUN swift test
```

```bash
$HEAVY_RUN xcodebuild -project Geneva.xcodeproj -scheme <Target> -destination 'platform=iOS Simulator,name=<a simulator of your own>' -derivedDataPath .build/dd-<id> build
```

```bash
python3 -I tools/edition_strings.py <id> --stringsdata .build/dd-<id>
```

The last one reads what the compiler found in the code and fails on any phrase the edition does
not translate. Then, in `android/`:

```bash
JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" $HEAVY_RUN ./gradlew --no-daemon --console=plain :app:testGenevaDebugUnitTest :app:assemble<Id>Debug
```

Check the built iOS app holds one language and the right data, and that the English app is as it
was:

```bash
ls .build/dd-<id>/Build/Products/Debug-iphonesimulator/<Target>.app | grep -c lproj
```

It must print 1.

Other sessions share this checkout, and a file one of them is half way through writing fails
your build (it happened here with a new Kotlin file). Do not touch their file. Build a clean copy
of what is committed instead: `git worktree add --detach .build/<id>/src HEAD`, copy the untracked
audio into it (`cp -cR Editions/<id>/Bundle/Audio .build/<id>/src/Editions/<id>/Bundle/Audio`, and
`Geneva/Resources/Audio` the same way for the English app), copy `android/local.properties`,
build there, and `git worktree remove` it when done. Copy, do not link: Xcode takes a linked
folder as one item and puts `Audio/` inside the app, where listening does not look (Gradle
follows a link, Xcode does not). `cp -c` clones on this disk, so the copy costs no space.

## 12. Exercise both apps (judgement: look at every screenshot)

Create a simulator of your own (`xcrun simctl create geneva-<lang>-27 "iPhone 17 Pro"
com.apple.CoreSimulator.SimRuntime.iOS-27-2`); other sessions use the booted ones. Debug builds
take the launch arguments in the README ("Build and run"). The list that was run for Spanish:
first run with the hint; a page and a page turn; a chapter heading and a psalm with a title;
Books; search by a reference in the language's abbreviations, by words without accents, and with
`*`; a long-press, a highlight, a bookmark, a note and the Saved lists; Reading settings (no
"Modern letters" row) and About (credits in the language, app name, version); listening from a
verse with the word mark moving (the log stream in the README prints the spoken word each
second; its subsystem is `com.manugames.geneva` for every edition), the player bar's menus, a chapter change while listening. On Android the same
on `tw_phone`, headless, audio off, holding the emulator lock for the whole boot, test and
shutdown; the debug extras are in `MainActivity.debugLaunch`, and the activity is started as
`com.manugames.<id>/com.manugames.geneva.MainActivity` (the code's package does not change).
The Spanish run is a script to copy: `tools/siblings/android-run-reinavalera.sh` (with
`tools/siblings/ui.py`, which taps a control by its label). Its header says what cost a run to
learn: quote references with a space for the device's shell, and listen only from the sample
chapters a debug APK carries. The evidence it and the iOS run produced is in
`docs/siblings/reinavalera/`.

## 13. Write down what is not verified

In the commit and the status notes: that no native speaker has read the strings or heard the
voice; the items in `doubts`; anything the text audit lists that was left as it is.

---

# Notes for the next two

**Italian: Diodati (`diodati`, source `ita1885`, voice `im_nicola`, icon BIBBIA 1641).**
- eBible USFM, so a first guess at names comes from the file's own `\toc` lines
  (`texts.read("ita1885").book_meta`); they are in capitals ("GENESI"), so take names and
  abbreviations from Opus as for Spanish. Give every book its `longName` too: the default (the
  file's `\mt1` line) is only part of the title for some books ("DI SAMUELE") and carries
  cross-reference markup in Lamentations.
- `clean.rules`: `no-space-before-punctuation` and `lower-drop-caps` (1,413 verses open with a
  word in capitals); `smallWords` is the Italian list in `tools/lang_pilot/passages.py`. The rule
  is blunt: it gives a capital to ordinary words in an opening run ("E QUANDO" becomes
  "E Quando") and lowers capitals printed inside a verse (inscriptions). Italian corrected 130
  such places under `fixes`; the rule is left as it is so those stay good.
- Psalm titles are marked in the source (116): `psalmTitles: "chapter"`.
- Typing slips: the pilot guessed about 100; the job found 1,231 (146 misspelt words, 316 words
  split by a space, 761 spaces after an apostrophe, 7 slips both copies share), each checked
  against `ItaDio` verse by verse and entered under `fixes`. The list is
  `docs/siblings/diodati-corrections.md`. This was the judgement in the Italian job: a word is
  left alone unless the other copy has the corrected form.
- Six chapters of Isaiah carry a title of their own ("Il carico di Damasco"). The reader keeps
  five as chapter titles; the sixth (Isaiah 15) the source marks as a heading, so it is given in
  `chapterTitles`.
- `spoken.respell`: the pilot's rule for `ch'` (`tools/lang_pilot/passages.py`, `RESPELL["it"]`), written
  as two rules because the pilot's uses a function.
  55 stray single letters (`no l` for `nol`) are slips in the text: fix them under `fixes`, not
  in the voice.
- The old conjunctions (`perciocchè`, `acciocchè`) are said with an open e; whether that is
  right is for a native listener. Do not respell them without one.
- 8 verses do not pair one to one and 2 are too long for one pass; both are handled.

**French: David Martin 1744 (`martin`, source `FreBDM1744`, voice `ff_siwis`, icon BIBLE 1744).**
- CrossWire module in the "Calvin" versification: 62 psalms count the title as verse 1. The
  reader handles it; each edition keeps its own numbering, so nothing is renumbered.
- Found by the French job: the module is not all Martin. Exodus 10, 2 Chronicles and Job (1,921
  verses) are Ostervald's text (they match `fra_fob`, whose edition is unknown). 1.0 shipped them
  labelled; from 1.0.1 they are Martin's own text, transcribed from the 1744 printing
  (`Editions/martin/1744/README.md`) and read by the build through `edition.json` `supplement`
  (`tools/edition_text.py`: a transcription in the edition folder replaces the listed chapters,
  with exactly the download's verse numbers).
- The reader reports one problem, a mislabelled chapter tag in Haggai whose text is right: it is
  listed in `source.knownProblems`.
- `clean.replace`: the pilot's three rules that cut the website's rule lines, "Retournez au
  Début" and "This Website is Hosted by" from the 36 book endings, and the stray characters
  (`tools/lang_pilot/passages.py`, `clean`, the `FreBDM1744` branch). `clean.strip`: `[`, `]`.
  `clean.rules`: `french-spacing`. Allow the narrow no-break space in `allowedCharacters` if the
  build asks.
- 11 digit-for-letter slips (`1’offrande`, `0r`) and others a script cannot see: a proofreading
  pass, entered under `fixes`. The audit lists where to look.
- The voice reads 658 different words (2,759 places), mostly Hebrew names, by English rules.
  `check` lists them by count. Fix from the top with `spoken.words`; this is the long part of the
  French job, and the result needs a native listener.
- 4.5% of verses are timed by the fallback (`parce que` spoken as one word). Accepted.
- **The voice's dataset needs a credit.** `ff_siwis` was trained on the SIWIS dataset, CC BY.
  Add a paragraph to the voice section of `attribution` naming the dataset and the licence; read
  Kokoro's `VOICES.md` for the exact wording it asks for.
- French puts a space before `:` and `;`: the store title "Bible Martin 1744 : Lire et Écouter"
  is 35 characters, over the limit. Ask Opus for one of 30 or fewer.

---

# The full narration run

Measured on the whole Spanish Bible (1,189 chapters, 31,098 verses, 706,774 words), spoken on
2026-12-08 and 09 in two parts while other sessions were building: first the sample (Genesis,
Psalms, John, 3 John, Jude, Revelation: 245 chapters), then the other 944 chapters overnight.

- **Length.** 66.22 hours of finished audio, 946 MB, in 1,189 files; the 66 timing files are
  9.5 MB together. The estimate made from the sample by counting words was 67 hours and 1.1 GB,
  so a sample of a few books is a fair guide for the next language.
- **Time.** `speak` ran at 10.9 times real time on this Mac's GPU with one process: 53.51 hours
  of raw audio in 295.8 minutes for the 944 chapters, and 9.05 hours in 55.6 minutes for the
  sample, so just under 6 hours for the whole Bible, waits for other builds' memory included.
  `assemble --audio` encoded the 944 chapters in 77 minutes (the sample's 245 in about 12):
  about an hour and a half for all 1,189. The English run took longer because it used several
  processes on a busier machine; one process is enough and is what keeps memory flat.
- **Every word timed.** No verse of the 31,098 fell back to spreading its words evenly; every
  word's time comes from the model. `assemble` reported 66 books complete.
- **Disk.** The raw audio kept under `data/voice/<id>/<voice>-<sounds>/` is 5.0 GB. Keep it
  until the edition is released: with it, a changed pronunciation costs only the chapters it
  touches.
- **Memory.** One `speak` process holds 2 to 3 GB and does not grow (the GPU cache is emptied
  every 20 chapters). Before each chapter it reads the Mac's free memory and waits while that
  is under 12 GB (`--min-free-gb`), so it steps aside for a build instead of adding to an
  out-of-memory crash. Run it under `nice -n 10`. Do not run it through `heavy-run`: that would
  hold the machine's one build lock for six hours.
- **Stopping and starting.** Stop it at any time; started again it skips every chapter already
  spoken. Raw audio is kept per voice and sounds (`data/voice/<id>/<voice>-<sounds>/`), so a
  second run with other sounds does not overwrite the first, and switching back is only
  `assemble`.
- **Sounds.** Seth chose Latin American sounds for Spanish on 2026-12-08, one narration only
  ("Latin American and that's all we need unless people from spain would have a genuinely hard
  time with it and then we can do both"). `edition.json` says `"sounds": "es-419"`; the first
  four sample books were spoken once with Spain's (`es`) before that and spoken again.
- **After it (mechanical).** `assemble --audio` must report 66 books complete and no verse timed
  by the fallback. Then the listening check, about ten minutes:

  ```bash
  nice -n 10 /Library/Frameworks/Python.framework/Versions/3.11/bin/python3 tools/edition_listen.py <id>
  ```

  Whisper, run on this Mac with no network, writes down what it hears in one chapter of every
  book (the same chapters on every run; `--per-book 3` for more) and the script compares that
  with the printed words and their times. The report is `tools/reports/<id>/listen-check.json`.
  Read three things in it:
  - `chapters_drifting` must be empty. A chapter is listed when its word times sit far from where
    Whisper hears the words, which would mean the marking has slipped.
  - `share_heard_the_same`. Spanish: 37,314 of 38,230 words (97.6%) over 66 chapters and 3.61
    hours; the gap between Whisper's word starts and the app's was 30 ms at the median and 125 ms
    at the 90th percentile.
  - `most_frequent_differences`. This is a list for a native listener, not a list of faults.
    In Spanish nearly all of it was Whisper's own spelling: words that sound the same (`has`
    written "haz", `sebo` "cebo", `yerro` "hierro", `¡Ay` "Hay"), old forms made modern
    (`Empero` "Pero", `Jerusalem` "Jerusalén", `hubiere` "hubiera"), numbers written as figures,
    and the lists of names (Nehemiah 10, 1 Chronicles 9). A word that is heard as a different
    word each time, or a common word on the list many times, is what to send to a listener.
  Whisper sometimes skips a stretch of a long file where a phrase repeats: it left out 75 words
  of Luke 11:42-43 that the voice had spoken correctly. The script therefore cuts any run of
  eight or more missed words out of the file and hears it alone before reporting it; a long
  run that is still missing after that is real and needs a human ear.
- **Then in the app (mechanical).** Build the simulator app again, now that `Bundle/Audio` holds
  every chapter, and listen in books the sample did not have. Spanish, on 2026-12-09 (a 957 MB
  debug app with 1,189 recordings and 66 timing files): `-genevaListen "ro 8:28"`,
  `"is 53:4"`, and `"2jn 12"` left to run on into 3 John. The log stream printed the verse and
  word each second and they matched the timing files; the screenshots are
  `docs/siblings/reinavalera/ios/23` to `25`. The Android debug app still carries only its
  sample chapters, so the full audio is not seen there until a release bundle is built.

# What a store release of a sibling still needs

None of this is done for Spanish. Each needs Seth's yes, and the first three need the
`legal-gate` skill run first.

1. Seth's approval of the bundle id and application id (proposed: `com.manugames.reinavalera`
   for both), the store title and the year on the icon. (Sounds are decided: Latin American.)
2. The bundle id registered with Apple with iCloud key-value storage, an App Store Connect
   record, a Play Console record. Until the id is registered only simulator builds are possible.
3. Privacy policy and support pages in the language on manugames.com, and the store listing
   (subtitle, description, keywords, screenshots, age rating, countries).
4. A native speaker's read of `edition.json` and `phrases.json` (then `"reviewed": true`) and an
   hour's listening to the voice.
5. The full narration run and the listening check (both done for Spanish on 2026-12-09; a
   native listener has still not heard it).
6. A release checker for the edition: done on iOS (`tools/check_release.py --edition <id>`,
   2026-12-10); `android/tools/check_bundle.py` still checks the English counts only.
7. The lock-screen picture for the edition (see "Known gaps").

# Known gaps

- Typing "primera de corintios 13" is not read as a reference ("primera corintios 13" and
  "1 corintios 13" are): the word between the ordinal and the name is not skipped.
- Psalm titles are not searched and are not part of a copied or shared verse.
- Acrostic headings in Psalm 119 (ALEF, BET) are dropped with the source's other section
  headings.
- The Android unit tests of listening run against the English data only.
- The system log's subsystem is `com.manugames.geneva` in every edition.
- On the Android emulator (audio off), after listening moves on to the next chapter's recording
  the player's button shows Play while the verse and the media session keep advancing. The
  English app does the same and today's work did not touch that code; whether a phone with sound
  does it is not known.
- The debug launch argument `-genevaSavedTab` takes the English tab names ("My notes") in every
  edition.
- About's iCloud sentence assumes the app has the iCloud key-value entitlement. Each sibling has
  its own `Config/<Target>.entitlements` since 1.2; only Martin's bundle id is registered, and
  nothing was checked against a registered id for the other two.
