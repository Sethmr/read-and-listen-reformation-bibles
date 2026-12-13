# Android parity with iOS

Seth, 2026-12-09: "also try to find android equivalents to every ios feature we can." This file
lists every iOS feature of the Geneva family (shipped in 1.0.1 and 1.1, and the four 1.2 features
being built on branches the same night) against what the Android app has, the closest Android
equivalent, and its effort and risk. Branch `android-parity` builds the gaps it could, most
valuable first; what it did not build says why.

Ground rules carried over from the Android app as it stands: no INTERNET permission, nothing
leaves the device, the Play listing draft (`docs/store/PLAY-LISTING.md`) promises exactly that,
and one product flavor per edition (geneva, reinavalera, diodati, martin). Anything that adds a
permission, a Google Play Services library or a data flow changes the Data safety form and the
privacy text, so it waits on the legal gate and Seth's approval of wording before it ships.

Effort: S under a day, M one to three days, L more. Risk: what could go wrong for a reader or for
the store review.

## Shipped on iOS (1.0.1 and 1.1)

| iOS feature | Android before this branch | Android equivalent | Effort / risk | On this branch |
|---|---|---|---|---|
| Paginated reader, themes, typefaces, sizes, leading, verse per line or flowing, justified, verse numbers, modern letters, keep screen on | Same (`ui/reader/`, `ui/Sheets.kt` settings). Apple's faces replaced by bundled OFL faces | Done | | |
| Two-page spread on wide windows (iPhone Duo inner screen, iPad) | Spread at 600 dp and a 21 em column, gutter on the window's centre line (`Paginator.kt`) | Jetpack WindowManager `FoldingFeature`: put the gutter on the real hinge when it splits the window (a book-style fold whose hinge is off-centre or occludes pixels), and never lay a single page across a separating hinge | S / low: no permission, androidx only | **Built**: the gutter follows a separating fold; see "Foldables" |
| Right-hand page shows the Geneva notes | Not offered: the marginal notes are kept out of every store build (legal ledger item 171) | Same rule on both platforms; iOS shows the picker only when the notes are bundled | n/a | Nothing to do |
| Narration with word marking, page follows the voice, speed, sleep timer, skip verse, "Back to the reading", My note from the bar | Same (`ListeningModel.kt`, a line-for-line port) | Done | | |
| Lock Screen and Control Centre controls, headphone buttons, pause for calls and unplugging | Media3 `MediaSessionService`: media notification and lock screen with play, pause, next and previous chapter, scrubber; audio focus and "becoming noisy" | Done. iOS also shows artwork (the flat `NowPlayingArtwork.png`) | S / none | **Built**: the same artwork in the session's metadata, so the notification and lock screen show the app's picture |
| CarPlay: Resume, books under Old and New Testament, chapters, runs of chapters for long books, greyed books without a recording, Now Playing | None | Android Auto media browsing: Media3 `MediaLibraryService` with a browse tree, plus `automotive_app_desc.xml`. No permission, no Play Services library (the `com.google.android.gms.car.application` meta-data is a manifest key only) | M / medium: Play reviews Android Auto apps against its car quality guidelines once the app opts in to Android Auto in Play Console (Seth's step) | **Built**: see "Android Auto" |
| iCloud keeps bookmarks, highlights and notes (1.0.1), via the reader's own iCloud key-value store | `files/save/` (library, settings, reading place, plan progress) in Auto Backup and device-to-device transfer (`backup_rules.xml`, `data_extraction_rules.xml`) | See "Bookmarks without a server of ours" below: Auto Backup is the answer and is already on | none | Nothing to build |
| Rating prompt: system prompt only, after three chapters finished, never in the first visit or on the first day, once a version, 120 days apart, at a calm moment 1.2 s later | None | Google Play In-App Review API (`com.google.android.play:review`), which shows Play's own card under Play's own quota, the same shape as `requestReview` | S / medium: adds a Google Play library (no permission, no INTERNET of ours; the card is drawn by the Play Store app). Needs the legal gate and Seth's yes | **Built, switched off**: the gate (a port of `RatingGate`) and the calm moments are in and tested; the Play library and the call to it are compiled only with `-Pgeneva.inAppReview=true`, so the default build carries nothing of Play's until Seth approves |
| Daily plan reminder | Same (`PlanReminders.kt`, alarms and a notification, permission asked only when turned on) | Done | | |
| Old words (glossary, dotted underline, verse sheet entries, Old words list) | Same (`core/Glossary.kt`, `Sheets.kt`) | Done | | |
| Reading plans (five plans, ticks, pause, restart, ahead, M'Cheyne by date) | Same (`core/PlanProgress.kt`, `ui/Plans.kt`) | Done | | |
| The new icon (word above the book, year below) | Adaptive icon with a monochrome layer for themed icons, per edition (commit c3f6401) | Done | | |
| Search, verse sheet (highlight, bookmark, copy, share, My note), saved lists, notes export, About, Licences | Same | Done | | |
| VoiceOver, Dynamic Type, Reduce Motion, Increase Contrast, Differentiate Without Colour | TalkBack (verse nodes with actions, an adjustable player, a chapter announcement), font scale to 200% with reflow, animator scale, Colour contrast (Android 14+), Colour correction; see ACCESSIBILITY-ANDROID.md | Done as far as Android has each setting | | |
| Mac (Designed for iPad / Catalyst) | n/a | ChromeOS and large screens run the same APK; the spread covers them | | |

## Version 1.2 (iOS branches, not merged)

| iOS 1.2 feature | Where on iOS | Android equivalent | Effort / risk | On this branch |
|---|---|---|---|---|
| Listen to a plan's whole day in a row ("Listen to these readings"), ticking each part heard to its end, next/previous between parts, Now Playing names the day | `plans-12`: `ListeningQueue`, `ListeningModel` queue section, `AppModel.listen(to:day:title:)`, `PlanProgress.partHeard` | A port of the same code (the Android `ListeningModel` is a line-for-line port already) and the same row under the day in `Plans.kt`. The media session's next/previous already go through `ListeningModel` | M / low | **Built**, same behaviour, wording and saved format (`ListeningPosition.queue`) |
| Plan progress in iCloud (`plans-v1`, merged with `PlanProgress.merge`) | `plans-12`: `PlanCloudSync` | `plan-progress.json` is already in `files/save/`, which Auto Backup and device transfer carry. READING_PLANS.md on `plans-12` says the same: "Android needs nothing" | none | Nothing to build |
| Home Screen widget "Today's Reading" (small, medium) and Lock Screen widgets | `widgets`: `WidgetSnapshot`, `GenevaWidgets/` | Jetpack Glance app widget (androidx, no Play Services, no permission) reading the same snapshot from the app's own files. Android has no Lock Screen widgets on phones | M / low | **Built**, all four apps since 1.2 (branch `claude/android-all-four-cd2d59`): see "Widgets and shortcuts" |
| Siri App Shortcuts: Continue Listening, Open Today's Reading, Open a Passage | `widgets`: `AppShortcuts.swift` | Static app shortcuts (`shortcuts.xml`, long-press on the icon) for the first two, opening the same links as the widgets (`com.manugames.geneva://listen`, `…://plan`). Assistant App Actions (`actions.intent.OPEN_APP_FEATURE`) need a Play Console declaration and Google review, and "open a passage" by voice has no built-in intent | S / low for shortcuts | **Built**: the two static shortcuts and the deep links, all four apps. Voice actions not built |
| Narration downloaded after install, onboarding card with the size, all or nothing, no streaming | `narration-download` (session geneva-download), Apple-hosted Background Assets packs | Play Asset Delivery, already the `narration_ot`/`narration_nt` packs (`install-time` today); on-demand or fast-follow packs with `AssetPackManager` (a Play library, `com.google.android.play:asset-delivery`) | M / medium: a Play library and a download done by Play (no INTERNET permission of ours, but a new state and card) | **Not here**: Seth's ruling in that session was "Android: Now, alongside iOS", so the geneva-download session owns it on its branch. This branch does not touch `narration_*`, `AudioEngine`'s file lookup or the asset packs, so the two merge cleanly |

## Bookmarks without a server of ours

iOS keeps bookmarks, highlights and notes (and from 1.2 plan progress) in the reader's own iCloud
key-value store. The Android choices, with no server of Manu Games anywhere:

| | Auto Backup + device transfer (on now) | Block Store (Play Services) | Drive app data folder |
|---|---|---|---|
| What it is | Android backs up the app's chosen files to the reader's Google account once a day (idle, charging, Wi-Fi) and restores them when the app is installed again; a new phone set up from the old one copies them directly | A small key-value store Google keeps for the app, meant for sign-in tokens | A hidden folder in the reader's Google Drive that only the app can see |
| Size | 25 MB per app | 16 blobs of up to 4 KB each | Drive quota |
| Live sync between two devices | No: restore on install only | No | Yes, if the app syncs |
| Permission or library | None (manifest attributes we already have) | `play-services-auth-blockstore` | Google Sign-In, INTERNET permission, the Drive API, OAuth consent |
| Privacy and Play listing | Done by the system, not the app; the Play Data safety form need not declare it (Google's own guidance; Tideward's form takes the same position). "Nothing leaves the device" stays true of the app | A Play Services library that sends data to Google on the app's behalf: Data safety would have to say so | The app itself sends the reader's notes over the network: breaks "no INTERNET permission", the README's "no network code at all" and the listing's promise |
| Verdict | **Use it (already on).** It covers a new phone and a reinstall, which is what iCloud gives most iPhone readers | Too small for notes, and adds a data flow | Not without changing every privacy promise; only if Seth ever wants live two-device sync |

Gaps worth knowing: Auto Backup restores only on install, so two Android devices do not share
notes live (iCloud does); and it runs only when the reader's device backup is on. Its 25 MB is far
more than the files use (a full year of plan ticks is about 90 KB). The About screen's Android
sentence "Deleting the app also removes your bookmarks, highlights and notes." is still true of
the device, but a reinstall with backup on brings them back; a softer sentence would be a wording
change for Seth, not made here.

## Built on this branch

### Listening to a plan's day

A port of `plans-12` (docs/READING_PLANS.md, "Listening to a day"): `core/ListeningQueue.kt`, the
queue section of `core/ListeningModel.kt`, `AppModel.listen(plan, day, title)`,
`PlanProgress.partHeard`, and the "Listen to these readings" row under the day in `ui/Plans.kt`
(which reads "Pause" or "Resume" while that day plays). The media session already sends next,
previous and the scrubber through `ListeningModel`, so the lock screen and Android Auto move
between the day's parts; the notification names the part and, as its album, the day. The queue is
saved inside `ListeningPosition` under `queue` with the same field names as iOS. Tests:
`ListeningQueueTests.kt`.

### Android Auto

`audio/PlaybackService.kt` is now a `MediaLibraryService`, so the one session serves the phone's
notification, the lock screen and the car. The browse tree (`audio/CarLibrary.kt`, pure Kotlin,
tested in `CarLibraryTests.kt`) mirrors CarPlay:

- The root has two tabs, "Old Testament" and "New Testament" (Android Auto shows a root's
  folders as tabs, and does not allow playable items beside them).
- Each tab starts with "Resume" and where it goes on (the chapter being heard, or the verse
  listening stopped at), then its books. A book without a recording says "This book has no
  recording." and cannot be opened. Android Auto has no per-row playing mark a media app can
  set, so the book and the chapter being heard carry the app's word "Playing" under them.
- A book lists its chapters; a book of more than 100 chapters comes as runs ("Psalm 1–100",
  "Psalm 101–150").
- A chapter plays from its first verse through `ListeningModel.start`, so the phone's reader opens
  at the verse heard in the car. Next and previous are the lock screen's (chapters, or a plan
  day's parts); next is greyed after the last part of a day and in Revelation 22.
- Android Auto's "recent" root (and the system's playback resumption on Android 13 and later) is
  the Resume item alone.
- Every phrase is one the app already had, as on CarPlay, so the sibling editions need no new
  translations. All four flavours declare Android Auto (Android has no per-app entitlement).

Not verified on a car: the Desktop Head Unit is not installed on this Mac (SDK "Android Auto
Desktop Head Unit Emulator"). Verified instead: the tree in unit tests, and on the emulator by
binding a Media3 `MediaBrowser` to the service and playing a chapter from it
(`audio/AutoCheck.kt`; a debug build launched with `--ez autocheck true` logs under
`GenevaAutoCheck`).

### Widgets and shortcuts

- `widget/TodayWidget.kt`: a Jetpack Glance widget, "Today's reading", in two sizes like the iOS
  small and medium: the next reading of the first plan being read and its day, or the chapter
  being read and its opening words; the medium size lists the day's readings with ticks and has
  **Listen** (or **Continue**) and **Open**. It wears the app's theme. A paused plan shows the
  place; a day finished reads "Read today".
- It draws from `core/WidgetSnapshot.kt` (a port of the iOS struct, same fields) made from the
  model in the app's own process: an Android widget runs inside its app, so unlike iOS nothing is
  written to a shared container. `WidgetBridge.kt` asks it to redraw 1.5 seconds after the last
  change to what it shows, and once after midnight with an alarm that does not wake the phone.
- Links: `com.manugames.geneva://read?ref=PSA.23.1`, `…://listen`, `…://listen?ref=JHN.3.16`,
  `…://plan?id=mcheyne`, the same contract as iOS (`core/AppLink.kt`, tested), handled by
  `MainActivity`. The scheme is the application id, so each edition answers only its own links.
- Static app shortcuts on the launcher icon: "Continue listening" and "Today's reading".
- All four apps since 1.2 (Seth, 2026-12-10: "get all 4 bibles to a state where they have all the
  features we desire"). The widget is in `src/main/`; its phrases are in the shared table and
  translated for the siblings. A static shortcut must name its package in plain text, so the build
  writes `res/xml/shortcuts.xml` for each edition from `android/app/shortcuts.xml` with its
  application id (the `shortcutsXml<Edition>` task); `tools/check_bundle.py` checks the ids.
  Seen on the tablet emulator (2026-12-10): the French widget "Lecture du jour" placed from the
  launcher's picker, with M'Cheyne's day and "Écouter"; the French shortcuts "Écouter" / "Reprendre
  l'écoute" and "Aujourd'hui" / "Lecture du jour" registered on `com.manugames.martin://listen` and
  `…://today` (`dumpsys shortcut`). The widget now sizes itself exactly and leaves out Open when the
  two buttons cannot fit beside the readings (a tap anywhere opens the same reading).

### Rating prompt (switched off)

`core/RatingGate.kt` is a port of `RatingGate` (same rule, same numbers) with its tests, and
`AppModel` counts chapters at the same moments as iOS and names the calm moments. The record is
saved in `state.json` with the reading place (on iOS, `reading-state.json`), never in the library.
`MainActivity` asks Play's In-App Review card 1.2 seconds after a calm moment, only if the screen
is still calm and the app in front; a debug launch set up by extras never asks, as on iOS.
`StoreReview` has two versions: `src/noreview/` (the default, does nothing) and `src/review/`
(calls Play), chosen by the Gradle property `geneva.inAppReview`. The Play library
(`com.google.android.play:review`) is a dependency only when that property is true. Turning it
on waits on the legal gate and Seth.

Legal gate (2026-12-09, ledger item 213): the live Geneva policy says the app "contains no
analytics, advertising, or third-party software development kits". Play's review library is a
Google SDK, so switching it on makes that sentence false: ruled material, 30 days' notice, old
beside new. Wording approved by Seth on 2026-12-10 ("yes I approve"); not yet posted, and the
card stays off until it has been live 30 days:

> Old: "The app collects no personal data and contains no analytics, advertising, or third-party
> software development kits."
>
> New: "The app collects no personal data and contains no analytics or advertising. On Android it
> includes one library from Google, used only to show Google Play's own rating card: Google Play
> draws the card under Google's terms, the app sends nothing through it, and the app is not told
> whether you rated it."

### A jump while listening stops the page following the voice

Found while checking the widget: on Android a jump (search, a reference, back, a widget or
shortcut link) made while the narration played was pulled straight back to the spoken verse by the
next word. iOS stops following when a jump lands away from it (`stopFollowingIfJumpedAway` in
ReaderHostController); `AppModel.go` and `goBack` now do the same, and the bar's "Back to the
reading" returns to the voice. A jump to the verse being read leaves following on.

### Foldables

`ui/reader/Paginator.kt` takes the window's folding features from Jetpack WindowManager. When a
fold separates the window into two (a book-style foldable open flat or half open, or a hinge that
hides pixels), the spread's gutter is the hinge itself, so no line crosses it, and the two pages
are the two sides. Otherwise the rule is the one before (600 dp, gutter on the centre line).
The column minimum (21 em, about 45 characters) still holds, so on a Pixel Fold open at the
default type size the inner screen shows one page across the fold, as before this branch; from
size 16 down it shows the spread with its gutter on the fold.

### Lock screen artwork

The media metadata carries the app's picture (`res/drawable-nodpi/now_playing_artwork.png`, the
iOS `NowPlayingArtwork.png`, per edition where an edition has its own), so the notification, the
lock screen and the car show it.

## Added in 1.2 for all four apps (branch `claude/android-all-four-cd2d59`)

| Feature | Where | Notes |
|---|---|---|
| Widget and launcher shortcuts in every edition | `widget/TodayWidget.kt`, `android/app/shortcuts.xml` | See "Widgets and shortcuts" |
| Study reminder: a time, every day or chosen weekdays | `StudyReminders.kt`, `core/StudyReminderSchedule.kt` | docs/STUDY_REMINDER.md; converged with iOS: on a study day the plan reading is the day's one notice |
| Verse notifications (iOS's page and phrases): from a chosen list (each once before any comes back) or anywhere in the Bible (a verse that stands alone); every day or chosen days at a time, or through the day every 30 min to 12 h between two times | `ScriptureNotifications.kt`, `core/Scripture.kt`, `Editions/scripture-verses.json` | docs/SCRIPTURE_NOTIFICATIONS.md; inexact alarms, no new permission; BigTextStyle so it reads on a watch |
| Android TV / Google TV read-along | `TvActivity.kt`, `ui/tv/ReadAlongScreen.kt`, `core/ReadAlong.kt` | docs/ANDROID_TV.md; same package, Play's TV opt-in and review are Seth's |
| Version 1.2 (versionCode 2) on every flavour | `android/app/build.gradle.kts` | |
| Release check for any edition | `android/tools/check_bundle.py`, `check_bundle_selftest.py` | Counts from the edition's own data |

## Not built, and why

| Item | Why not | What it would take |
|---|---|---|
| Narration after install (Play Asset Delivery on-demand) | Owned by the geneva-download session on its own branch (Seth: "Android: Now, alongside iOS") | That session's branch |
| In-App Review switched on | A Google Play library and a new kind of store contact: legal gate, then Seth | Build the release with `-Pgeneva.inAppReview=true` (or make it the default) after approval |
| Voice: "Open Psalms in Geneva" (Google Assistant App Actions) | Needs a Play Console declaration and Google review; Assistant's App Actions are being wound down in favour of Gemini, with no built-in intent for a passage | Wait for a stable Android equivalent of App Intents |
| Lock Screen widgets | Phones have none (Android 16 has them on tablets only, behind the hub) | Glance widgets are allowed there automatically when the platform offers it |
| Live sync of notes between two Android devices | Needs a network path (Drive) the privacy promises rule out | Seth's decision to change the promise |
| Android Auto on a real head unit | No DHU on this Mac, no car | Install the DHU (SDK Manager, "Android Auto Desktop Head Unit Emulator") and run it before the Play Auto review |

## Verified on emulators (2026-12-09, debug build, `geneva` flavour)

The debug APK carries 13 chapters of narration (the asset packs are not in a plain APK), so
parts of a plan's day without audio are passed over, as the code means them to be.

| Emulator | Checked |
|---|---|
| Phone (`tw_phone`, Pixel, 1080 x 2424) | Android Auto lists through a real `MediaBrowser`: root "Geneva Bible, 1599", tabs Old and New Testament, Resume first then 39 books, Psalms as "Psalm 1–100" and "Psalm 101–150"; choosing Psalm 23 played it and the phone's reader followed. Media notification with the book artwork. "Listen to these readings" on M'Cheyne's December 9 started the first part with audio; the lock screen named "Jude" with the album "M'Cheyne's calendar, December 9". Widget placed from the launcher's picker: "TODAY'S READING, 2 Chronicles 9, December 9 · M'Cheyne's calendar, Open"; Open lands on 2 Chronicles 9 and, during listening, stops the page following (the bar offers "Back to the reading"). Links `…://plan?id=mcheyne`, `…://today`, `…://listen` (carried on through the paused day). Both app shortcuts registered (`dumpsys shortcut`). |
| Foldable (`tw_fold`, Pixel 9 Pro Fold) | Inner screen: one page at the default size, a spread with the gutter on the fold at size 16; half-open (book posture) keeps the spread and the place, no crash. |
| Tablet (`tw_tablet`, 2560 x 1600) | Spread; the plan card with "Listen to these readings"; Genesis 1 played with "The whole Bible in a year, Day 1"; the system's Next moved to Genesis 2 and Genesis 3, and Next went grey after the last part. |

Not verified: a real car or the Desktop Head Unit; the medium widget size (the launcher's resize
was not driven); the In-App Review card (switched off); the three sibling flavours on a device
(they build, and their strings were added).

## For Seth

1. **Rating card on Android: wording approved (Seth, 2026-12-10: "yes I approve").** Turning on
   Google Play's In-App Review adds a Google library, which makes the live policy's "no third-party
   software development kits" untrue. The new sentence above is approved; it still has to be posted
   old beside new on every Geneva-family policy (translated for Reina-Valera and Diodati) and take
   effect 30 days later, and the Data safety answers re-read, before any build with
   `-Pgeneva.inAppReview=true` ships (ledger item 213). Until then the default build has none of it.
2. **Android Auto opt-in in Play Console** when the app is first published (Advanced settings,
   form factors), which sends it to Google's car review; before that, a run on the Desktop Head
   Unit (ledger item 214). No listing line names Android Auto until then.
3. **Widgets in the sibling apps**: built in all four on branch `claude/android-all-four-cd2d59`
   (Seth, 2026-12-10, "all 4 bibles ... all the features").
4. **Narration download on Android** belongs to the geneva-download session, by the ruling
   "Android: Now, alongside iOS"; this branch leaves the asset packs alone.
5. Nothing here is in Play Console or on the Google account, and nothing was merged into `main`.
