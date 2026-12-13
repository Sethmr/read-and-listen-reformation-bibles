# Developing

How to build the apps, run the tests, and regenerate the data and the voice. Start with the
[README](../README.md) for what the project is; [`SIBLINGS.md`](SIBLINGS.md) explains how an
edition becomes its own app.

## Repository layout

| Path | What |
|---|---|
| `Geneva/` | The Apple app (SwiftUI with a TextKit reader) for iPhone, iPad, Mac (Catalyst) and CarPlay. Files placed here join the target automatically. |
| `ReadAlong/` | The Apple TV and Apple Vision Pro read-along app ([`APPLE_PLATFORMS.md`](APPLE_PLATFORMS.md)). |
| `Watch/` | The Apple Watch companion app. |
| `Geneva/Resources/` | The English edition's generated data: `bible-index.json`, 66 `bible-*.json`, `glossary.json`, `reading-plans.json`, `ATTRIBUTION.txt`, and the voice pack: 66 `timing-*.json` and `Audio/<ID>-<NNN>.m4a` (1,189 files, about 1.1 GB, not tracked by git). |
| `Editions/<name>/` | One sibling Bible each (Spanish, Italian, French): `edition.json` (names, ids, store title, icon), its bundle data and its translated phrases. [`SIBLINGS.md`](SIBLINGS.md) explains how an edition becomes an app. |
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
[`DATA_FORMAT.md`](DATA_FORMAT.md), "Voice pack".

## Build and run: Apple

Xcode 27.2 and its iOS 27.2 SDK; runs on iOS 17.0 and later; no third-party dependencies.
What iOS 17 and 18 show in place of newer API is in [`SPEC.md`](SPEC.md), "Older systems".

```sh
xcodebuild -project Geneva.xcodeproj -scheme Geneva \
  -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath .build/dd build
xcrun simctl install booted .build/dd/Build/Products/Debug-iphonesimulator/Geneva.app
xcrun simctl launch booted com.manugames.geneva
```

Core tests: `cd GenevaCore && swift test`. These include a test that loads the full bundled
Bible.

Apple TV, Apple Vision Pro, Mac (Catalyst) and Apple Watch: their targets, launch arguments and
the Siri Remote UI test are in [`APPLE_PLATFORMS.md`](APPLE_PLATFORMS.md).

### Launch arguments (Debug builds only)

Debug builds open a given state without touch. A launch with any of these is not counted as a
reader's visit, so it never asks for a rating on its own ([`SPEC.md`](SPEC.md), "Asking for a
rating"). Theme, open layout, speed and notes are ordinary saved state, so they stay after that
launch.

**Reading**

| Argument | Does |
|---|---|
| `-genevaJump "ps 119"` | Opens at that reference |
| `-genevaTheme night\|black\|paper` | Sets the theme |
| `-genevaOpenLayout twoPages\|textAndNotes` | Sets the open (two-screen) layout |
| `-genevaChrome 1`, `-genevaChromeAfter <seconds>` | Shows the controls, now or after a delay |
| `-genevaSheet library\|search\|saved\|settings\|plans` | Opens that sheet |
| `-genevaNotes "gen 1:1"` | Opens the notes for a verse |
| `-genevaSelect "jn 3:16"` | Selects a verse and opens its menu |
| `-genevaSearch "love one another"` | With `-genevaSheet search`: the search already made |
| `-genevaSavedTab "My notes"` | With `-genevaSheet saved`: that tab |

**Listening**

| Argument | Does |
|---|---|
| `-genevaListen "jn 3:16"` | Starts listening there a second after launch |
| `-genevaListenPaused 1` | Starts, then pauses about 3 seconds later |
| `-genevaListenAway 1` | Then stops following, so the bar shows "Back to the reading" |
| `-genevaListenRate 1.5` | Sets the speed |

**Your notes, highlights and plans**

| Argument | Does |
|---|---|
| `-genevaNoteEdit "jn 3:16"` | Opens the note editor |
| `-genevaSetNote "jn 3:16\|text"` | Stores a note (empty text deletes it) |
| `-genevaSeed "rom 8:28\|yellow;rom 8:31\|bookmark;rom 8:38\|note:text"` | Adds highlights (yellow, green, blue, rose), bookmarks and notes before first display |
| `-genevaStartPlan "mcheyne\|343"` | Follows a plan from that day |
| `-genevaTickPlanDays 3` | Ticks its first days |
| `-genevaSheet plans -genevaOpenPlan mcheyne` | Opens that plan's page |

**System and accessibility**

| Argument | Does |
|---|---|
| `-genevaFirstRunDone 1` | Skips the first-run hint (`0` forces it) |
| `-genevaAssistive 1` | Holds the controls on screen as for VoiceOver and Switch Control |
| `-genevaOlderChrome 1` | Draws the controls and player bar as iOS 17 and 18 do |
| `-genevaAskForRating 1` | Asks for the system rating prompt two seconds after launch; nothing is recorded |

**CarPlay**

| Argument | Does |
|---|---|
| `-genevaCarPlayCheck "ps 23"` | Builds the car screen's lists with no car connected, prints them (lines start with `CARPLAY`), opens that book and starts that chapter |
| `-genevaCarPlayRowLimit 40` | Acts as a car that lists only 40 rows |

Read the CarPlay check's output with
`xcrun simctl launch --console-pty <udid> com.manugames.geneva -genevaCarPlayCheck "ps 23"`. The
simulator connects a car only from Device Hub (I/O, External Displays, CarPlay).

### Logs and screenshots

While a session plays, debug builds log the player time and the spoken word once a second:

```sh
xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "com.manugames.geneva"'
```

The iPhone Duo simulator has two displays; screenshots need one named, for example
`xcrun simctl io booted screenshot --display=1 shot.png` (outer, closed) or `--display=3`
(inner, open). The display that is not lit comes out black.

## Build and run: Android

Android Studio's JDK, Android 8.0 (API 26) and later. From `android/`:

```sh
./gradlew :app:testGenevaDebugUnitTest :app:assembleGenevaDebug
```

Each edition is a product flavor (`geneva`, `reinavalera`, `diodati`, `martin`); swap the
flavor name in the task to build another. Debug builds carry a few chapters of narration from
the edition's generated voice pack, so build the voice pack first if you want to listen.
