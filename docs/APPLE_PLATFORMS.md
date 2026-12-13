# Apple TV, Apple Vision Pro, Mac and Apple Watch

Every edition (Geneva, Martin, Reina-Valera, Diodati) runs on five Apple platforms. All of them need
version 26.0 or later, the iPhone and iPad app included (the narration download needs iOS 26). Code for one platform is
fenced with `#if os(...)` (or `targetEnvironment(macCatalyst)`), never `#available`.

| Platform | Target (English; siblings are `<Edition>…`) | Bundle id | What it is |
|---|---|---|---|
| iPhone, iPad | `Geneva` | `com.manugames.geneva` | The full app ([`SPEC.md`](SPEC.md)) |
| Mac | `Geneva` built for Mac Catalyst | `com.manugames.geneva` (same) | The iPad app in a Mac window, with menus and keyboard shortcuts |
| Apple TV, Apple Vision Pro | `GenevaReadAlong` (one multiplatform target) | `com.manugames.geneva` (same) | The read-along: the Bible read aloud, word by word, large |
| | `GenevaReadAlongDownloader` | `com.manugames.geneva.NarrationDownloader` | Background Assets extension for the narration packs |
| | `GenevaTopShelf` (tvOS only) | `com.manugames.geneva.TopShelf` | The Top Shelf: Continue and today's reading |
| Apple Watch | `GenevaWatch`, embedded in `Geneva` | `com.manugames.geneva.watchkitapp` | Verse of the day, reading on the wrist, today's reading, verse notifications, Now Playing |
| | `GenevaWatchWidgets`, embedded in `GenevaWatch` | `com.manugames.geneva.watchkitapp.widgets` | Watch-face and Smart Stack widgets |

One app record per edition covers iPhone, iPad, Mac, Apple TV and Apple Vision Pro, so a reader who
has the app on one gets it on the others.

## Apple TV and Apple Vision Pro: the read-along

Written for a child learning to read with a parent on the sofa. The screen shows one chapter in very
large type; as the narration plays, the spoken word sits on a solid pill in the accent colour and
the page scrolls to keep that line about a third of the way down. Nothing else moves.

- **Home**: continue where you left off (the same place the iPhone keeps, through iCloud), today's
  reading of the plan you follow, choose a passage; text size, pace and theme.
- **Picking**: Continue and today's reading first, then every book (Old and New Testament), then its
  chapters; one-chapter books open straight away.
- **Reading**: starts listening as soon as the chapter opens; the Siri Remote's map is below. Text
  size has four steps (48 to 96 points on TV), pace three (slower 0.75×, normal, faster 1.25×). At
  the end of a chapter the voice goes on, and the page follows.
- **Vision Pro**: the same reader in a window, with the controls in a glass ornament below it
  (text size and pace are menus there).
- **No study notes**: the read-along never shows them, and the Release build does not contain them.
- **Saved state**: the same as the iPhone app's, and the library and plans sync through the reader's
  iCloud. Apple TV gives an app no lasting local storage beyond a small UserDefaults, so there the
  place and settings sit in Caches, which the system may clear when space runs low.

Code: [`ReadAlong/`](../ReadAlong) (`Shared/`, `TV/`, `Vision/`), plus the iPhone app's player,
narration packs, Now Playing, iCloud, colours and fonts, which the target takes from `Geneva/` by
name (`tools/platform_targets.py` explains how). Word layout and timing logic live in GenevaCore
(`ReadAlongText.swift`) with tests.

### The Siri Remote

Everything works from the Siri Remote (both generations: the clickpad's ring and the touch
surface do the same), without looking at it, and Back never goes more than one screen. A game
controller works through the focus engine (A selects, B goes back) and its Menu (start) button
plays and pauses; that last is checked by reading the code only (the simulator has no controller).
Control Center, the iPhone's Remote, a TV's own remote over HDMI-CEC and Siri ("pause") reach the
same commands through `MPRemoteCommandCenter`: play, pause, skip back and forward a verse, previous
and next track a chapter. Each row below is a test in `ReadAlongUITests/ReadAlongRemoteTests.swift`.

| Where | Press | Does | Test |
|---|---|---|---|
| Reader | Play/Pause | Pauses, plays | `testPlayPauseTogglesInTheReader` |
| Home | Play/Pause | Carries on at the place, reading (before anything has been read: today's plan reading) | `testPlayPauseOnHomeCarriesOnAtThePlace` |
| Books, chapters | Play/Pause | Opens the focused book or chapter, reading | `testPlayPauseOnAPickerOpensTheFocusedChapter` |
| Reader, bar away | Click | The bar comes back, Play focused | `testAClickBringsTheBarBack` |
| Reader, bar away | Left / right (press or swipe) | A verse back / on | `testLeftAndRightMoveAVerse` |
| Reader, bar away | Left / right held (half a second) | A chapter back / on | `testHoldingLeftOrRightMovesAChapter` |
| Reader, bar away | Up / down | The bar comes back | `testUpOrDownBringsTheBarBack` |
| Reader, bar up | Back | Puts the bar away; stays in the reader | `testBackPutsTheBarAwayFirst` |
| Reader, bar away | Back | Back one screen (the chapters or Home it came from), focus where it was | `testBackFromTheReaderGoesBackOneScreen` |
| Home | Back | Leaves for the Apple TV Home Screen | `testBackOnHomeLeavesTheApp` |
| Reader, bar | Chapters | The chapter grid over the reader, the chapter being read focused; Back returns to the reader | `testChaptersFromTheReaderComeBackToIt` |
| Reader, bar | Sleep timer | Off, end of chapter, 15, 30, 60 minutes | `testTheSleepTimerSteps` |
| Anywhere | TV button, Siri | The system's; the app never sees them | |

The bar: previous chapter, previous verse, play/pause, next verse, next chapter, then text size
(four steps), pace (slower, normal, faster), sleep timer and chapters. It steps aside six seconds
after the last press while the voice reads. With Reduce Motion it fades instead of sliding. A
timed sleep timer fades the voice out over its last eight seconds, then pauses; "end of chapter"
pauses where the chapter ends. Otherwise the voice goes on into the next chapter by itself.
Nothing in the reader deletes anything or opens settings; text size and pace step round and back.

Focus: Continue on Home, Play in the reader, Continue at the top of the books (then today's plan
reading, then the Old and New Testament), the chapter being read in the chapter grid. Going back
to a screen finds the focus where it was. While the voice reads the screen saver is held off; it
comes back on a pause, at the end, and when the app leaves the screen.

Accessibility: every control has a VoiceOver name, and the ones with a setting say it (text size,
pace, sleep timer); with the bar away, VoiceOver hears where the voice is. Bold Text makes every
weight of the reading page one step heavier. Increase Contrast uses the stronger secondary colour;
the spoken word (page colour on a solid accent mark) is at least 6.5:1 in every theme (a test).

### Top Shelf

With the app in the top row of the Home Screen, the Top Shelf shows "Continue" at the reader's
place and, when a plan is followed, today's reading, each as a card in the theme's colours.
Selecting one opens the reader there; Play starts the voice there (`AppLink` URLs in the app's own
scheme, which the read-along now registers). The app writes the summary (`WidgetSnapshot`) to its
App Group when the chapter changes and when it leaves the screen; the extension
([`TopShelf/`](../TopShelf)) reads only that. Bundle id `<app bundle id>.TopShelf`, App Group
`group.<app bundle id>`, tvOS only.

Seen on the Apple TV simulator (`testTheTopShelfShowsThePlace`: the Continue card at Psalm 23 above
the app's icon, and selecting it opens the reader there). The extension's product type is the
plain `com.apple.product-type.app-extension`: with `tv-app-extension` Xcode links it with an entry
point that never answers the Home Screen, which then shows the static image.

### The narration a book at a time

An Apple TV has little room, and the whole narration is about 1.1 GB, so the read-along never
downloads all of it. `NarrationOnDemand` (GenevaCore) asks once, on the first chapter that needs
it ("Listen on this device?"), then downloads each book's Apple-hosted asset pack when you choose
it, prefetches the next book near the end of the last chapter, and removes books not listened to
lately so the narration stays under about 300 MB. Reading never needs a download. Failures show a
short message with Try again (no connection, no space, other). The answer and the recent books are
kept in `narration-on-demand.json` in Application Support. Tests: `NarrationOnDemandTests`.

The asset packs are the same ones the iPhone app uses ([`NARRATION_DOWNLOAD.md`](NARRATION_DOWNLOAD.md));
App Store Connect must have them for tvOS and visionOS too. Debug builds carry the narration in the
app when it is on the Mac, so the simulator plays without a download; `-readAlongAsDownload 1`
makes a Debug build behave as the store build does.

## AirPlay: the iPhone or iPad on the TV

For a family with an Apple TV (or a TV that takes AirPlay) but without the TV app installed.

- **The voice**: the player bar has the system's AirPlay button (`AirPlayButton.swift`, labelled
  "AirPlay"). The narration then plays on the speaker or TV chosen; Now Playing, the lock screen
  and the remote commands go on working, and the phone stays the remote. The audio session is
  `.playback`, `.spokenAudio`, with the long-form policy, as Apple asks of spoken-word apps, so
  AirPlay 2 speakers and Apple TVs are offered. The TV and Vision Pro read-along use the same
  policy. On a Mac the button offers the Mac's own AirPlay outputs. visionOS has no route button
  for apps (`AVRoutePickerView` is not there): on Vision Pro, AirPlay is chosen in Control Center.
- **The words**: while the phone shows its screen on a TV (AirPlay screen mirroring from Control
  Center, or a cable), the app puts the read-along page on the TV instead of a copy of the phone:
  the chapter the voice is in, very large, the spoken word marked, following the narration
  (`Geneva/ReadAlong/ExternalReadAlong.swift`, a scene of the role
  `UIWindowSceneSessionRoleExternalDisplayNonInteractive` declared in `Config/Info.plist`; the
  page view is the TV app's own, `Geneva/ReadAlong/ReadAlongPassage.swift`). The phone keeps its
  own reader and player bar, with a small "Showing on <name>" line at the top. The name is the
  AirPlay receiver's, else "the other screen". Plain mirroring only returns if the scene cannot
  start (for example when the phone's model failed to load).

AirPlay is the system's: the app sends nothing itself and starts no connection, so the privacy
texts need no change.

## Mac

Mac Catalyst, not a separate macOS target: the reader is a TextKit view, and everything the iPad
app does (two-page spread, notes, search, plans, listening, iCloud) comes along unchanged. The Mac
build uses the same bundle id as the iPhone app (`DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER = NO`),
the "Scaled to match iPad" idiom, App Sandbox entitlements (`Config/<Edition>Mac.entitlements`,
plus ones for the widgets and the downloader), and no watch app or CarPlay.

[`Geneva/App/MenuCommands.swift`](../Geneva/App/MenuCommands.swift) adds the menus (also iPad
keyboard shortcuts):

| Menu | Item | Keys |
|---|---|---|
| App | Reading Settings… | ⌘, |
| Listen | Play / Pause | Space |
| | Previous Verse, Next Verse | ⌥←, ⌥→ |
| | Previous Chapter, Next Chapter | ⌥⌘←, ⌥⌘→ |
| | Faster, Slower, Normal Speed | ⌥⌘↑, ⌥⌘↓, ⌥⌘0 |
| | Back to the Reading | ⌥⌘R |
| | Stop Listening | ⌘. |
| Go | Books…, Search…, Saved…, Reading Plans… | ⌘L, ⌘F, ⇧⌘B, ⇧⌘P |
| | Previous Chapter, Next Chapter, Back | ⌘[, ⌘], ⇧⌘[ |

The window starts at least 640 × 560 with a unified toolbar.

## Apple Watch

Small, and built around what a Bible on the wrist is good for: a verse, a short reading, and the
phone's narration.

- **Verse of the day**: one verse a day from the curated list the verse notifications draw on
  (`VerseOfTheDay`, GenevaCore, with tests), the same on every device on a given date. At the top
  of the app, and as a watch-face / Smart Stack widget.
- **Reading on the wrist**: the verse of the day, the place you left off or a reading of today's
  plan opens its chapter at that verse, marked, in serif type that follows the watch's text size;
  the Digital Crown scrolls; the chapters before and after are at the end. The watch app carries
  the edition's Bible text (about 8 MB; no study notes, no narration), so this works without the phone.
- **Today's reading**: the plan's readings with ticks for the ones read, as the phone last sent
  them; also a widget (rectangular, circular gauge, inline). A plan day the phone sent yesterday
  is not shown as today's.
- **Verse notifications**: the iPhone's (docs/REMINDERS.md) pass to the watch as any iPhone
  notification does. They carry the category `geneva.verse`, which the watch draws with its own
  long look: the reference in the accent colour, the verse large. A tap opens the chapter on the
  wrist. The watch schedules none of its own, so nothing comes twice.
- **Listen on iPhone**: swipe a row, or the button at the end of a chapter; the phone plays from
  there (an `AppLink`, the same links the widgets and Siri use).
- **Now Playing**: the system's controls for the narration playing on the phone.

The iPhone app sends a `WidgetSnapshot` (the same summary its widgets show) with WatchConnectivity's
application context whenever it changes ([`WatchBridge.swift`](../Geneva/App/WatchBridge.swift));
the watch keeps the last one, and also takes it when it arrives with the app in the background. The
watch app writes `watch-feed.json` (`WatchFeed`: three weeks of verses with their words, and that
summary) into the App Group it shares with its widget extension ([`WatchWidgets/`](../WatchWidgets)),
which reads only that file. The message formats are in GenevaCore (`WatchLink.swift`,
`VerseOfTheDay.swift`) with tests.

The watch app needs the iPhone app (`WKRunsIndependentlyOfCompanionApp` NO). Listening on the watch
itself is left out: the narration is 1.1 GB and the phone already plays it.

## Adding a platform to an edition

```sh
python3 -I tools/platform_targets.py <edition> readalong   # Apple TV + Vision Pro app and downloader
python3 -I tools/platform_targets.py <edition> watch       # Apple Watch app and its widgets, embedded in the iOS app
python3 -I tools/platform_targets.py <edition> topshelf    # the Apple TV Top Shelf
python3 -I tools/platform_targets.py <edition> mac         # Mac Catalyst for the app and its extensions
swift tools/make_app_icon.swift … --large-screens ReadAlong/Icons/<edition>.xcassets
plutil -lint Geneva.xcodeproj/project.pbxproj
```

The script refuses to run twice for one edition and kind. The large-screen icons (tvOS layered
brand assets and Top Shelf, visionOS image stack) are generated, because the Icon Composer `.icon`
the iPhone app uses does not build for tvOS or visionOS.

## What to register (none of this is done by the build)

Per edition, with `<id>` the iPhone bundle id (`com.manugames.geneva`, `.martin`, `.reinavalera`, `.diodati`):

- The existing app id gains tvOS, visionOS and macOS (one record).
- `<id>.NarrationDownloader` is used on tvOS, visionOS and Mac as well as iOS.
- `<id>.TopShelf`: a new app id for the Apple TV Top Shelf extension (App Group below).
- `<id>.watchkitapp` and `<id>.watchkitapp.widgets`: new app ids for the watch app and its widgets.
- App Group `group.<id>` on every app and extension, the watch app and its widgets included (the
  read-along needs it for Background Assets; the watch widgets read their feed from it). On the Mac a sandboxed app's group may need the team-prefixed form; check
  when signing.
- iCloud key-value storage on the read-along (same container as the iPhone app) and the Mac build.
- App Sandbox on the Mac build, its widgets and its downloader.
- Asset packs uploaded for tvOS, visionOS and macOS.

The UI test bundle (`GenevaReadAlongUITests`) is never registered or shipped.

## Testing

- Core: `cd GenevaCore && swift test` (read-along text, narration on demand, watch link).
- The Siri Remote: the `GenevaReadAlongUITests` scheme on an Apple TV simulator drives the focus
  engine with `XCUIRemote`, a test per row of the remote map, plus walks with screenshots. A Debug
  build carries only the narration on the Mac (Genesis 1, John 1, Mark 1, Psalms 23 and 24 at the
  time of writing), so the tests read those chapters. Run it with `-parallel-testing-enabled NO`; `TEST_RUNNER_SHOTS=<dir>` saves screenshots.
- Builds: `-destination 'generic/platform=tvOS Simulator'`, `visionOS Simulator`, `watchOS
  Simulator`, and `'generic/platform=macOS,variant=Mac Catalyst'`.

### Launch arguments (Debug builds only)

Read-along (Apple TV, Vision Pro):

| Argument | Does |
|---|---|
| `-readAlongOpen "ps 23"` | Opens that chapter, reading aloud |
| `-readAlongScreen books\|chapters\|home` | Opens that screen |
| `-readAlongTextSize medium\|large\|larger\|largest` | Sets the text size |
| `-readAlongTheme night\|black\|paper` | Sets the theme |
| `-readAlongPace 0.75` | Sets the pace |
| `-readAlongAllow 1` | Answers yes to downloads as needed |
| `-readAlongSeedPlan "mcheyne\|343"` | Follows a plan from that day |
| `-readAlongAsDownload 1` | Treats the narration as a download, as a store build does |
| `-readAlongPlace "ps 22"` | Sets the place (Continue) without opening it |

Watch:

| Argument | Does |
|---|---|
| `-watchSample 1` | Shows a sample place and plan day; the simulator has no paired phone app |
| `-watchScrollTo today` | Scrolls to today's reading, for a screenshot |
| `-watchRead JHN.3.16` | Opens that verse on the wrist |
| `-watchNoticePreview 1` | Shows the verse notification's long look as the app's screen (the simulator will not show a pushed notification for an app that never asked permission) |

iPhone, AirPlay (this Xcode has no Simulator app, so no screen can be attached to a simulator):

| Argument | Does |
|---|---|
| `-genevaExternalPreview tv` | Shows the TV's read-along page in place of the app |
| `-genevaExternalPreview phone` | Shows the app with its "Showing on Living Room" line |

## Not yet checked on real hardware

A real Apple TV and Siri Remote (in particular that the play/pause button toggles once, not twice),
a Vision Pro, a signed Mac build, a paired watch and phone (the snapshot crossing, a forwarded
notification's long look, the widgets on a watch face), real asset-pack downloads, and AirPlay: the route button's list and a real mirrored TV (the
external-display scene connecting, and the receiver's name in the "Showing on" line).
