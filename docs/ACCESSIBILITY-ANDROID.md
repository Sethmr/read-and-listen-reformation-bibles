# Accessibility on Android

What the Android app does for people who listen with TalkBack, read with large text, or use other
accessibility settings, on a phone, tablet, Chromebook, Android TV and Android Auto. It covers all
four editions (Geneva, Reina-Valera, Diodati, Bible Martin): they share one codebase. iOS's
VoiceOver work is the model, and the phrases TalkBack speaks are the same as iOS's, from the
editions' `phrases.json`.

The aim: a blind reader can open the app and be listening where they left off in two swipes and a
double tap, can move by verse, chapter and page, and is never talked over while the voice reads.

## TalkBack

**From launch to listening.** With TalkBack on, the top and bottom bars stay visible (there is no
"tap the middle of the page" to bring them back). TalkBack starts on the top bar's first control,
so the path is: Back, swipe to the chapter, swipe to **Listen**, double tap. Listen carries on from
where the voice last stopped in this chapter (`resumePoint`), or from the top of the page shown.

**Order.** The top bar first, then the page, then the player, then the bottom bar
(`MainActivity`: `isTraversalGroup`, `traversalIndex`). While a sheet is open the page and bars
behind it are hidden from TalkBack, Switch Access and Voice Access (`hideFromAccessibility`), so a
swipe stays on the sheet. Each sheet is a pane with a title (`paneTitle`), which TalkBack reads as
it opens, and its title is a heading.

**The page.** The page is drawn on a canvas, so `ui/reader/PageSemantics.kt` lays one node over
each verse shown:

- It reads the number, then the text: "Verse 16. For God so loved the world, ..." A verse that
  began on the page before reads "Verse 16, continued."
- After a pause, what is saved on it: "Bookmarked, highlighted yellow, has my note."
- A double tap opens the verse's sheet. Its actions (TalkBack's actions menu, or a swipe up or
  down to pick one): Listen from here, Add or Remove bookmark, Highlight (in the colour last used)
  or Remove highlight, My note or Add my note, Copy, Share. Each says what it did ("Bookmark
  removed", "Copied").
- A chapter's heading is a heading, so TalkBack's heading navigation jumps chapter to chapter.
- The footer reads "John 3, page 2 of 9".
- When a page turns by a swipe or a key, TalkBack says the new page ("John 3, page 3 of 9"). When
  the voice turns it, nothing is said.

**The player.** The middle of the player bar is one control, "Player", whose value is where the
voice is: "John 3, verse 16, playing". It is adjustable: TalkBack's adjust gestures (or the volume keys
while it has focus) move a verse back or forward. Its actions are Play or Pause, Previous and
Next chapter, Faster, Slower, Sleep timer (each choice said), My note, and Close player. A double
tap, when the page has moved away from the voice, brings the page back to it. The bar's own
buttons stay as they were, each with its name.

**Nothing over the voice.** While the voice reads, TalkBack says nothing per word or verse: no
live regions, no announcements. The one exception is a new chapter's name as the voice reaches it,
said politely once. Reading settings > Listening with TalkBack > **Announce each new chapter**
turns it off.

**Media controls.** The narration runs in a Media3 `MediaLibraryService`, so a headset's buttons,
the lock screen and TalkBack's own media control gesture all play, pause and skip;
next and previous are chapters.

## Large text and display size

Checked at font size 200% with Display size at its largest (546 dpi on a 420 dpi phone), on every
sheet and the reader:

- Text is in `sp` and nothing has a fixed height that text must fit, so rows grow.
- A row of choices side by side (Saved's tabs, the font tiles, the verse sheet's three actions and
  its colours) measures its longest word at the current size
  (`columnsThatFit` in `Sheets.kt`). If a word would break, the row stacks into one full-width row
  per choice instead. The book grids widen their cells with the font scale, so "Zechariah" stays
  whole; the TV pickers drop columns the same way.
- A sheet's title may take two lines.
- The top bar's chapter name and the player's reference shrink to about two thirds before they
  are cut (`FitText`). The player's reference, if even that will not fit, is left out: the page
  footer and the player's TalkBack value both say it.
- The page itself is the reader's own text size (Reading settings), which the system font scale
  does not change, as on iOS.
- Every touch target is at least 48 dp (`HitSize`), which the UI tests check at 100% and 200%.

## Contrast, colour and motion

- **Contrast.** `ContrastTests` holds every pair the app draws to WCAG 2: body text on the page
  7:1 (AAA); verse numbers, footers and secondary text 4.5:1 on the page and on a sheet; text on
  each highlight 7:1; text on the verse and word being read, the selected verse, and those over
  each highlight 4.5:1; the TV's focused button 4.5:1. Two secondaries moved a little to pass on
  a sheet (Night 0x85827D to 0x87847F, Black 0x7C7972 to 0x827F78), and the word and selection
  tints now match iOS's `AccentTint`.
- **Raised contrast** (Android 14 and later, Settings > Accessibility > Colour and motion >
  Colour contrast): secondary text takes iOS's Increase Contrast colours (7:1), and a highlight
  gets a solid bar along its lower edge in iOS's mark colour (3:1 against the page and the fill).
- **Colour correction**: the same bar, so a highlight shows by more than its tint. TalkBack says
  the colour by name, and the verse sheet names each colour under its swatch.
- **Remove animations**: Compose follows the system's animator scale, so page turns and sheets
  are instant when animations are off.

## Switch Access, Voice Access, keyboard and D-pad

- Everything TalkBack can do, Switch Access can: the verse and player actions appear in its menu.
- Voice Access: every icon button's name is its visible meaning ("Listen", "Search", "More"), so
  "tap Listen" works; each verse is a control, so it gets a Voice Access number.
- **Keyboard** (a Chromebook, a tablet's keyboard): Tab moves through the controls and reaches the
  page; on the page, the arrow keys and Page Up and Page Down turn it, and Space plays and pauses
  the voice. A D-pad does the same on a phone or tablet.

## Android TV, the second screen and Android Auto

- **TV read-along**: each button has its name; the picker's headings (Old and New Testament) are
  headings; a chapter tile reads "John 3", not "3". The chapter announcement works the same way
  with TalkBack on.
- **Second screen** (a cable or wireless display): it shows the read-along, and the phone stays
  the remote with all of the above.
- **Android Auto** draws its own screens from the media library: rows are full names ("Genesis",
  "Genesis 1") and the car's own screen reader reads them.

## Tests

- `app/src/test/.../ContrastTests.kt` (unit test, every flavour): the WCAG pairs above.
- `app/src/androidTest/.../AccessibilityScreens.kt` (on an emulator or device): one test per
  screen (the reader, the player, the verse sheet, Books, Search, Saved, Reading plans, Reading
  settings, the study reminder, verse notifications, Show on a TV, the TV read-along and its
  picker). Each opens its screen through the debug launch extras, checks what matters there (a
  verse is one node with its actions; the player is adjustable with its actions; headings), and
  runs Google's Accessibility Test Framework through Compose (`enableAccessibilityChecks`):
  labels, 48 dp targets, contrast of what is drawn, duplicate names, traversal.

  ```bash
  ./gradlew :app:connectedGenevaDebugAndroidTest
  ```

  Last run 2026-12-10 on an Android 17 emulator: 14 of 14 pass at font scale 100%, and again at
  200% with the largest display size. The tests use Espresso 3.8 (alpha): the 3.7 that Compose's
  test library brings calls a method Android 17 removed (`InputManager.getInstance`).

## Not yet checked by hand

- A full walk with TalkBack's real gestures on a phone. On the emulator, TalkBack started on Back
  and the order was as above, but injected swipes are unreliable under TalkBack (one landed as a
  double tap), so the path was confirmed from the semantics tree rather than by ear.
- Where focus lands when a sheet closes: TalkBack goes back to the top of the screen (Back, then
  Listen) rather than to the control that opened the sheet.
- Switch Access and Voice Access on a device, a Chromebook's keyboard, TalkBack on a real TV, and
  Android Auto on a head unit.
- The Spanish, Italian and French phrases added for this (14 each) were written by a separate
  translator model and are unreviewed (`doubts` in each edition's `phrases.json`).
