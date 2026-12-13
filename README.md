<p align="center">
  <img src="docs/images/icon-geneva.png" width="96" alt="">
</p>

<h1 align="center">Read &amp; Listen Reformation Bibles</h1>

<p align="center">
  <b>The Bibles of the Reformation, read aloud, word by word. After a one-time download of the narration, no internet needed.</b><br>
  Free. No accounts, no ads, no tracking. iPhone, iPad, Mac and Android.
</p>

<p align="center">
  <a href="LICENSE"><img alt="Code: GPL-3.0" src="https://img.shields.io/badge/code-GPL--3.0-8b1a1a"></a>
  <a href="LICENSE-ASSETS.md"><img alt="Assets: CC BY-NC-SA 4.0" src="https://img.shields.io/badge/assets-CC%20BY--NC--SA%204.0-8b1a1a"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-iOS%20%7C%20iPadOS%20%7C%20macOS%20%7C%20Android-3a3a3a">
  <img alt="Network use: narration download only" src="https://img.shields.io/badge/network%20use-narration%20download%20only-2f6f3e">
</p>

<p align="center">
  <img src="docs/images/phone-01-read.jpg" width="200" alt="The 1599 text set like a book">
  <img src="docs/images/phone-02-listen.jpg" width="200" alt="Each word is marked as it is read aloud">
  <img src="docs/images/phone-08-plans.jpg" width="200" alt="Reading plans at your own pace">
  <img src="docs/images/phone-09-words.jpg" width="200" alt="Old words and what they meant">
</p>

## Why this exists

**Our goal is to bring as many Reformation-era Bibles as we can to iOS and Android as the best
apps of their kind: free for everyone, as private as an app can be, and able to read every word
aloud with no internet connection once the narration is downloaded.**

The Bibles that came out of the Reformation shaped whole languages, and most of them are in the
public domain. Yet the apps that offer them often need a connection to listen, show ads, ask
for an account, or collect data about their readers. These apps do none of that. Each one carries its whole
Bible inside the app and keeps its whole narration on the device after one free download, so it
works on a plane, in a field, or in a church with no signal, and nothing a reader does ever
leaves the device.

## The apps

| | App | Bible | Language | Get it |
|:-:|---|---|---|---|
| <img src="docs/images/icon-en-1599.png" width="48" alt=""> | **Geneva Bible: Read &amp; Listen** | Geneva Bible, 1599, original spelling | English | [App Store](https://apps.apple.com/us/app/geneva-bible-read-listen/id6843996196) · [Google Play](https://play.google.com/store/apps/details?id=com.manugames.geneva) |
| <img src="docs/images/icon-es-1865.png" width="48" alt=""> | **Reina-Valera: Leer y Escuchar** | Reina-Valera, 1865 revision | Spanish | In development: [reviewers wanted](#help-wanted-native-speakers) |
| <img src="docs/images/icon-it-1641.png" width="48" alt=""> | **La Diodati: Leggi e Ascolta** | Diodati (1885 printing of the 1641 revision) | Italian | In development: [reviewers wanted](#help-wanted-native-speakers) |
| <img src="docs/images/icon-fr-1744.png" width="48" alt=""> | **Bible Martin : Lire et Écouter** | David Martin, 1744 | French | In development: [reviewers wanted](#help-wanted-native-speakers) |

### What every app does

- 📖 **Reads like a book.** Paginated pages in a choice of typefaces, Night, Black or Paper themes,
  and a two-page spread on wide screens and the iPhone Duo.
- 🔊 **Reads aloud offline.** The whole Bible is narrated, with each word marked as it is
  spoken. The narration downloads once, free, from the App Store or Google Play, then works with
  no connection. Playback continues with the screen off.
- 🔎 **Finds any verse** by reference or by words.
- 🖍️ **Keeps your study** private: highlights, bookmarks and notes, on your device (and in your own
  iCloud, if you use it).
- 📅 **Reading plans** at your own pace, including M'Cheyne's 1842 calendar, with an optional
  reminder that never leaves the phone.
- 📜 **Old words explained** (Geneva): tap a verse to see what its archaic words meant.
- ♿ **Accessible**: VoiceOver, Switch Control and Dynamic Type.

<p align="center">
  <img src="docs/images/spread.jpg" width="820" alt="A two-page spread of John 1 on a wide screen">
</p>

## Help wanted: native speakers

**We need people who speak Spanish, Italian or French, the languages we don't.** You don't need to
write any code: read, listen, and tell us what sounds wrong to a native ear.

| What to review | What we're asking | Where to look |
|---|---|---|
| **The narration** | Words read wrongly: old spellings, names, numbers, the stress on a word, a reading that sounds unnatural to a native ear | The app (when a test build is out) |
| **The interface** | Buttons, menus, settings and messages that read like a translation rather than your language | `Editions/<edition>/phrases.json`, `Editions/<edition>/Bundle/Localizable.xcstrings`, `Editions/<edition>/android/res/values/strings.xml` |
| **The Bible text** | Typos, missing or doubled verses, verse numbers that differ from a printed edition, broken accents | `Editions/<edition>/Bundle/bible-*.json` (one file per book) |
| **The app name** | A name that would put off a reader in your language | `Editions/<edition>/edition.json` (`store.title` and its alternatives) |
| **Old words** (English) | A meaning that is wrong, too modern, or missing | `Geneva/Resources/glossary.json`, `docs/GLOSSARY.md` |

**English speakers are welcome too:** the Geneva narration has 31,090 verses, and every word it
mispronounces is worth reporting. The 1599 marginal notes are also being proofread against page
scans of the original printing (`data/notes-tcp/queue.tsv`).

👉 **[Open a language review](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=language-review.yml)**. Give the book,
chapter and verse, what you heard or read, and what it should be.

### Bibles we hope to add

With help from readers of each language, these Reformation-era Bibles could follow:
Luther's German Bible (1545), the Dutch Statenvertaling (1637), the Czech Bible of Kralice,
the Hungarian Károli Bible (1590), the Polish Gdańsk Bible (1632), the Portuguese Almeida, and
the Welsh Bible of 1588. If you know a public-domain digital source for one of them, or would
review it in your language, [propose an edition](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=new-edition.yml).

## Privacy, by design

- **No network code of our own.** The only download is the narration, fetched by Apple's or
  Google's own store service. On Android, Google's download library sends Google the device model,
  Android version and app version.
- **No accounts, ads, analytics or tracking.**
- **Your notes stay yours.** They are stored on the device; on Apple devices they can also travel
  through your own iCloud.

A contribution that adds network use, an account, analytics or ads will not be accepted.

## Contributing

Issues and pull requests are welcome. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) first: it says
where help is most needed and what you agree to when you contribute.

| I want to... | Start here |
|---|---|
| Report a bug | [Bug report](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=bug.yml) |
| Review a language | [Language review](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=language-review.yml) |
| Propose another Bible | [New edition](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=new-edition.yml) |
| Build the apps | [`docs/DEVELOPING.md`](docs/DEVELOPING.md) |
| Understand the design | [`docs/SPEC.md`](docs/SPEC.md), [`docs/SIBLINGS.md`](docs/SIBLINGS.md) |
| Understand the data | [`docs/DATA_FORMAT.md`](docs/DATA_FORMAT.md), [`docs/CORE_API.md`](docs/CORE_API.md) |

### Quick start

```sh
# Apple: Xcode 27.2; the apps run on iOS 17 and later
xcodebuild -project Geneva.xcodeproj -scheme Geneva \
  -destination 'generic/platform=iOS Simulator' build
cd GenevaCore && swift test

# Android: from android/, with Android Studio's JDK
./gradlew :app:testGenevaDebugUnitTest :app:assembleGenevaDebug
```

The text of every edition is in the repository. The narration audio (about 1 GB for Geneva) is
not: it is generated with an open-source speech model, as [`docs/DEVELOPING.md`](docs/DEVELOPING.md)
explains.

## Repository layout

```
Geneva/          the Apple app: SwiftUI and a TextKit reader
GenevaCore/      Swift package: models, loading, references, search, saved state
android/         the Android app: Kotlin and Jetpack Compose, one flavor per edition
Editions/        the Spanish, Italian and French editions: text, phrases, icons
tools/           Python data pipeline, voice builder, screenshot tools
data/            downloaded public-domain sources and the staged marginal notes
docs/            spec, data format, API, editions, developing
```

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

## Credits

The Bible texts are public domain; every source, font and tool is credited in
[`NOTICE.md`](NOTICE.md). The apps are published by [Manu Games](https://manugames.com) LLC. The
1599 marginal notes are not part of this repository yet: their source states no licence, so
they are being rebuilt from CC0 transcriptions ([`docs/DEVELOPING.md`](docs/DEVELOPING.md),
"Regenerate the data").
