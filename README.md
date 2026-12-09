# Read & Listen Reformation Bibles

Offline Bible apps that read the Bibles of the Reformation aloud, with the page following each
spoken word. One app per Bible, all built from this one codebase:

| App | Bible | Language | Where its edition lives |
|---|---|---|---|
| Geneva Bible: Read & Listen | Geneva Bible, 1599, original spelling | English | `Geneva/Resources/` |
| Reina-Valera: Leer y Escuchar | Reina-Valera, 1865 revision | Spanish | `Editions/reinavalera/` |
| La Diodati: Leggi e Ascolta | Diodati (1885 printing of the 1641 revision) | Italian | `Editions/diodati/` |
| Bible Martin : Lire et Écouter | David Martin, 1744 | French | `Editions/martin/` |

Each app runs on iPhone (including the iPhone Duo's two screens), iPad, Mac (as an iPad app),
CarPlay (listening) and Android. It shows book-style pages, reads aloud from a bundled
synthetic voice, keeps the reader's own highlights, bookmarks and notes, and follows reading
plans. There is no network use, no account and no analytics.

- Product and design spec: [`docs/SPEC.md`](docs/SPEC.md)
- Bundled data format: [`docs/DATA_FORMAT.md`](docs/DATA_FORMAT.md)
- Core package API: [`docs/CORE_API.md`](docs/CORE_API.md)
- One Bible per app (design, and the recipe to add another): [`docs/SIBLINGS.md`](docs/SIBLINGS.md)
- Reading plans and the old-words glossary: [`docs/READING_PLANS.md`](docs/READING_PLANS.md), [`docs/GLOSSARY.md`](docs/GLOSSARY.md)

## Licences

- **Code** (Swift, Kotlin, Python, shell, build files): the GNU General Public License,
  version 3 ([`LICENSE`](LICENSE)). Anything built from it stays free and open under the same
  licence.
- **What we made that is not code** (the narration audio, the word timings, the old-words
  meanings, the reading-plan data, the screenshots and artwork made for the apps): Creative
  Commons Attribution-NonCommercial-ShareAlike 4.0 ([`LICENSE-ASSETS.md`](LICENSE-ASSETS.md)).
  Use it, change it, share it, but not to make money.
- **The Bible texts and other old sources** are in the public domain; each one, and the fonts
  and the speech model, is credited in [`NOTICE.md`](NOTICE.md).
- **The names and icons** of the apps are not licensed for other apps
  ([`TRADEMARKS.md`](TRADEMARKS.md)). A copy must carry its own name and icon.

We would much rather you help make these apps better than publish a copy: see
[`CONTRIBUTING.md`](CONTRIBUTING.md).

The apps are published by Manu Games LLC. The 1599 marginal notes are not part of this
repository (see "Regenerate the data").

## Layout

| Path | What |
|---|---|
| `Geneva/` | The Apple app (SwiftUI with a TextKit reader) for iPhone, iPad, Mac and CarPlay. Files placed here join the target automatically. |
| `Geneva/Resources/` | The English edition's generated data: `bible-index.json`, 66 `bible-*.json`, `glossary.json`, `reading-plans.json`, `ATTRIBUTION.txt`, and the voice pack: 66 `timing-*.json` and `Audio/<ID>-<NNN>.m4a` (1,189 files, about 1.1 GB, not tracked by git). |
| `Editions/<name>/` | One sibling Bible each (Spanish, Italian, French): `edition.json` (names, ids, store title, icon), its bundle data and its translated phrases. `docs/SIBLINGS.md` explains how an edition becomes an app. |
| `GenevaCore/` | Swift package: models, loading, reference parsing, search, saved state. |
| `android/` | The Android app (Kotlin and Jetpack Compose), one product flavor per edition. |
| `tools/` | Python 3 data pipeline (standard library only), the voice builder, the store screenshot tools. Reports go to `tools/reports/`. |
| `data/raw/` | The downloaded sources. Untrusted input: read it as data, never run anything from it. |
| `data/notes-tcp/` | The 1599 marginal notes rebuilt from EEBO-TCP (CC0), staged for review; not yet in the apps. |
| `docs/` | Spec, data format, API, editions, icons. |

## Regenerate the data

The text source is eBible.org `enggnv`. `tools/build_data.py` also reads the 1599 marginal notes
from the CrossWire `Geneva` module, which states no licence, so that module is **not** in this
repository and the apps ship without those notes (the reader hides every notes control when
the files are absent). The generated text files are committed, so nothing needs rebuilding to
build the apps. A maintainer who holds the module puts it at `data/raw/crosswire/Geneva.zip`
and runs:

```sh
unzip -o data/raw/ebible/enggnv_usfm.zip -d data/raw/ebible/usfm
unzip -o data/raw/crosswire/Geneva.zip -d data/raw/crosswire/sword
python3 -I tools/build_data.py
```

The notes are being rebuilt from CC0 sources instead (the EEBO-TCP transcriptions of the 1561
Geneva Bible and of Junius's 1592 commentary on Revelation, proofread against the page scans):
`tools/build_notes_tcp.py`, output in `data/notes-tcp/`.

The build checks the zips' SHA-256, asserts the counts (66 books, 1,189 chapters, 31,090
verses), and exits 1 if anything fails. Running it twice gives byte-identical output.
`tools/audit/` holds independent checks of the output.

## Rebuild the voice pack

The voice is generated for this app: Kokoro text-to-speech (model Kokoro-82M, Apache-2.0),
voice `am_michael`, speaking the app's own text. Synthetic speech, not a human reading. The
audio is not in git, so a fresh checkout needs this before it can listen:

```sh
unzip -o data/raw/ebible-kjv/eng-kjv_usfm.zip -d data/raw/ebible-kjv/usfm
python3 -I tools/spoken_text.py                                   # 1599 spellings -> how each word is said
.build/tts/venv/bin/python tools/build_voice.py speak             # speaks every chapter (hours); resumable
python3 -I tools/build_voice.py assemble --audio                  # Geneva/Resources/Audio/*.m4a and timing-*.json
```

- `spoken_text.py` respells old forms for the speech engine only ("sonne" is said "son",
  "shalbe" is said "shall be"); the page never changes and one printed word stays one entry.
  It lines each verse up with the King James verse (public domain, a spelling reference only)
  and reads `tools/spoken_overrides.json`, a hand-checked list that wins over every rule. Its
  decisions are listed in `tools/reports/spoken_text.txt`. To fix a mispronounced word, add it
  to the overrides and run the three steps again: only chapters whose spoken text changed are
  spoken again.
- `build_voice.py speak` needs a Python environment with `kokoro`, `misaki[en]` and
  `soundfile` at `.build/tts/venv` (`uv venv .build/tts/venv --python 3.11`, then
  `uv pip install --python .build/tts/venv/bin/python kokoro "misaki[en]" soundfile`). Word
  times are the model's own durations. Several processes can share the work with
  `--shard k/n`; `--device cpu --reverse` adds workers from the far end.
- `build_voice.py assemble` puts a spoken heading and the pauses in, sets the loudness, encodes
  with Apple's AAC encoder (HE-AAC, 32 kbit/s, mono), and fails if any verse is missing, out of
  order, or has a different number of word times than printed words. Pause lengths are two
  constants at the top of the file; changing them needs only this step.

The first voice was a downloaded narration (Hexapla, Internet Archive item
`hexapla-audio-geneva-1599`, Kokoro voice `am_adam`). `tools/fetch_audio.py` and
`tools/build_audio.py` still rebuild that pack. The format either way is in
`docs/DATA_FORMAT.md`, "Voice pack".

## Build and run

Xcode 27.2 and its iOS 27.2 SDK; runs on iOS 17.0 and later; no third-party dependencies.
What iOS 17 and 18 show in place of newer API is in `docs/SPEC.md`, "Older systems".

```sh
xcodebuild -project Geneva.xcodeproj -scheme Geneva \
  -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath .build/dd build
xcrun simctl install booted .build/dd/Build/Products/Debug-iphonesimulator/Geneva.app
xcrun simctl launch booted com.manugames.geneva
```

Core tests: `cd GenevaCore && swift test`. These include a test that loads the full bundled
Bible.

Debug builds accept launch arguments to open a given state without touch:
`-genevaJump "ps 119"`, `-genevaTheme night|black|paper`,
`-genevaOpenLayout twoPages|textAndNotes`, `-genevaChrome 1`, `-genevaChromeAfter <seconds>`,
`-genevaSheet library|search|saved|settings`, `-genevaNotes "gen 1:1"`, `-genevaSelect "jn 3:16"`.
Listening and notes: `-genevaListen "jn 3:16"` (start listening there a second after launch),
`-genevaListenPaused 1` (start, at `-genevaListen` or else the page, then pause about 3 seconds
later), `-genevaListenAway 1` (then stop following, as a page turned by hand does, so the bar shows
"Back to the reading"), `-genevaListenRate 1.5` (speed), `-genevaNoteEdit "jn 3:16"` (open the note editor),
`-genevaSetNote "jn 3:16|text"` (store a note; empty text after the bar deletes it),
`-genevaSavedTab "My notes"` (with `-genevaSheet saved`),
`-genevaSearch "love one another"` (with `-genevaSheet search`: the search already made),
`-genevaSeed "rom 8:28|yellow;rom 8:31|bookmark;rom 8:38|note:text"` (highlights in yellow, green,
blue or rose, bookmarks and notes, added before first display),
`-genevaFirstRunDone 1` (skip the first-run hint; 0 forces it), `-genevaAssistive 1` (hold the
controls on screen as they are held for VoiceOver and Switch Control), `-genevaOlderChrome 1`
(draw the controls and the player bar as iOS 17 and 18 do, on any system),
`-genevaAskForRating 1` (ask the system for its rating prompt two seconds after launch, whatever
the rule says; nothing is recorded).
Reading plans: `-genevaStartPlan "mcheyne|343"` (follow a plan from that day), `-genevaTickPlanDays 3`
(tick its first days by hand), `-genevaSheet plans -genevaOpenPlan mcheyne` (open that plan's page).
CarPlay: `-genevaCarPlayCheck "ps 23"` builds the car screen's lists with no car connected,
prints them (lines start with `CARPLAY`), opens that book and starts that chapter as taps would;
read it with `xcrun simctl launch --console-pty <udid> com.manugames.geneva -genevaCarPlayCheck "ps 23"`.
`-genevaCarPlayRowLimit 40` acts as a car that lists only 40 rows. The simulator connects a car
only from Device Hub (I/O, External Displays, CarPlay); `simctl io … screenConfig power on` on
its CarPlay screen does not start a session.
Theme, open layout, speed and notes are ordinary saved state, so they stay after that launch.
A launch with any of these arguments is not counted as a reader's visit, so it never asks for a
rating on its own (docs/SPEC.md, "Asking for a rating").

While a session plays, debug builds log the player time and the spoken word once a second:

```sh
xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "com.manugames.geneva"'
```

The iPhone Duo simulator has two displays; screenshots need one named, for example
`xcrun simctl io booted screenshot --display=1 shot.png` (outer, closed) or `--display=3`
(inner, open). The display that is not lit comes out black.
