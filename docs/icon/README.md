# The app icon

One design for every Bible in the family: the word "Bible" in the app's language above an open
book, the year of that Bible below it, and one word on the page marked in red, as the app marks
the word being read aloud. From app to app only the word and the year change.

Seth chose it on 2026-12-08: the open book with the red mark, "word above, years below with
slightly larger and a good bit bolder font".

## The files

| What | Where |
|---|---|
| The script that draws everything | `tools/make_app_icon.swift` |
| The typeface (EB Garamond Bold, SIL Open Font License) | `tools/fonts/` |
| The iOS icon, an Icon Composer document | `Geneva/AppIcon.icon` |
| The picture the lock screen shows while listening (flat, 1024 px) | `Geneva/Resources/NowPlayingArtwork.png` |
| The Android adaptive icon | `android/app/src/main/res/drawable/ic_launcher_{background,foreground,monochrome}.xml`, `mipmap-anydpi-v26/ic_launcher.xml` |
| The 512 px Google Play icon | `docs/store/play/graphics/icon-512.png` |
| One Icon Composer document and one flat 1024 px PNG per language | `docs/icon/family/` |
| Apple's renders of them, and the sheet | `docs/icon/renders/`, `docs/icon/sheet.png` |
| The icon on the iOS 17.0, 26.0 and 27.2 simulators | `docs/icon/simulators.png` |

All of these are written by the script. Change the script and run it again; do not edit them by hand.

## The family

| App | Word | Year | Folder |
|---|---|---|---|
| English, Geneva Bible | BIBLE | 1599 | `family/en-1599` |
| Spanish, Reina-Valera | BIBLIA | 1865 | `family/es-1865` |
| French, David Martin | BIBLE | 1744 | `family/fr-1744` |
| Italian, Diodati | BIBBIA | 1641 | `family/it-1641` |

The rule for the year (Seth, 2026-12-08): the year of the text the app carries, "so long as that
year is something people think about that know that version of the bible. If it's completely
arbitrary the first edition may be worth it."

- **Spanish, 1865.** The revision is known by its year; the Bible is called the Reina-Valera 1865.
  (Reina's first edition is of 1569, Valera's revision of 1602.)
- **French, 1744.** Martin's Bible is cited as the Martin 1744. (His first complete Bible is of 1707.)
- **Italian, 1641.** The text is a 19th-century revision whose own files say "Diodati Bible 1885",
  and eBible's catalogue says translated 1641, revised 1821 (`docs/lang-pilot/REPORT.md`). Nobody
  knows this Bible as "the 1885" or "the 1821", so by the rule it takes the year people attach to
  Diodati: 1641, his own revised edition, which the later texts follow. His first edition is of
  1607; that is the other candidate if a strict first edition is wanted.

That the years 1865, 1744 and 1641 are the ones readers of each Bible know is my reading, not a
checked fact; a native reader of each should confirm it before a store listing uses them.

Only the English icon is wired into an app; the other three are files.

English and French share the word BIBLE, so those two icons differ only by the year.

## Rebuilding

From the repo root:

```bash
swift tools/make_app_icon.swift --word BIBLE --year 1599 --out docs/icon/family/en-1599 --icon Geneva/AppIcon.icon --artwork Geneva/Resources/NowPlayingArtwork.png --android android/app/src/main/res --play docs/store/play/graphics/icon-512.png
```

```bash
swift tools/make_app_icon.swift --word BIBLIA --year 1865 --out docs/icon/family/es-1865
```

```bash
python3 tools/icon_sheet.py
```

The last one needs Xcode (it runs Icon Composer's `ictool`) and Pillow.

## How it is built

- **Layers.** Back to front: `block` (the book behind the pages), `pages`, `spoken` (the red word),
  `year`, `title`. The background is a gradient set in the document, not a layer. Liquid Glass is on
  for the book and off for the type and the red word, which it would only blur.
- **Appearances.** Default and Dark use the colours as drawn. For Clear and Tinted each layer has a
  grey level (the `tinted` fill in `icon.json`), so the book stays bright and the red word becomes a
  grey pill.
- **Type.** EB Garamond Bold, converted to outlines, both lines at one size. Its figures are
  old-style (the 1 is short; 3, 4, 5, 7 and 9 hang below the line). The year sits on one baseline
  for every app.
- **Android.** The same paths as vector drawables, drawn at 0.70 of the 108 dp canvas so the whole
  drawing stays inside the 66 dp circle a launcher may mask to. The themed (monochrome) icon uses
  opacity where iOS uses grey levels.
- **Older iOS.** iOS 17 and 18 have no Liquid Glass. Xcode makes their icon from the same document
  when it builds the app: a flat picture of the glass version, light rim included.
- **Never load the icon by name.** An Icon Composer icon is not an image UIKit can load. With this
  icon, `UIImage(named: "AppIcon")` raises an exception on iOS 26 and 27 (the app crashed when
  listening started, until the lock-screen artwork was given its own image) and returns nil on
  iOS 17. Anything in the app that needs a picture of the icon uses `NowPlayingArtwork`, a loose PNG
  in the app's resources and not in the shared asset catalog, so that each sibling app can carry
  its own beside its own `AppIcon.icon`.

## What reads at what size

From Apple's renders of the default appearance:

| Size | Where it appears | Word | Year |
|---|---|---|---|
| 180 px | iPhone Home Screen | clear | clear |
| 120 px | Spotlight, smaller Home Screens | readable | readable |
| 87 px | Settings | can be made out | marginal |
| 60 px | Notifications | no | no |

Below 87 px the two lines become thin gold bars and the book carries the icon.

## What the simulators showed (2026-12-08, build 1.0.2 (4))

See `simulators.png`.

- **iOS 27.2 and 26.0 (iPhone 17).** The layered icon with Liquid Glass. All four Home Screen
  styles were set through Customize and looked at: Default and Dark keep the gold on near-black;
  Clear and Tinted show a white book and white type on glass, the red word as a grey pill.
- **iOS 17.0 (iPhone 15).** The flat picture Xcode generated. It reads the same; a thin light rim
  runs round the edge, which the icons Apple drew for iOS 17 do not have.
- Not looked at: iOS 18, any iPad, a real device, and Android on an emulator or phone (the Android
  build was only compiled, and its icon resources checked inside the APK).

## History

The three first candidates (open book, open book with the red mark, bound book) and the trials of
where to put the word are in git: commits `9dd5752`, `9e86396` and `893ad2e`.
