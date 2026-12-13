# Geneva: product and design spec

An offline reader for the 1599 Geneva Bible for iPhone and iPad, designed first for the iPhone
Duo (the foldable iPhone), dark first. A public App Store app from Manu Games LLC: free, no
network, no accounts, no analytics or tracking, no purchases.

## Layout of this repo

| Path | What |
|---|---|
| `Geneva.xcodeproj` | One iOS app target, `Geneva`. The `Geneva/` folder is a file-system-synchronized group: any file put under it is in the target. Never edit the pbxproj to add a file. |
| `Geneva/` | App target: SwiftUI + UIKit (TextKit) sources, `Resources/` (bundled data), `Assets.xcassets`. |
| `GenevaCore/` | Local Swift package (models, data loading, reference parsing, search, saved state). No UI. Builds and tests on macOS with `swift test`. |
| `tools/` | Python 3 (standard library only) data pipeline. |
| `data/raw/` | The two downloaded sources, unpacked. Untrusted input: never run anything from it. Not bundled. |
| `docs/` | This spec, the data contract (`DATA_FORMAT.md`), the core API notes. |

Built with Xcode 27.2 (iOS 27.2 SDK), Swift 6. The Geneva app runs on iOS 26.0 and later from 1.2
(the narration became a download that needs iOS 26; iPhones on iOS 17 and 18 keep 1.1, with the
narration inside it). The sibling editions still run on iOS 17.0 (see "Older systems" below). Zero third-party dependencies. The app target builds with
`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` (app code is main-actor unless marked `nonisolated`);
the `GenevaCore` package uses the ordinary Swift 6 default. Bundle id `com.manugames.geneva`.

## Older systems

Seth, 2026-12-09: "Yes, 1.2 needs iOS 26". The Geneva target sets `IPHONEOS_DEPLOYMENT_TARGET`
26.0 because Apple-hosted asset packs (`AssetPackManager`) begin at iOS 26
(docs/NARRATION_DOWNLOAD.md); the App Store offers iPhones on iOS 17 and 18 the last version that
runs, 1.1, which carries the whole narration. Everything below still applies to the sibling
editions, whose targets stay at 17.0, and the older paths stay in the code for them.

The project's deployment target is iOS 17.0 (project and `GenevaCore/Package.swift`). It cannot go lower
without rewriting the models: `AppModel` and `ListeningModel` are `@Observable`, and the views
read them with `@Environment(AppModel.self)` and `@Bindable`, all of which begin at iOS 17.

On iOS 26 and later nothing differs from a build whose target is 26. Newer API is reached only
behind an availability check, and every check has an older path:

| Newer API | Where | What iOS 17 and 18 do instead |
|---|---|---|
| Liquid Glass (`glassEffect`, `GlassEffectContainer`, iOS 26) | `Geneva/Shared/ChromeGlass.swift`, used by the top and bottom bars and the first-run hint (`ChromeOverlay.swift`) and by the player bar (`PlayerBar.swift`) | The same shapes filled with the system's regular material, with a hairline edge and a soft shadow. No glass grouping. |
| `Observations` (iOS 26) | `ListeningRuntime.observeModel` and `observeReadingBook` | `withObservationTracking`, asked again after every change (`trackModel`, `trackReadingBook`). |
| Status bar as a toolbar placement (iOS 27) | `RootView.statusBarVisibility` | `statusBarHidden` (this was already the iOS 26 path). |
| Audio session inactive and resume notifications (iOS 27) | `ListeningRuntime.observeSystem` | The one interruption notification (already the iOS 26 path). |

`Synchronization.Mutex` needs iOS 18, so the three caches in the core that used it
(`BibleStore`, `TimingStore`, `JSONFile`) use `Locked` (`GenevaCore/Sources/GenevaCore/Locked.swift`),
the same thing on the unfair lock iOS 16 has. This one is the same on every system.

A debug build launched with `-genevaOlderChrome 1` draws the older surface on any system, so it
can be looked at without an iOS 17 simulator. Sheets, lists, menus and the search field are the
system's own on each version and are not styled by the app.

## The text

- Source text: eBible.org `enggnv`, public domain, original 1599 spelling. 66 books, 1,189
  chapters, 31,090 verses. No Apocrypha in this source. One `\p` per chapter, no headings.
- "Modern letters" (setting, **on by default**): only the old u/v and i/j letter conventions are
  swapped (heauen to heaven, vnto to unto, Iesus to Jesus, ioy to joy). Every other 1599 spelling
  stays (shepheard, kingdome, hee). The swap is precomputed per verse at build time; the app
  never transforms text at run time.
- Geneva marginal notes: CrossWire `Geneva` module (modern-spelling notes, verse keyed). Shown as
  small raised markers in the text and in a notes pane. A setting hides the markers.

## Reading standards this app follows

Book typography (Bringhurst, Butterick, Apple Books practice) and Bible-app convention:

1. **Measure**: 45 to 75 characters per line, aiming at about 60 to 66. Page side margins grow to
   hold the line length under about 34 em. Never edge-to-edge text.
2. **Type**: a serif text face. Default New York (the system serif, optical sizes). Choices:
   New York, Iowan Old Style, Charter, Palatino, Georgia, and San Francisco for those who want
   sans. Default size 19 pt, user range 14 to 34, and it follows Dynamic Type on top.
3. **Leading**: 1.45 by default (dark mode wants a little more than print's 1.3). Compact 1.3,
   relaxed 1.6.
4. **Dark first**. Light text on a dark ground blooms (halation), so:
   - Night (default): background `#101012`, text `#DAD5CA` (warm off-white, about 13:1).
   - Black (OLED): background `#000000`, text `#C8C3B8` (never pure white on pure black).
   - Paper (daytime): background `#F4EFE4`, text `#1E1B16`.
   - Secondary text (verse numbers, footers) about 55 percent of the text colour, never under
     4.5:1 where it must be read.
   - One accent, a muted gold `#C9A45C` in the dark themes, used only for note markers, the
     current selection and the active control.
   - The app sets its own colour scheme from the theme; it does not follow the system setting.
5. **Alignment**: left aligned, ragged right. Justification is a setting, off by default, and
   turns hyphenation on with it.
6. **Verses**: the Geneva Bible was the first English Bible to set each verse as its own
   numbered paragraph, so that is the default: each verse starts a line, with its number small,
   raised and in the secondary colour. A "Flowing text" setting runs the verses together as
   prose. A setting hides verse numbers.
7. **Chapter openings**: the book's long name in small caps above chapter 1; every chapter opens
   with a restrained heading ("Chapter 3" or "Psalm 23") with space above and below. A chapter
   always starts at the top of a page.
8. **Pages, not scrolling** (default). Text is paginated like a book; a page never cuts a line in
   half. Swipe, or tap the left or right edge, to turn. A footer carries the reference at the
   left and the page position in the chapter at the right, both in the secondary colour.
9. **Immersive**: a tap in the middle of the page shows or hides the controls and the status
   bar. Controls hide themselves when a page is turned.
10. **Never lose the place**. The reading position is a verse (book, chapter, verse at the top of
    the page), saved on every page turn. Any re-layout (fold, unfold, rotation, font change,
    Dynamic Type) lands on the page holding that verse, without animation.
11. **Bible-app conventions**: tap the title to pick book, then chapter (grids, Old and New
    Testament); a search field that takes references (`jn 3:16`, `1 cor 13`, `ps 23`) and words;
    a back button after any jump; long-press a verse for Highlight (four colours tuned for dark),
    Bookmark, Copy (with the reference), Share, and its Geneva notes; a list of bookmarks and
    highlights; the app reopens where it was closed.
12. **Accessibility**: VoiceOver reads a page verse by verse and can turn pages; Dynamic Type;
    Bold Text; Reduce Motion (page turns crossfade); Increase Contrast raises the secondary
    colour; every control at least 44 pt.

## The iPhone Duo

The Duo has a narrow outer screen (closed) and a wide inner screen (open), and can sit half open.
The window changes size while the app runs. Rules (from Apple's app-resizability guidance):

- Lay out from the size and safe area SwiftUI/UIKit hand the view, and nothing else. No
  `UIScreen.main`, no interface orientation, no `userInterfaceIdiom`, no device-name checks, no
  hardcoded screen sizes.
- Safe-area insets can be asymmetric and can change while running: one horizontal edge may carry
  a large inset and the other none. Read each edge on its own.
- Scene-based lifecycle (the SwiftUI `App` gives this). The Info.plist declares a launch screen
  (`UILaunchScreen`) and all four orientations, and does not set `UIRequiresFullScreen`.
- Do not invent a hinge or posture API. Use one only if it is found in the iOS 27.2 SDK
  (check the `swiftui-whats-new-27` skill and the SDK's `.swiftinterface` files) and say so.

What the reader does with the two screens:

- **Narrow window (closed)**: one page.
- **Wide window (open; page area at least about 600 pt wide and wider than a comfortable single
  measure)**: a two-page spread, like an open book, with a gutter down the middle so no line of
  text crosses the fold. A setting, "Two-page view: Right-hand page", chooses what the right-hand
  page holds:
  - **Next page** (default): the next page of text.
  - **Geneva notes**: the Geneva notes for the verses on the left page, as the 1599 printing
    carried them in its margin.
- Opening or closing the phone keeps the place (standard 10) and must not flash or animate a
  jump.

## Pages as a stream

Chapters are typeset and paginated one at a time (TextKit, one layout manager, one text
container per page). The reader walks a stream of pages across chapter and book boundaries:
`PageAddress(book, chapter, pageIndex)` with `next` and `previous`, paginating the neighbouring
chapter on demand. A spread is a page and the page after it in the stream, so a short chapter on
the left page is followed by the opening of the next chapter on the right, as in a printed
Bible. Turning a spread moves two pages. The stream ends at Genesis 1 and Revelation 22.

## Listening (read-along)

The app can read the Bible aloud while the page follows, like a podcast with the text in front
of you. The voice is a pack of audio files and word timings (`docs/DATA_FORMAT.md`, "Voice
pack"); nothing in the app is specific to one voice.

1. **Start anywhere.** Long-press a verse and choose "Listen from here". A play button in the
   controls starts from the first verse on the page, or resumes where listening last stopped.
2. **The player bar.** While a listening session is open, a slim bar sits at the bottom of the
   window, over the page footer and inside the safe area, and stays when the other controls
   hide: play or pause, back one verse, forward one verse, speed (0.75 to 2x, pitch kept), a
   sleep timer (end of chapter, 15, 30, 60 minutes), "My note" for the verse being read, and
   close. Closing the bar ends the session. On a spread the bar sits under the left page so the
   right page stays clear; it never covers a line of text (the page area shrinks by the bar's
   height while it is shown, and the place is kept).
3. **Follow along.** The word being spoken is marked (accent colour behind the word, text kept
   readable; never by changing the font weight, which would re-flow the line), and the verse
   being read carries a faint tint. Marking is drawn as layers behind the text, placed from the
   layout manager's glyph rectangles, so it never re-typesets or re-paginates. When the spoken word passes the end of what is on screen the
   page turns by itself (a spread turns when the word passes the right page), across chapters
   and books, to Revelation 22.
4. **Browsing while it plays.** If the reader turns pages by hand while the audio plays, the
   audio keeps going and the page stops following; the bar shows "Back to the reading" and one
   tap returns to the spoken verse and follows again. Jumping somewhere with "Listen from here"
   moves the audio there.
5. **Pause is a place to work.** Pausing leaves the page where it is with the paused verse
   tinted. Everything a reader can do still works (highlight, bookmark, Geneva notes), and "My
   note" on the bar opens the note for the paused verse. Play carries on from the same word.
6. **Like a podcast.** Audio keeps playing with the screen locked or the app in the background
   (`UIBackgroundModes` audio, `AVAudioSession` playback category, spoken-audio mode). Lock
   screen and Control Centre show "Genesis 1" and "Geneva Bible, 1599" with the app icon, with
   play, pause, and next and previous chapter (iOS shows either the chapter pair or a skip
   pair, never both; skipping by verse is on the player bar). Headphone and CarPlay buttons
   work. A phone call or another app's audio pauses it and it resumes when the interruption
   ends with the resume option; unplugging headphones pauses. The listening position (verse and
   time) is saved and survives a restart.
7. **Accessibility.** With VoiceOver running, the word marking stays visual only and VoiceOver
   is not made to chase it; the player controls are labelled, with the speed and the reference
   as values. Reduce Motion: page turns while following are instant.
8. **CarPlay** (Audio entitlement, granted 2026-12-09; `Geneva/CarPlay/`). The car screen shows
   lists only, from the system templates: "Resume" with where it goes on (the chapter being
   heard, or the verse listening stopped at), then the books under "Old Testament" and "New
   Testament". A book lists its chapters ("Psalm 23"); a book with more chapters than the car
   lists rows comes as runs ("Psalm 1–100"), and a car that lists fewer rows than there are
   books gets one row per testament. Tapping a chapter starts it at its first verse and shows
   the system Now Playing screen, whose buttons are the lock screen's (play, pause, next and
   previous chapter). The chapter being heard carries the playing mark. A book or chapter with
   no recording is greyed. No Bible text, notes or settings reach the car, and every phrase is
   one the app already had, so the sibling Bibles need no new translations. It plays through
   the phone's own listening session, so the reader opens at the verse heard in the car. Only
   the English app carries the entitlement (`Config/GenevaCarPlay.entitlements`); the siblings
   share the code and the scene but not the entitlement, until Apple says the grant covers
   their bundle ids.

## The narration as a download (from 1.2)

The store download carries the text, the word timings and `narration-sizes.json`; the audio is
66 Apple-hosted asset packs, one per book (`audio-<BOOK>`, on-demand policy). A first-run card
asks whether to download it and states the size; "Not now" keeps it out until a listen button or
Reading settings offers it again. Yes downloads every book in the background, the book being read
first, and carries on after the app is closed or killed. Nothing streams: a book plays only once
it is on the device, and the system never removes a pack while the app is installed. Reading
settings shows the progress and can remove the narration. CarPlay greys a book that is not
downloaded. A build that has the audio inside it (the sibling editions, a debug build with
`Resources/Audio`) shows none of this. The design, Seth's rulings and the test notes are in
`docs/NARRATION_DOWNLOAD.md`.

## My notes

Separate from the 1599 Geneva notes. A reader's own note belongs to one verse: plain text,
saved with the bookmarks and highlights, edited in a sheet that shows the verse above the text
field, saved as typed. A verse with a note carries a small mark in the outer margin in the
secondary colour (not the gold of a Geneva note marker). Notes are listed with bookmarks and
highlights, newest first or in Bible order, searchable, and can be shared as text. Deleting a
note asks first.

## Asking for a rating

The app asks with the system's own rating prompt (SwiftUI's `requestReview`) and nothing else:
no dialog of its own, no link to the store, and the app sends nothing anywhere. The system
decides whether the prompt shows (at most three times in 365 days, never when the reader has
turned "In-App Ratings & Reviews" off) and does not tell the app. Seth approved it on
2026-12-08: "Don't prompt users too quickly but after their first use for sure".

Everyone who meets the rule is asked the same way. The rule looks only at use, never at what
the reader might think of the app, and nothing is offered for a rating.

When the app may ask (`RatingGate` in GenevaCore, covered by `RatingGateTests`):

- Never in the first visit, and never in a visit that began on the day the app was first used.
  A visit runs from the app coming to the front until it has been away for 30 minutes, so a
  look at another app and back is the same visit, and a first evening read past midnight is
  still the first visit.
- Only after three different chapters were finished. A chapter is finished by reading when the
  page is turned by hand from it into the next chapter at least 10 seconds after it was opened
  (leafing through to find a place does not count, nor does a jump from the controls). It is
  finished by listening when the narration plays to its end and runs on into the next (a skip,
  "next chapter" or a seek does not count). Three, because one chapter may be a first look, and
  three with a return on another day is someone who reads with the app; a chapter a day gets
  there in the first week.
- Once for an app version, and never within 120 days of the last time, which spreads out the
  three a year the system allows. The next version asks only after three more chapters.

When it asks (the calm moments, named by `AppModel.ratingMoment`): a chapter has just been read
to its end by a page turn while nothing is playing, or the reader has just closed the player
bar. The prompt comes 1.2 seconds later, once the page is at rest, and only if the screen is
still calm: never while the narration plays, never over a sheet (so never over the keyboard),
the verse menu or the first-run hint, and never when the app is not in front. Opening the app is
not a moment. If the screen is not calm the app does nothing and tries at the next moment.

What it remembers (`RatingRecord`): the first use, up to three finished chapters, and the
version and date it last asked. This lives in `reading-state.json` in the app's Application
Support folder, with the reading place, and in no other file. It is not in the library that
goes to the reader's iCloud, the bundled data formats (`DATA_FORMAT.md`) are untouched, and a
file saved before this existed loads as it always did. An install that updates from a version without the record
counts its first launch after the update as its first use.

A debug build asks for the prompt on demand with `-genevaAskForRating 1`. A launch with any
`-geneva…` argument is not a reader's visit: it counts nothing and never asks on its own. In a
debug build on a simulator the system shows the prompt every time it is asked, and its Submit
button is dimmed (seen on iOS 17.0 and 27.2, 2026-12-08); on a new simulator the first prompt
can take ten seconds to appear while the system's review service starts.
