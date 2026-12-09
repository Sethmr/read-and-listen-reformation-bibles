# GenevaCore API (for the interface)

`import GenevaCore`. Foundation + Observation only. Everything below is public; nothing else is
needed. All model types are `Sendable`; the saved ones are `Codable`.

## AppModel (`@MainActor @Observable`, the one shared object)

| Member | What |
|---|---|
| `init(dataDirectory: URL, saveDirectory: URL) throws` | App: `Bundle.main.resourceURL!`, Application Support. Throws `BibleStoreError.missingIndex` if the data is missing. |
| `init(store: BibleStore, saveDirectory: URL?, timing: TimingStore? = nil, now: () -> Date = Date.init)` | Any store; `nil` saves nothing. `timing` defaults to the voice pack beside the store's data; `now` is the clock for the sleep timer and save debounce (tests). |
| `static func preview() -> AppModel` | Bundle data if present, else a built-in sample (Gen 1:1-5, Ps 23:1-2, Jn 3:16-17). Saves nothing. |
| `store`, `parser`, `search`, `saveDirectory` | The `BibleStore`, `ReferenceParser`, `BibleSearch`. |
| `settings: ReaderSettings` (get/set) | Saved on every change. Re-typeset when `settings.layoutKey` changes; recolour when `settings.theme` changes. |
| `library: SavedLibrary` (read-only) | `bookmarks` (newest first), `highlights` (canonical order), `notes` (personal, canonical order), `history` (newest first, one per chapter). |
| `listening: ListeningModel` | Listening (read-along). See "Listening". |
| `position: VerseRef` (read-only) | Verse at the top of the page being read. Restored at launch. |
| `readerDidShow(_ ref: VerseRef, fraction: Double = 0, hideControls: Bool = true)` | Reader calls on every page turn / settle with the top verse and how far into it the page begins (0...1). Sets `position` and `positionFraction` (no jump), hides chrome, saves after 0.4 s. |
| `jumpToken: Int` (read-only) | Bumped by every jump. Reader observes it and shows the page holding `position`, without animation. |
| `go(to: VerseRef)`, `go(to: ChapterRef)`, `go(to: ParsedReference)` | Jumps from the controls. Pushes the old place on `backStack`, snaps to a real verse, bumps `jumpToken`, clears `selection`, saves. |
| `backStack: [VerseRef]`, `canGoBack: Bool`, `goBack()` | Back after a jump (cap 50). |
| `saveNow()` | Call when `scenePhase` leaves `.active`. Also writes the listening position. |
| `chromeVisible: Bool` | Controls + status bar shown. Default false. Cannot become false while `keepsChromeVisible` is set. |
| `keepsChromeVisible: Bool` | Set by the app while VoiceOver or Switch Control runs, so the controls are always reachable. Default false. |
| `selection: VerseRef?` | Long-pressed verse; set it to show the verse menu, nil to dismiss. |
| `notesRequest: VerseRef?` | Verse whose notes to show; nil to dismiss. |
| `contentRevision: Int` (read-only) | Bumped when something drawn on the typeset page changes (highlights; a personal-note margin mark appearing or going, not a note's text being edited). Re-typeset on change. |
| `text(for: Verse) -> String` | Modern or 1599 letters per settings. |
| `chapter(_: ChapterRef) -> Chapter?`, `notes(for: ChapterRef) -> [Int: [Note]]`, `notes(for: VerseRef) -> [Note]` | Per-chapter lookups for the reader. |
| `highlights(in: ChapterRef) -> [Int: HighlightColor]`, `highlightColor(for:)` | Verse number to colour. |
| `highlight(_: VerseRef, color:)`, `removeHighlight(_:)` | Bump `contentRevision`, save. |
| `isBookmarked(_:)`, `addBookmark(_:)`, `removeBookmark(_:)`, `toggleBookmark(_:)` | Do not bump `contentRevision`. |
| `clearHistory()` | |
| `note(for:)`, `setNote(_:for:)`, `deleteNote(_:)`, `myNotes(order:)`, `searchMyNotes(_:order:)`, `notedVerses(in:)`, `myNotesExport(order:)` | Personal notes. See "My notes". |
| `format(_: VerseRef, style:)`, `format(_: ChapterRef, style:)` | "Genesis 1:3", "Psalm 23", `.short`: "Gen 1:3". |
| `citation(for: VerseRef) -> String` | Copy/Share text: `“verse”\nGenesis 1:3 (Geneva Bible, 1599)`. |
| `parseReference(_: String) -> ParsedReference?` | Typed reference, or nil (then search words). |
| `lastSaveError: String?` | Diagnostics only. |

## BibleStore (`final class`, thread-safe, synchronous)

`books: [BookInfo]` (canonical), `oldTestament`, `newTestament`, `book(_ id) -> BookInfo?`,
`edition`, `source`, `attribution() -> String?` (ATTRIBUTION.txt), `argument(of: bookID) -> String?`,
`chapter(_: ChapterRef) -> Chapter?`, `verse(_: VerseRef) -> Verse?`, `notes(for:)`,
`contains(_: ChapterRef)`, `firstChapter` / `lastChapter` (Gen 1 / Rev 22),
`nextChapter(after:)` / `previousChapter(before:) -> ChapterRef?` (cross books, nil past the ends),
`clampedNextChapter(after:)` / `clampedPreviousChapter(before:)` (stay at the ends),
`nextVerse(after:)` / `previousVerse(before:) -> VerseRef?`, `firstVerse(of: ChapterRef)`,
`lastVerse(of:)`, `resolve(_: VerseRef) -> VerseRef` (nearest real verse; verse numbers can skip),
`format(...)`. Book files load on first use (a few ms); the store keeps the 8 most recently used in memory.

## Editions

One codebase carries several Bibles, one per app (`docs/SIBLINGS.md`). What an edition's data can
change is read once from `bible-index.json` and held by the store: `store.language` (nil for the
English data), `store.searchFold` (`.oldLetters` or `.accents`), `store.hasModernLetters`,
`store.ordinals`, and per book `aliases`, `chapterName` and `hasChapterName`. `Chapter.title` is a
psalm's superscription where the data gives one. `phrase(_:)` returns an interface phrase in the
app's language (the English phrase is the key; with no table, as in the English app and in tests,
it comes back unchanged); every `displayName` and `ListeningProblem.message` goes through it.

## Models

- `BookInfo`: `id` ("GEN"), `ordinal`, `name`, `longName` (small caps above chapter 1), `abbrev`,
  `testament` (`.old`/`.new`), `verseCounts`, `chapterCount`, `chapterTitleName` ("Psalm" for PSA).
- `ChapterRef(book:chapter:)`, `VerseRef(book:chapter:verse:)`: Hashable, Comparable (canonical),
  Codable. `VerseRef.chapterRef`.
- `Verse`: `n`, `original`, `modern?`, `text(modernLetters:)`. `Chapter`: `n`, `verses`, `verse(_ n)`.
- `Note`: `key` ("a"), `anchor?`, `wordIndex?` (0-based word in the verse split on single spaces,
  same in both spellings; marker goes before it, at the end of the verse when nil), `text`.

## ReferenceParser

`parse(_ text) -> ParsedReference?` with `chapter: ChapterRef`, `verse: Int?` (nil = whole
chapter/book), `target: VerseRef` (where to go). Accepts "jn 3:16", "1 cor 13", "ps 23",
"rev 22 21", "1jn 4.8", "gen", "jude 5", "john 3:16-18" (range end ignored). Rejects words ("love"),
ambiguous prefixes ("jo 3"), chapters/verses that do not exist.

## BibleSearch (`actor`, never blocks the main actor)

`search(_ query, modernLetters: Bool = true, limit: Int = 500) async throws -> SearchResults`.
Case-insensitive, u/v and i/j folded ("love" finds "loue"), whole-phrase whole-word match; a
trailing `*` matches word endings ("lov*"). Throws `CancellationError` when its task is
cancelled: run it in `.task(id: query)` and it cancels itself. `prepare()` warms the index (the
first search loads all books, about 0.15 s). `SearchResults`: `hits`, `totalCount`,
`isTruncated`. `SearchHit`: `ref`, `text` (spelling asked for), `range` / `ranges`
(`Range<String.Index>` into `text`).

## ReaderSettings, ThemePalette

`ReaderSettings`: `theme` (`.night` default, `.black`, `.paper`), `font: FontChoice`
(`.newYork` default, `.iowan`, `.charter`, `.palatino`, `.georgia`, `.sanFrancisco`),
`fontSize` (14...34, default 19, clamped), `leading: Leading` (`.multiple` 1.3/1.45/1.6),
`verseLayout` (`.versePerLine`/`.flowing`), `showVerseNumbers`, `justified` (hyphenate when on),
`modernLetters`, `showNoteMarkers`, `openLayout` (`.twoPages`/`.textAndNotes`), `keepScreenOn`,
`layoutKey`. Every enum is `CaseIterable` with `displayName`. Dynamic Type is not in `layoutKey`:
add the content size category yourself.

`theme.palette` / `ThemePalette.palette(for:)`: `background`, `text`, `secondary`,
`secondary(increasedContrast:)`, `accent`, `rule` (gutter, hairlines), `highlight(HighlightColor)`
(`.yellow`, `.green`, `.blue`, `.rose`; background fills, text on them at least 7:1).
`theme.isDark`. `RGBColor`: `red/green/blue` 0...1, `RGBColor.contrast(a, b)`.

App-side bridges (`Geneva/Shared/`): `rgb.uiColor`, `rgb.color`, `theme.colorScheme`,
`font.uiFont(size:weight:traitCollection:)` (Dynamic Type via UIFontMetrics, capped at 72 pt,
semibold under Bold Text), `font.unscaledFont(size:weight:)`,
`font.font(size:weight:dynamicTypeSize:)` for SwiftUI.

## Listening

The voice pack is `timing-<ID>.json` beside the Bible data plus `<file>.m4a` audio
(docs/DATA_FORMAT.md, "Voice pack"). Resources are flattened into the bundle root, so a track's
audio is `Bundle.main.url(forResource: track.file, withExtension: "m4a")`. A track is any run of
verses (with the current voice, one chapter); nothing here assumes one chapter per track.

### AudioPlaying (`@MainActor` protocol, the app implements it with AVFoundation)

| Member | What |
|---|---|
| `load(file: String) -> Bool` | Load `<file>.m4a` at time 0, **paused**. false when missing or unreadable (then nothing is loaded). |
| `play() -> Bool`, `pause()` | `play` returns false when playing could not start (for example during a phone call); the model then shows paused and sets `problem` to `.couldNotPlay`. |
| `seek(toMs: Int)` | Does not change play/pause. |
| `setRate(_: Double)` | Pitch kept (spoken-audio time pitch). Must not start playback while paused. |
| `currentMs: Int`, `isPlaying: Bool` | Time in the loaded track. `isPlaying`: asked to play and not paused. |
| `onTrackFinished: (@MainActor () -> Void)?` | Call it when the loaded track plays to its end. `ListeningModel.attach` sets it. |

### ListeningModel (`@MainActor @Observable`, `model.listening`)

Holds all listening state and logic. The app attaches the player once at launch and calls
`tick()` many times a second (display link or periodic time observer) while `isActive`.

| Member | What |
|---|---|
| `attach(_: any AudioPlaying)` | Call once at launch. Sets `onTrackFinished` and the saved rate. |
| `isAvailable: Bool` | A player is attached and a voice is bundled. Hide all listening UI when false. |
| `canListen(at: VerseRef) -> Bool` | Show "Listen from here" for this verse: the verse is in the voice pack and its audio file is present (`audioFileAvailable`, set by the app). Reads the book's timing file on first ask; the app preloads it for the book being read. |
| `audioFileAvailable: (String) -> Bool` | Whether a track's audio file is in the bundle. Defaults to true; the app wires it to the player. |
| `audioOutputWasReset()` | Call after the system resets media services and the app has dropped its players: pauses, reloads the track and seeks to the saved place. |
| `activeSleepMinutes: Int?` | The minutes option chosen for a running `.until` sleep timer, for the check mark. |
| `isActive: Bool` | A session is open: show the player bar. |
| `isPlaying: Bool` | |
| `currentVerse: VerseRef?` | Verse being read or paused on (tint it). nil when no session. |
| `currentWord: Int?` | Word being spoken, 0-based over the verse text split on single spaces (same split as `Note.wordIndex`, either spelling). nil before the verse's first word. Kept while paused. |
| `rate: Double` | One of `ListeningModel.rates` = `[0.75, 1, 1.25, 1.5, 1.75, 2]`. Saved. |
| `following: Bool` | The page follows the audio. When false during a session, the bar shows "Back to the reading". |
| `followToken: Int` | Bumped when the reader must bring `currentVerse` on screen now, without waiting for the word: `start`, `resume` that opens a session, `returnToReading`, and a skip, chapter jump or seek while `following`. Not bumped as the words advance: while `following`, the reader turns the page itself when `currentWord` passes the end of what is on screen. |
| `sleepTimer: SleepTimer` | `.off`, `.endOfChapter`, `.until(Date)`. Turns itself off when it fires. `sleepTimeRemaining: TimeInterval?` for `.until`. `ListeningModel.sleepTimerMinutes` = `[15, 30, 60]`. |
| `problem: ListeningProblem?` | `.unavailable`, `.noVoice(book:)`, `.missingAudio(file:)`; `.message` is interface text. Cleared by a successful start, play or skip. |
| `resumePoint: ListeningPosition?` | Where listening last was (`verse`, `ms` in its track, `rate`). Saved with the reading state; survives a relaunch. |
| `nowPlaying: NowPlayingInfo?` | Lock screen: `title` ("Genesis 1", the chapter of `currentVerse`), `album` ("Geneva Bible, 1599"), `elapsedMs`, `durationMs` (the track), `rate`, `isPlaying`. nil with no session. |
| `nowPlayingRevision: Int` | Bumped on start, play, pause, seek, skip, new track, rate, and when the spoken verse moves into another chapter inside one track. Refresh `MPNowPlayingInfoCenter` on change (it extrapolates time itself). |
| `start(at: VerseRef) -> Bool` | "Listen from here": opens a session (or moves it), seeks to the verse, plays, `following = true`. false and `problem` set when it cannot (no voice, missing file); a session is not opened then. |
| `start(at: VerseRef, word: Int?) -> Bool` | As `start(at:)`, from that word of the verse (0-based, split on single spaces). The play button uses it when the page begins mid-verse, with the first word on the page. An unknown word starts the verse. |
| `resume() -> Bool` | Play. A `.until` sleep timer that ran out while paused is cleared first. With a session: carries on from the same word. With none: reopens at `resumePoint` (verse and time) and plays. false when there is nothing to resume: then call `start(at:)` with the first verse on the page. |
| `pause()`, `togglePlay()` | Pause keeps verse, word and page; saves. |
| `skipVerse(_ delta: Int)` | -1 back, +1 forward; crosses tracks and books; keeps play/pause. Back at Genesis 1:1 restarts it; forward at the last verse does nothing. |
| `nextChapter()`, `previousChapter()` | Lock screen buttons. Previous goes to the start of the current chapter, or to the previous chapter when within `restartChapterThresholdMs` (3 s) of the start. |
| `seek(toTrackMs: Int)` | Lock screen scrubber, within the current track. |
| `setRate(_:)` | Snaps to the nearest of `rates`. |
| `setSleepTimer(_: SleepTimer)`, `setSleepTimer(minutes:)` | |
| `stop()` | Closes the session (bar goes); keeps the place in `resumePoint`. |
| `stopFollowing()` | The reader calls it when the person turns a page by hand during a session. |
| `returnToReading()` | "Back to the reading": `following = true`, bumps `followToken`. |
| `tick()` | Reads the player time; updates `currentVerse`/`currentWord`; moves to the next track at the end of one (also on `onTrackFinished`); after Revelation 22 it pauses on the last word (play then replays the last verse); applies the sleep timer (end of chapter pauses when the chapter of the spoken verse changes, at the start of the new chapter); saves the position at most every 5 s while playing (and at once on pause, stop, rate change). |
| `savedPosition: ListeningPosition?` | What `saveNow` writes: the live place in a session, else `resumePoint`. |

Interruptions, route changes and remote commands are app-side: call `pause()`, `resume()`,
`togglePlay()`, `skipVerse(_:)`, `nextChapter()`, `previousChapter()`, `seek(toTrackMs:)`. The app
registers next and previous track (chapter) on the lock screen and no skip-interval commands,
because iOS shows the skip pair in place of the track pair; skip by verse is on the player bar.

`PlayerBarMetrics.height` (64 pt): the height the player bar occupies at the bottom of the page
area, inside the safe area. While `listening.isActive`, the reader shrinks its page area by it
(and keeps the place); the bar is laid out inside it.

### TimingStore (`final class`, thread-safe, synchronous)

`AppModel` builds one (`listening.timing`); the interface rarely needs it directly.
`TimingStore(store:)` (files beside the Bible data), `TimingStore(directory:bookIDs:)`,
`TimingStore(bookIDs:timings:)` (in memory), `.empty`. A book's file loads on first use (Psalms,
the largest, about 30 ms in a debug build) and stays cached; the model preloads the next book off
the main actor while the last track of a book plays.

`isAvailable`, `booksWithTiming`, `hasTiming(bookID)` (cheap), `timing(of: bookID) throws ->
BookTiming` (`TimingStoreError.noTiming(book:)` when the book has no file, `.unreadable` when it
cannot be decoded; every lookup below returns nil for such a book rather than throwing),
`locate(VerseRef) -> VerseLocation?` (`track: TrackID`, `file`, `trackMs`, `startMs`,
`verseIndex`), `timing(of: VerseRef) -> VerseTiming?`, `wordStartMs(_:word:)`,
`position(in: TrackID, atMs:) -> SpokenPosition?` (`verse`, `verseIndex`, `word?`: the verse is
the one whose word was spoken last: between a verse's `startMs` and its first word the result is
still the verse before on its last word, so the mark never blinks off between verses; the word is
nil only before the first word of a track's first verse, while the heading is spoken), `track(_: TrackID) ->
VoiceTrack?` (`id`, `file`, `durationMs`, `verses`, `ref(at:)`, `firstVerse`, `lastVerse`),
`firstTrack`, `lastTrack`, `track(after:)` / `track(before:)` (cross books, skip books with no
voice, nil at the two ends), `verse(after:)` / `verse(before:)` (listening order),
`chapterStart(containing:)`, `nextChapterStart(after:)`, `previousChapterStart(before:)`,
`nextBookWithTiming(after:)`, `isLastTrackOfBook(_:)`, `preload(bookID)`.

## My notes

A personal note (`PersonalNote`: `ref`, `text`, `created`, `modified`, `id` = `ref`) is plain text
on one verse, at most one per verse, kept exactly as typed. Saved in `library.json` with the
bookmarks and highlights (schema 2; a schema 1 file loads with no notes and keeps everything
else; it is rewritten as schema 2 on the next change). Separate from the Geneva notes
(`notes(for:)`).

| AppModel member | What |
|---|---|
| `note(for: VerseRef) -> PersonalNote?` | |
| `setNote(_ text: String, for: VerseRef)` | Saves at once (call it as the person types). Empty or whitespace-only text deletes the note. An edit keeps `created` and sets `modified`. Bumps `contentRevision` only when the verse gains or loses a note. |
| `deleteNote(_: VerseRef)` | Same as `setNote("", for:)`. Ask first in the interface. |
| `myNotes(order: NoteOrder = .newestFirst)` | `.newestFirst` (by `modified`) or `.bibleOrder`. `NoteOrder` is `CaseIterable` with `displayName`. |
| `searchMyNotes(_ query: String, order:)` | Notes whose text contains `query`, ignoring case and diacritics. Empty query: all. |
| `notedVerses(in: ChapterRef) -> Set<Int>` | Verse numbers carrying a note: draw the margin mark (secondary colour, outer margin). |
| `myNotesExport(order: NoteOrder = .bibleOrder) -> String` | Plain text for Share: a title line, then per note the reference, the verse in quotes (spelling per settings), and the note, blank lines between. |

`SavedLibrary` has the same operations as values: `notes`, `note(for:)`, `setNote(_:for:date:)`,
`removeNote(_:)`, `notes(order:)`, `searchNotes(_:order:)`, `notedVerses(in:)`.

## Rating prompt

The rule is in `RatingGate` (a value type: dates and chapters in, a yes or no out); what it
remembers is `RatingRecord`, saved as `rating` in `reading-state.json` (absent in older files)
and never in the library that goes to iCloud. docs/SPEC.md, "Asking for a rating", has the rule
in words. Both `AppModel` initialisers take `appVersion: String = ""`.

| AppModel member | What |
|---|---|
| `appCameToFront()` | Call at launch and each time the scene becomes active. Until it is called nothing is counted and the prompt is never offered (previews, scripted debug launches). |
| `appWentAway()` | Call when the scene goes to the background, before `saveNow()`. |
| `ratingMoment: Int` (read-only) | Bumped at a calm moment when the prompt may be asked for: a chapter read to its end by a page turn by hand with nothing playing, or the listening session closed. Observe it, wait for the page to settle, check `canAskForRatingNow` again, ask the system, then call `ratingWasAsked()`. |
| `canAskForRatingNow: Bool` | The gate allows it, and nothing is playing and no verse menu or notes are open. The interface adds what only it knows (a control's sheet, the first-run hint, the scene not being active). |
| `ratingWasAsked()` | The app asked the system. This version will not ask again. Saves. |
| `chaptersFinishedForRating: [ChapterRef]` | For tests and diagnostics. |

`readerDidShow(_:fraction:hideControls:)` counts a chapter as read only when `hideControls` is
true (a turn by hand); the reader passes false for a turn made by following the voice.

## Examples

Reader reports a page turn:
```swift
func pageDidSettle(topVerse: VerseRef) {
    model.readerDidShow(topVerse)          // saves; does not bump jumpToken
}
```
Controls jump (and the reader follows):
```swift
if let parsed = model.parseReference(query) { model.go(to: parsed) }
// Reader: .onChange(of: model.jumpToken) { showPage(containing: model.position, animated: false) }
```
A highlight is added (and the page redraws):
```swift
model.highlight(verse, color: .yellow); model.selection = nil
// Reader: .onChange(of: model.contentRevision) { retypesetVisibleChapters() }
```
Listening:
```swift
model.listening.attach(AVAudioOutput())            // at launch (app type implementing AudioPlaying)
model.listening.start(at: verse)                   // "Listen from here"
if !model.listening.resume() { model.listening.start(at: firstVerseOnPage) }  // play button
// While isActive: a display link calls model.listening.tick().
// Reader: .onChange(of: model.listening.followToken) { show page holding currentVerse }
// Reader: while following, turn the page when currentWord passes the last word on screen;
//         on a page turned by hand during a session: model.listening.stopFollowing()
```
