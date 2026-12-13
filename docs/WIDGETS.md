# Widgets, Siri and Shortcuts

Approved by Seth on 2026-12-09 ("make them") for the version after 1.1. All four apps have them
from 1.2 (see "Editions" below).

## What the reader sees

**One widget, "Today's Reading"**, in five sizes:

| Size | Shows | A tap |
|---|---|---|
| Small (Home Screen) | "Today's reading", the next reading of the plan ("Revelation 9") and its day ("December 9 · M'Cheyne's calendar"); with no plan being read, "Reading", the chapter being read and its verse's opening words | Opens the reader there |
| Medium (Home Screen) | The same, the day's readings with their ticks, and two buttons: **Listen** (or **Continue**) and **Open** | Listen plays the reading (or carries on where listening stopped); Open and the rest open the reader there |
| Rectangular (Lock Screen) | Label, title, one line under it | Opens the reader there |
| Circular (Lock Screen) | A ring of the plan's readings done, or a book | Opens the reader there |
| Inline (Lock Screen) | "📖 Revelation 9" | Opens the reader there |

The widget wears the app's theme (Night, Black or Paper) and its serif type. On a day when a
reading of the plan was finished and nothing is left, the label reads "Read today". A paused
plan does not ask to be read: the widget shows the place instead.

**Three Siri and Shortcuts actions**, each an App Shortcut Siri knows without setup:

| Action | Say | Does |
|---|---|---|
| Continue Listening | "Continue listening in Geneva", "Resume Geneva" | Carries on where listening stopped (never having listened, from the place being read). Plays in the background like Now Playing, so it works with the phone locked. |
| Open Today's Reading | "Open today's reading in Geneva" | Opens the reader at the next reading of the plan being read; with none, opens the list of plans |
| Open a Passage | "Open Psalms in Geneva" (Siri asks "Which chapter?") | Opens a book at a chapter; in Shortcuts a verse can be given too. A chapter past the book's end is refused with "Psalms has 150 chapters." |

## How it works

Nothing goes over the network and nothing new is collected.

- **The file.** The app writes `widget-snapshot.json` (`WidgetSnapshot`, GenevaCore) into its
  App Group container `group.com.manugames.geneva`, replacing it each time. It holds only what
  the widget draws: the place (reference, verse's opening words), where listening last stopped,
  and the reader's day in the first plan followed (its name, day title, readings and ticks,
  counts, when a reading was last finished), all in the app's language. The extension reads that
  file and nothing else: no Bible text, no translations. This is the only copy of reader data
  the App Group holds; the app's own files stay in its Application Support folder.
- **When it is written.** `WidgetBridge` (Geneva/App) watches what the file is made of and
  writes 1.5 seconds after the last change, only when it differs, then asks WidgetKit to redraw.
  In front, every change is redrawn; in the background (listening with the screen off, where the
  page follows the voice) at most every 15 minutes, and once more when the app leaves the front.
  The widget also redraws itself at midnight, when "Read today" ends.
- **The links.** A tap opens `com.manugames.geneva://read?ref=PSA.23.1`,
  `…://listen` (carry on), `…://listen?ref=REV.9.1` or `…://plan?id=mcheyne` (`AppLink`,
  GenevaCore). The scheme is the app's bundle id, so each edition answers only its own links
  (`Config/Info.plist`, `CFBundleURLTypes`). `AppLinks` (Geneva/App) carries them out and
  RootView closes any sheet so the page shows. These URLs are a contract with widgets already
  placed: add to them, never rename.
- **Siri.** `Geneva/App/AppShortcuts.swift`, compiled where `APP_SHORTCUTS` is set (every app
  target since 1.2). The intents use the iOS 17 API; `supportedModes` is declared for iOS 26 and
  later beside `openAppWhenRun`. Intent type names, `BookEntity.id` (the three-letter book code)
  and the phrases are a contract: add, never rename.

Tests: `GenevaCore/Tests/GenevaCoreTests/WidgetSnapshotTests.swift` (the snapshot made from the
model, the file written and read back, the App Group name, the links and the links refused).

## The project

Added to `Geneva.xcodeproj` (one target, nothing changed in the sibling targets):

- Target **GenevaWidgets** (app extension, `com.manugames.geneva.widgets`, iOS 17.0), sources in
  the synchronized folder `GenevaWidgets/`, linked to GenevaCore. `Config/GenevaWidgets-Info.plist`
  (the WidgetKit extension point) and `Config/GenevaWidgets.entitlements` (the App Group).
  Its `CURRENT_PROJECT_VERSION` and `MARKETING_VERSION` must equal the app's: bump all three
  together (the store refuses an extension whose version differs).
- Target **Geneva**: embeds the extension ("Embed Foundation Extensions"), depends on it, and
  sets `SWIFT_ACTIVE_COMPILATION_CONDITIONS = APP_SHORTCUTS`. `Config/GenevaCarPlay.entitlements`
  gains the App Group.

## Editions

Seth, 2026-12-09 night (question card in the widgets session): "Create both now" (the bundle
id and App Group for Geneva) and "Geneva first, siblings later". Done the same night by Xcode's
automatic signing (a device build with `-allowProvisioningUpdates`; the App Store Connect API key
here is read-only): bundle id `com.manugames.geneva.widgets` (D5U97Q9P47) registered with App
Groups, and the app and widget both signed with `group.com.manugames.geneva` (read back from
`codesign -d --entitlements`).

Seth, 2026-12-10: all four apps get every 1.2 feature. Built on branch `ios-siblings-parity`
by `tools/edition_extensions.py` (docs/SIBLINGS.md, step 8b): each sibling has its own widget
target `<Target>Widgets` (the shared `GenevaWidgets/` code plus `Editions/<id>/Widgets/`: its
string catalog and `widget-samples.json`, the first-launch and gallery snapshots in its own book
names and text, both written by `tools/edition_strings.py`), its own App Group, and
`APP_SHORTCUTS` with its Siri phrases in `Editions/<id>/Bundle/AppShortcuts.xcstrings`.

| Edition | Widget extension | App Group | Siri phrases | Registered with Apple |
|---|---|---|---|---|
| Geneva | `com.manugames.geneva.widgets` | `group.com.manugames.geneva` | English, in the code | yes (2026-12-09) |
| Bible Martin | `com.manugames.martin.widgets` | `group.com.manugames.martin` | French | no: the parent registers it with Seth's go |
| Reina-Valera | `com.manugames.reinavalera.widgets` | `group.com.manugames.reinavalera` | Spanish | no (the app id itself is not registered) |
| Diodati | `com.manugames.diodati.widgets` | `group.com.manugames.diodati` | Italian | no (the app id itself is not registered) |

The translations are Opus's, `"reviewed": false` (their doubts are in each `phrases.json`).
Simulator builds need no registration; a device or store build of a sibling does.

## What's New: DRAFT, not approved

For Seth to approve or change. It names Home Screen widgets and Siri only: the Lock Screen
widgets were never seen on a screen (the simulator cannot add them), so no line names them until
they have run on a phone (legal ledger item 207).

Widgets and Siri. Put today's reading on your Home Screen, with your place and the day's
chapters, and tap Listen to hear it or Open to read it. Or ask Siri to continue listening, open
today's reading, or open any book and chapter.

## Legal gate (2026-12-09)

Run before commit. No privacy text changes: the snapshot is a file on the device that only the
app and its own widget can open, nothing is sent anywhere, and App Privacy stays "Data Not
Collected". Ruled non-material. Item 207 (above) is the one open point.
