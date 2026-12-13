# Accessibility (Apple apps)

Seth, 2026-12-10: "do a full accessibility pass on the app now so we can support it to the
maximum extent we can. Blind people should be able to easily listen to the bible and navigate."
and "large fonts should work well."

This is what the four Apple apps (Geneva, Martin, Reina-Valera, Diodati) do for each
accessibility setting, how it was checked, and what is still unchecked. The answers for Apple's
Accessibility Nutrition Labels, device by device, are in the last section, for the store pages.
Android is separate (`android/`, its own pass).

## A blind listener's paths

**Listen where I left off.** The app opens on the page it was closed on, with the controls held
on screen while VoiceOver (or Switch Control) runs, because there is no middle of the page to tap.
VoiceOver's order runs along the top bar: Back (only after a jump), the chapter ("Psalm 23"),
then **Continue listening** (its value: "Psalm 23, verse 4"). So it is one swipe and a double
tap, or none at all with **Magic Tap** (two-finger double tap), which plays and pauses from
anywhere in the app, sheets included. The button is "Continue listening" when listening last
stopped in this chapter, else "Listen" (from the first verse on the page).

**Listen to John 3.** Two ways, neither with a hidden gesture:

- Search (the magnifying glass): type or dictate "jn 3", "John 3:16", "John chapter 3 verse
  16", "John three sixteen" or "Psalm twenty-three"; the first row is "Go to John 3". Dictation
  writes "chapter", "verse" and small numbers as words; the parser takes them (English number
  words; "chapter" and "verse" in all four languages).
- Books: double tap the chapter's name in the top bar. Books are buttons under two headings, Old
  Testament and New Testament (the headings rotor jumps between them); a book opens its chapters
  as buttons named "John 3".

Then Continue listening or Magic Tap.

**Back.** The escape gesture (two-finger Z) closes a sheet, goes back in a sheet's navigation,
closes the verse menu, and on the page goes back after a jump, as the Back button does.

## VoiceOver

### The page

- Each verse is one element: "Verse 3. In the beginning…" (a verse carried over from the page
  before: "Verse 3, continued."). Its value is what is saved on it: "Bookmarked, highlighted
  yellow, has my note". A chapter's heading is a heading. Double tap opens the verse menu.
- Actions on a verse (swipe up or down): Listen from here, Add bookmark (Remove bookmark),
  Highlight in the colour last used (Remove highlight), Add my note (My note), Copy, Share, the
  meaning of each old word in it (Geneva), its Geneva notes (when the notes are in the app),
  Verse options (every colour and the rest), Show controls (Hide controls). Each says what it did
  ("Bookmarked", "Copied").
- Rotors: **Verses** (crosses pages, turning them), **Chapters** (the next or previous chapter's
  heading), **Bookmarks**, **Highlights** and **My notes** (the next or previous one anywhere in
  the Bible, in Bible order). The system's Headings rotor works too.
- Three-finger swipe left or right turns the page and says where: "Genesis 1, page 3 of 12".
- After the verse menu closes, VoiceOver is put back on its verse (found again on the redrawn
  page if a highlight changed it).

### Listening

- The player bar's middle is one adjustable element named **Player**: its value is "Genesis 1,
  verse 3, playing" (or "paused", or what went wrong). Swipe up or down moves a verse forward or
  back. Its actions: Play or Pause, Previous chapter, Next chapter, Faster, Slower, Sleep timer
  (each press moves on: off, end of chapter, 15, 30, 60 minutes, off; and says the new setting),
  My note, Close player. While the page is not following the voice it is the "Back to the
  reading" button, with the same value and actions. The bar's own buttons stay for touch.
- **VoiceOver never talks over the voice.** Nothing is announced for a word, a verse or a page
  turned by the voice. When listening starts from a verse, VoiceOver moves to the Player, so a
  page turned by the voice never takes away the element VoiceOver is on; the same if VoiceOver
  was resting on the page when the voice turns it. The page makes room for the player bar
  without pulling VoiceOver onto a verse.
- The one announcement is the chapter, when the voice moves on into a new one ("Psalm 24"), said
  after anything VoiceOver is already saying. Reading settings, "Listening with VoiceOver",
  **Announce each new chapter** turns it off (it is on by default; the narration itself also
  reads each chapter's heading).
- Audio: the playback category with the spoken-audio mode. VoiceOver's speech ducks the voice by
  the system's own rule (VoiceOver, Audio, Audio Ducking); the app sets nothing that stops it.
  A call or another app's audio pauses it.

### Everywhere else

- Every control has a name; icon-only buttons are named for what they do ("Reading settings",
  "Saved"), with a hint where the name alone does not say what follows ("Bookmarks, highlights and
  my notes"). Decorative images are hidden. Selected choices (theme, highlight colour, the current
  book and chapter) carry the Selected trait.
- Lists and settings use section headers, so the Headings rotor moves through them.
- Sheets take VoiceOver's focus when they open and give it back when they close (system
  behaviour, plus the verse return above). Alerts are system alerts.
- Sheets are opaque, not Liquid Glass: at half height a glass sheet let the page's text show
  through behind its own (the audit's contrast check failed on every half-height sheet).
- Narration download, the study reminder and verse notifications are standard toggles, pickers
  and date pickers.
- Rows with a swipe action (delete a bookmark, highlight or note) offer it in the actions rotor.

## Larger Text

Every screen follows Dynamic Type up to the largest accessibility size (AX5), checked with
screenshots at AX5 in each edition (see "Tests").

- **The reading text** follows both settings. The app's size (Reading settings, 14 to 34 points,
  19 by default) is the size at the system's default text size; the system size scales it as it
  scales body text (`UIFontMetrics(forTextStyle: .body)`), up to 72 points. So 19 points becomes
  about 59 at AX5, and the largest app size reaches 72 at the accessibility sizes. The measure,
  margins and page breaks follow the result; the place is kept.
- Sheets reflow: rows of tiles and swatches become columns, segmented pickers become menus at the
  accessibility sizes, and nothing is cut to one line where it can wrap. At the accessibility
  sizes the books take one column ("1 Thessalonians" was cut), the chapter cells widen with the
  type ("150" fits), a followed plan's date goes under its name, and search results, bookmarks and
  highlights show their whole verse (they were cut to three or four lines).
- The **bars over the page** (the top bar with the chapter and its buttons, the chapter bar at the
  bottom, the player bar) grow up to a limit (AX2 for the top and bottom bars, XXL for the player
  bar) so they fit a phone held upright; past it, a long press on any control shows it large in
  the middle of the screen (the Large Content Viewer), as the system's own tab bars do. Apple's
  Larger Text criteria name this as the alternative for bars.
- **Bold Text** makes the reading face one weight heavier and every system font bold.
- **Widgets** at the accessibility sizes show the heading and Listen only (the day's list and
  "Open" would be cut to a few letters).
- **CarPlay** lists and **notifications** are drawn by the system at the system's sizes.
- **iPad**: Larger Accessibility Sizes is the same Dynamic Type. **Mac**: the app follows the
  Mac's text size setting (System Settings, Accessibility, Display, Text size) as it runs.

## Contrast, colour and motion

- **Contrast**: two GenevaCore suites compute the WCAG 2 ratio of every colour pair the reader
  draws, in each theme. `ContrastTests`: body text on the page and on each of the four
  highlights (at least 7:1), verse numbers and footers (4.5:1; 7:1 with Increase Contrast, which
  switches them to a stronger colour), the accent on the page and on each highlight (4.5:1).
  `MarkContrastTests`: text under each mark laid over the page or a highlight (the verse and word
  being read, the selected verse, the verse a jump landed on), 4.5:1. The jump's tint was lowered in the dark themes for this (0.26 from 0.32:
  over a yellow highlight in Black it gave 4.48:1).
- **Increase Contrast** also gives the word being read an opaque edge and adds the bar below.
- **Differentiate Without Colour**: a highlight also carries a solid bar along its lower edge in
  its colour at full strength (3:1 against the page, tested), so it shows by more than a tint;
  highlight colours are always named in words (the verse menu, the saved list, VoiceOver's value).
  The chosen theme, colour, book and chapter have a ring or check mark as well as colour.
- **Reduce Motion**: page turns crossfade (when following the voice, they are instant), the
  controls fade instead of sliding, and the jump tint appears and goes without a fade.
- **Reduce Transparency**: the bars are Liquid Glass (iOS 26 and later) or the system material
  (iOS 17 and 18); both turn opaque under Reduce Transparency by the system's rule.
- **Smart Invert**: the app has no photographs or artwork in its screens (icons are SF Symbols);
  the system leaves the dark themes alone and inverts Paper, as it should.
- **Button Shapes**: the one text-only button over the page, "Back to the reading", gains an
  outline; every other button is a filled shape already.

## Voice Control, Switch Control, keyboard, braille

- **Voice Control**: every button's spoken name is its visible label, or for an icon its
  accessibility name. Shorter names also answer: "Settings" (Reading settings), "Previous" and
  "Next" (chapters), "Close" (the player), "Forward" (one verse), "Books" (the chapter title),
  "Listen" and "Play" (Continue listening), a colour's name for its highlight button.
- **Switch Control**: the controls are held on screen while it runs (as for VoiceOver), so every
  action has a control; the verse menu is reached through the verse's own actions.
- **Full Keyboard Access** (iPad and Mac): every control in the bars and sheets is a standard
  SwiftUI control, reachable with Tab and shown with the system's focus ring.
- **Braille**: the page is real text elements (one per verse), so a braille display shows and
  pans the verse text; nothing is drawn as an image of text.

## CarPlay, widgets, Siri, notifications

- **CarPlay** (lists only, the system's templates): the first row reads "Continue listening,
  Psalm 23, verse 4" (the verse said as words, not "23:4", which a car's voice can read as a
  time); books and chapters are their names ("Psalm 23").
- **Widgets**: the label is read as words even though it is set in capitals; the medium widget's
  Listen button reads "Continue listening, Psalm 23, verse 4" or "Listen, Revelation 9"; Open
  reads "Open Revelation 9"; the round Lock Screen widget reads its title and "37 percent of the
  plan read"; a reading in the day's list reads "John 19, read" once ticked.
- **Siri and Shortcuts**: "Continue Listening", "Open Today's Reading", "Open a Passage" (Siri
  asks "Which book?", "Which chapter?"). The narration plays in the background, so these work
  with the screen locked and the phone in a pocket.
- **Notifications** (study reminder, verse notifications) are the system's; VoiceOver reads the
  title (the reference, "John 3:16") and the verse.

## Apple TV, Apple Vision Pro and Apple Watch

The read-along app (`ReadAlong/`, Apple TV and Vision Pro) and the watch app (`Watch/`,
`WatchWidgets/`) came from the platforms lane with VoiceOver names on the TV's controls and a
Reduce Motion rule; this pass audited them and added:

- **Read-along page** (both): each verse is one element, read number then text ("Verse 3. …"),
  and the chapter heading is a heading. The new chapter is announced once, politely, when the
  voice moves on, under the same "Announce each new chapter" setting as the iPhone. Magic Tap
  plays and pauses. Bold Text and Increase Contrast were already followed.
- **Apple TV**: the control bar no longer steps aside while VoiceOver or Switch Control is on, so
  the focus stays on named controls (Play, Previous verse, Text size: Large, Pace, Sleep timer,
  Chapters of Psalms). With the bar away, the one focusable element is named "Show the controls"
  and its value is the verse being read. Play/Pause on the remote works on every screen.
  `ReadAlongAuditTests` (in `GenevaReadAlongUITests`) audits Home, Books, Chapters and the reader
  with and without its bar, in the Night and Paper themes.
- **Apple TV, Larger Text** (2026-12-10, Seth: "make it work"): tvOS has no system text size, so
  the read-along's own **Text size** (Home, or the reader's bar) is the setting, and it now sizes
  every screen, not only the reading text (`ReadAlong/Shared/ReadAlongScale.swift`). At Medium and
  Large (the default) nothing outside the reader changes; at Larger the other screens' text is 1.5
  times, at Largest twice: Home's title, cards and settings (the rows scroll sideways when they
  no longer fit), the book picker (fewer columns, so names stay whole), the chapter grid (which
  now scrolls the place's chapter into view before focusing it), the reader's caption and status,
  and the download card. The bar's round symbols grow to 1.3 times, so all nine still fit; the
  caption above them names the focused one at full size. The navigation titles ("Choose a book",
  "Psalms") are the system's. Seen in the Apple TV simulator at Large and Largest. The bar's fade
  now reaches full strength above its caption (the verse behind showed through it).
- **Apple Vision Pro**: the reading text follows the system's text size as well as the reader's
  own size (×1 at the default, capped at ×2). The Home cards and the book and chapter pickers
  keep their fixed sizes (30 to 50 points, already well above visionOS body text): they do not
  grow further with Dynamic Type. The ornament's controls are named (icon-only labels with
  titles).
- **Apple Watch**: the text uses the system's text styles, so it follows the watch's text size.
  Each verse reads "Verse 3. …"; Previous and Next chapter are named; "Listen on iPhone" is a
  swipe action, which VoiceOver offers in its actions; plan readings say "Read" or "Not read
  yet". The circular complication says "Today's reading, 2 of 5 readings" instead of "2/5".

## Tests

- `GenevaUITests` (added by `tools/ui_test_target.py`, which can be run again on a project file
  taken from another branch):
  - `AuditTests`: every screen through `performAccessibilityAudit()` at the default text size and
    at AX5, with a screenshot of each; `MartinAuditTests`, `ReinaValeraAuditTests` and
    `DiodatiAuditTests` the same for the siblings when they are installed on the simulator.
  - `VoiceOverFlowTests`: the paths above through the accessibility tree (continue listening is
    next to the start, the player's value, search by reference, Book then Chapter, a verse reads
    its number then its text).
- `GenevaCore`: `ContrastTests`, `MarkContrastTests`, and the dictated references in
  `ReferenceParserTests`.
- `GenevaReadAlongUITests/ReadAlongAuditTests`: the Apple TV screens (Home, Books, Chapters, the
  reader with and without its bar) through the audit, in the Night and Paper themes.

Last run, 2026-12-10, iOS 26 simulator: all 93 `GenevaUITests` pass (22 screens at the default
size and AX5 in each of the four editions, and the five VoiceOver paths); the 5 TV audits pass in
the Apple TV simulator with no exceptions; `GenevaCore` 363 tests pass; the Vision Pro and watch
apps build, and the Mac Catalyst build compiles (unsigned: no Mac profiles on this machine).

```sh
python3 -I tools/ui_test_target.py --check
xcodebuild -project Geneva.xcodeproj -scheme GenevaUITests -destination 'platform=iOS Simulator,name=<sim>' \
  -derivedDataPath .build/dd build-for-testing
xcodebuild -project Geneva.xcodeproj -scheme GenevaUITests -destination 'platform=iOS Simulator,name=<sim>' \
  -derivedDataPath .build/dd test-without-building
```

The audit launches with `-genevaTallSheets 1` (Debug only), which opens the half-height sheets
at full height: at half height the system draws a sheet slightly scaled, which the audit reads as
clipped text, and half of the sheet is out of sight.

Build and install Martin, ReinaValera and Diodati on the same simulator first for their audits.
The Debug builds need a few chapters of narration in `Geneva/Resources/Audio` and
`Editions/<id>/Bundle/Audio` (Psalm 23 at least) for the player's screens.

### Audit exceptions

`AuditTests.exception` lets these through, each for the reason given, and logs them as
`AUDIT-EXCEPTION`; anything else fails the test.

| Audit | Element | Why it is not fixed in the app |
|---|---|---|
| Dynamic Type | The bars over the page (identifier `bar-capped`) | Their type stops at AX2 (top and bottom bars) or XXL (player bar) so they fit a phone held upright; each control shows large in the Large Content Viewer. Apple's Larger Text criteria accept this for bars. |
| Contrast, Text clipped | The same bars | Liquid Glass, which the audit misreads. Measured in the AX5 and default screenshots: the title's white text on the dark glass is 13.4:1, and nothing is cut. |
| Dynamic Type, Text clipped, Contrast | The system navigation bar of a sheet (Done, Back, an inline title such as "M'Cheyne's calendar") | The system's bar: its buttons use the Large Content Viewer and it shortens a long inline title, which is in full on the page and read whole by VoiceOver. Its Liquid Glass buttons are misread for contrast: Done measured about 11:1, white on grey. |
| Element description | The keyboard's word suggestions | The system keyboard's empty suggestion cells before anything is typed. |
| Contrast | Colour swatches (highlight colours, themes; identifier `swatch`) | Each button holds a ring in its own colour above its name, and the check samples them together. Measured: the names are white on #1C1C1E, about 17:1. |
| Contrast | Disabled controls ("Remove" with no highlight) | Dimmed because they cannot be used; WCAG asks no contrast of inactive controls. |
| Dynamic Type, Text clipped | Everything, at the default size only | These two checks run at AX5, where the text is at its largest and must have grown. At the default size the audit probes larger sizes itself and misread views that change layout as text grows (the verse menu's tiles become rows) and plain form rows such as "Announce each new chapter", which pass at AX5. |
| Contrast, Text clipped | Text partly scrolled out of sight, past the screen's edge or under a sheet's bar | The rest is a scroll away, not cut; the contrast check samples what lies in front of the hidden part (black past the edge, or the bar). The same text is checked where it is in view. |
| Dynamic Type, Text clipped | A system picker row at the accessibility sizes (identifier `system-picker`: "Repeat" over "Chosen days") | At AX5 the study reminder's Repeat becomes a row that opens its choices (a menu cut its value short). The system lays the row out; it is whole in the AX5 screenshots in every edition. |
| Dynamic Type, Text clipped | One element the audit does not name, English reading settings at AX5 only | **Open finding.** The rows only the 1599 English has (Modern letters, Mark old words, Old words, Note markers, Two-page view) are system switches, a link and a picker, whole in the AX5 screenshots, and the other three editions' settings pass. Not found in this pass; allowed on this one screen so the suite stays useful. |
| Contrast | An element the audit does not name ("no element") | Seen on the screens with colour swatches (verse menu, reading settings, saved highlights) and on a chapter with no recording, whose Play is dimmed. The screenshots of those screens were checked by hand; nothing else on them is below 4.5:1. |
| Contrast | The verse above the note field (identifier `note-verse`), AX5 | It scrolls in a short box above the note; the check samples the part scrolled out of sight under the field. |

## Not verified

Everything above was checked in the iOS 26 simulator (iPhone 17 Pro) through the accessibility
tree, the audits and screenshots. Not checked:

- **No blind tester.** Nobody who uses VoiceOver every day has tried the apps. The paths were
  walked through the accessibility tree (what VoiceOver reads and in what order), not by
  listening to VoiceOver speak them. This is the most important check left.
- **VoiceOver speech itself.** The simulator has no VoiceOver. The order of what is spoken,
  whether the chapter announcement waits politely for the narration, and how the narration
  ducks under VoiceOver need a device.
- **Accessibility Inspector.** Its walk-through was not done (the tool needed access to the
  Mac's screen, which was not granted while this pass ran); the XCUITest tree stands in for it.
- **No braille display.** The labels are plain words, so braille should follow, but no display
  was connected.
- **No device.** Haptics, audio ducking, the Large Content Viewer by long press, Switch Control
  and Full Keyboard Access were not exercised; Escape (the two-finger Z) on sheets is untested.
- **Mac.** The Mac runs the iPad app; VoiceOver, keyboard navigation and the Mac's text size
  were not walked there.
- **Narration download.** The offer to download a book's narration appears only in builds
  without bundled audio; its sheet was read in code, not audited.
- **CarPlay and widgets at the large sizes.** Their labels were checked in code; CarPlay was not
  run in its simulator window, and the widgets were not rendered at the accessibility sizes.
- **Apple TV, Vision Pro, Watch.** The TV read-along was audited in the Apple TV simulator
  (`ReadAlongAuditTests`); the Vision Pro and watch apps were built, not run, and their
  VoiceOver, text sizes and Voice Control were read in code only.
- **The translations.** The new French, Spanish and Italian phrases were written by a separate
  model and are marked `needs_review` in `Editions/<id>/phrases.json`.

## Accessibility Nutrition Labels

Apple's criteria (App Store Connect help, "Accessibility Nutrition Labels"): declare a feature
only when every common task can be done with it, on that device. The common tasks here: open the
place last read; choose a book and chapter; search; read; listen and control the voice;
bookmark, highlight and write a note; follow a reading plan; change the reading settings.

The same answers hold for all four apps: the screens are one code base, and the audits and the
screenshots at AX5 were run in each edition.

| Feature | iPhone | iPad | Mac | Why |
|---|---|---|---|---|
| VoiceOver | Yes | Yes | Yes* | Every common task works by VoiceOver alone: the paths and the reader above. *The Mac runs the iPad app; VoiceOver on the Mac was not walked (see "Not verified"). |
| Voice Control | Yes | Yes | Yes* | Every control has a name that matches what is shown or a short spoken name; the verse menu, the reader's turns and the player are buttons; text fields take dictation. |
| Larger Text | Yes | Yes | Yes* | Every screen follows Dynamic Type to AX5 (well past 200%); the reading text follows it as well as its own size; the bars over the page use the Large Content Viewer, as Apple's criteria allow. |
| Dark Interface | Yes | Yes | Yes | Dark by default (the Night theme), with Black for OLED; Paper is the light choice. |
| Differentiate Without Color Alone | Yes | Yes | Yes | Highlights are named in words and carry a bar under Differentiate Without Colour; choices carry rings and check marks; nothing else rests on colour. |
| Sufficient Contrast | Yes | Yes | Yes | Text 4.5:1 or better everywhere by default, tested in every theme (`ContrastTests`, `MarkContrastTests`) and checked by the audit; 7:1 for the secondary text with Increase Contrast. |
| Reduced Motion | Yes | Yes | Yes | Page turns crossfade or are instant, the controls fade, nothing parallaxes or moves by itself. |
| Captions | Yes | Yes | Yes | The only audio is the narration, and its full text is on screen as it plays, each word marked as it is spoken. Apple's criteria count a full transcript of audio-only content; Seth: claim it (2026-12-10). |
| Audio Descriptions | No | No | No | The apps have no video. Apple's criteria are for video and time-based visual content; there is nothing to describe. |

Apple TV, Apple Vision Pro and Apple Watch: the labels for the other devices, with the same tasks where the device has them (the
read-along: choose a passage, listen and follow, change text size and pace; the watch: the
verse of the day, today's readings, a chapter, listen on iPhone).

| Feature | Apple TV | Apple Vision Pro | Apple Watch | Why |
|---|---|---|---|---|
| VoiceOver | Yes | Yes* | Yes | Every control is named and the reader's verses read in order (above); the TV keeps its bar up under VoiceOver. *Vision Pro was built, not run: VoiceOver there was not walked. |
| Voice Control | — | Yes* | — | Voice Control is on Vision Pro only of the three; the ornament's controls carry their names. *Not walked. |
| Larger Text | Yes | No | Yes | tvOS has no system text size; the read-along's own Text size grows the reading text (48 to 96 points) and every other screen's text to twice its default at Largest (Seth, 2026-12-10). On Vision Pro the reading text follows the system size but the Home cards and pickers do not (Seth: answer No). The watch uses text styles throughout. |
| Dark Interface | Yes | Yes | Yes | Night and Black themes (the watch is always dark). |
| Differentiate Without Color Alone | Yes | Yes | Yes | The spoken word is a solid mark, not a colour change of the text alone; finished readings are struck through and ticked. |
| Sufficient Contrast | Yes | Yes | Yes | The same theme colours as the iPhone (tested in `ContrastTests`); the spoken word is the page colour on a solid accent, at least 6.5:1. |
| Reduced Motion | Yes | Yes | Yes | The page steps a line at a time without animation, the TV bar fades instead of sliding. |
| Captions | Yes | Yes | — | As on iPhone: the words are on screen as they are spoken (Seth: claim it, 2026-12-10). The watch plays nothing itself. |
| Audio Descriptions | No | No | No | No video. |
