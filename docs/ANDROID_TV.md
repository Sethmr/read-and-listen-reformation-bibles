# Android TV and Google TV: the read-along

Seth, 2026-12-10, of the Apple TV app: "have it read the bible to my kids word by word where they
watch it so it can help them learn to read ... can we make it for all platforms". This is the
Android twin: the same app (same package, same flavour per edition) gains a TV screen. Built on
branch `claude/android-all-four-cd2d59`, in all four editions.

## What it is

- **On the TV's home screen** the app shows its banner (320 x 180, the edition's artwork and its
  name, `res/drawable-xhdpi/tv_banner.png`, written by `android/tools/make_tv_banner.py`) and opens
  `TvActivity`, the only activity in the `LEANBACK_LAUNCHER` category. Phones and tablets never
  list it; the phone's `MainActivity` stays the `LAUNCHER` entry.
- **The screen** (`ui/tv/ReadAlongScreen.kt`): the chapter's name, a psalm's title, and the verses
  in large type (36 sp body on a 960 x 540 dp TV, about 14 words to a line), inside the TV's
  overscan margins. While the narration plays, the word being spoken is marked (the accent colour
  behind it, from the timing files through `ListeningModel.currentWord`), the other verses are a
  little dimmer, and the page moves so the spoken line sits a third of the way down. When the
  voice reaches the next chapter the screen and the reader's place go with it.
- **The remote:** one row of large buttons, moved along with left and right and pressed with the
  centre button: **Books**, **Previous chapter**, **Play / Pause** (focused at start), **Next
  chapter**. Up and down move the text by hand. The remote's play/pause, next, previous, fast
  forward and rewind keys work everywhere on the screen. Back leaves the app.
- **Books:** a grid of the books under "Old Testament" and "New Testament", opening on the book
  being read, then that book's chapters as numbered tiles opening on the chapter being read.
  Choosing a chapter starts reading it aloud. Books and chapters without a recording are greyed
  but can still be opened to read. Back goes from chapters to books to the reading.
- **The narration** is the same on-demand download as on the phone (docs/NARRATION_DOWNLOAD.md):
  on a TV installed from Play the card offering it appears at launch (the read-along needs it), is
  worked with the D-pad, and Play does the download. Play pressed for a book not yet downloaded
  opens the same card. The screen stays on while the narration plays.
- Everything else is shared with the phone screens in the same process: the model, the reading
  place, plan ticks (a chapter heard to its end ticks a plan as it does on the phone), the media
  session (the TV's own now-playing and the remote's media keys outside the app).

Every phrase on the TV screen is one the app already had, so no new translations were needed.
Rules that can be tested are in `core/ReadAlong.kt` (`ReadAlongTests.kt`), including a check that
every word the narration times exists in the text the screen shows, in all four editions.

## The manifest

- `<uses-feature android:name="android.software.leanback" android:required="false"/>` and
  `<uses-feature android:name="android.hardware.touchscreen" android:required="false"/>`: one app
  for phones and TVs. No other feature the app uses is implied as required (no camera, no
  telephony, no location).
- `TvActivity` with `MAIN` + `LEANBACK_LAUNCHER` and `android:banner`; the application has the
  banner too.
- No new permission.

## What Google Play needs (Seth's steps; nothing has been done in Play Console)

Same package is allowed cleanly: Play serves one app to phones and TVs when the manifest
declares leanback as not required, and the TV form factor is opted into separately.

1. **Opt in to Android TV** for each app: Play Console > the app > Test and release > Advanced
   settings > Form factors > Add form factor > Android TV, which also asks for the TV terms to be
   accepted.
2. **Store listing for TV:** at least one TV screenshot (1920 x 1080 or 3840 x 2160) and the TV
   banner graphic (1280 x 720) in the main store listing's "Android TV" section, per language.
3. **Release** to a track that includes the Android TV form factor (the same bundle).
4. **TV review:** Google reviews the app against the TV app quality guidelines before it appears
   on TVs, separately from the phone review, and emails the result; a rejection lists what to fix.
   What they look for, and where this build stands: leanback launcher entry and banner (done);
   everything reachable with the D-pad, nothing that needs touch (done: the TV screen and the
   narration card; the phone's screens are not reachable from the TV launcher); no prompt to use a
   phone; Back leaves; media keys and a media session for an audio app (done); landscape (the
   screen is laid out for it).
5. Google TV devices are Android TV OS 12 and later; the app's minSdk 26 covers every Android TV.

## Verified, and not

There is no Android TV system image on this Mac and none was downloaded. The TV screen was run on
the tablet emulator (`tw_tablet`, API 37) set to a TV's 1920 x 1080 at 320 dpi (960 x 540 dp),
launched straight at `TvActivity`, and driven only with D-pad and media key events
(`adb shell input keyevent`): the English app (Psalm 23 read aloud with each word marked and the
page following; Pause, Next chapter, the media play/pause key; Books opening on Psalms, the chapters
opening on 23, a chapter chosen and started), the French app (John 3 read aloud word by word, the
buttons and the book grid in French, "1 Thessaloniciens" fitting its tile) and the Spanish app (John
3 read aloud). The `LEANBACK_LAUNCHER` entry was checked with `cmd package query-activities` for
both installed editions. Found and fixed on the way: the first key press landing on Books instead of
Play, the chapter name scrolling away, a chapter without a recording leaving the old one on screen,
and long book names cut off. On a tablet, after a touch, the first D-pad press still lands on the
first button (the system leaves touch mode itself); a TV has no touch mode, and there it starts on
Play. Not seen: the TV home screen showing the banner, a
real TV remote, the narration download through Play on a TV. To see them: install the "Google TV"
or "Android TV" system image (SDK Manager), make a TV AVD, and install the debug APK.
