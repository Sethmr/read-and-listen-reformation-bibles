# Store screenshots

Every store screenshot is a real capture of the app with a caption set above it. Nothing is
drawn by hand, so the set can be rebuilt after any change to the app.

## The parts

| File | What it does |
|---|---|
| `shots.json` | The list of shots, in store order: an id, a caption, and the DEBUG launch arguments (see `Geneva/App/DebugLaunch.swift`) that put the app on that screen. |
| `capture.sh` | Launches the app once per shot on one simulator and saves the raw captures to `.build/screenshots/raw/<class>/`. |
| `compose.swift` | Sets one raw capture under its caption at an exact store size. |
| `build_set.sh` | Runs `compose.swift` over a class and writes `docs/store/screenshots/<class>/`. |
| `compose_premium.swift` | The 1.1 restyle: three directions (`binding`, `paper`, `lamplight`), bigger captions, the screen larger or in a phone, an enlarged callout from the capture itself, grounds from the 1599 scan in `assets/`. |
| `compose_11.swift` | The 1.1 set in Seth's pick, Rag paper: frames per device, the screen trimmed to its text, callouts of whole lines placed between lines, captions sized and kept to one height per set. |
| `build_set_11.sh` | Runs `compose_11.swift` over a class and writes `docs/store/screenshots/1.1/<class>/` (JPEG) and its contact sheet. |
| `directions.sh` | Renders the three directions on three shots each and their contact sheet (`docs/store/screenshots/1.1-directions/`). |

## Rebuild the whole set

Build the Debug app for the simulator first (always through the shared build queue,
`$HEAVY_RUN`; unset, the command runs directly). The store
build carries no Geneva marginal notes (the Release configuration leaves `notes-*.json` out;
legal ledger item 171), so this Debug build leaves them out too, and `capture.sh` refuses a
build that has them:

```
$HEAVY_RUN xcodebuild -project Geneva.xcodeproj -scheme Geneva \
  -destination 'platform=iOS Simulator,id=<any simulator id>' -derivedDataPath .build/dd \
  EXCLUDED_SOURCE_FILE_NAMES='notes-*.json' build
```

Then, for each device class:

```
tools/screenshots/capture.sh <iPhone 6.9-inch simulator id> phone
tools/screenshots/build_set.sh phone 1320 2868

tools/screenshots/capture.sh <iPad 13-inch simulator id> pad
tools/screenshots/build_set.sh pad 2064 2752
```

`xcrun simctl list devices | grep geneva-` lists the simulators made for this project
(`geneva-promax` for the phone set, `geneva-ipad13` for the iPad set).

The iPhone Duo has two sets, composed at the device's own pixel sizes (App Store Connect's sizes
for it, if it asks for any, were not known on 2026-12-07; recompose with other numbers if so):

```
# fold closed, then:
tools/screenshots/capture.sh <iPhone Duo simulator id> duo-outer
tools/screenshots/build_set.sh duo-outer 1398 2034
# fold open, then:
tools/screenshots/capture.sh <iPhone Duo simulator id> duo-inner
tools/screenshots/build_set.sh duo-inner 2853 2007
```

`docs/store/screenshots/sheets/<class>.jpg` is a contact sheet of each set, for looking only.

## Adding shots to a set already in the store (1.1)

Version 1.1 adds `08-plans` (M'Cheyne's calendar, twelve days ticked) and `09-words` (the verse
menu on John 3:8 with its old words: listeth, whence, whither). They are composed beside the 1.0
files, which stay as they are: capture and compose only the new ids, from a build in its own
derived-data folder so another session's `.build/dd` is left alone:

```
$HEAVY_RUN xcodebuild -project Geneva.xcodeproj -scheme Geneva \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/dd-shots-1.1 \
  EXCLUDED_SOURCE_FILE_NAMES='notes-*.json' ARCHS=arm64 build
export GENEVA_APP=$PWD/.build/dd-shots-1.1/Build/Products/Debug-iphonesimulator/Geneva.app
tools/screenshots/capture.sh <simulator id> phone 08-plans 09-words
tools/screenshots/build_set.sh phone 1320 2868 08-plans 09-words
```

Upload order for 1.1 (ten at most per slot): the Duo slot starts with the spread
(`duo-inner/07-spread`), then the outer set with the two new shots, then the other inner shots.

Run one simulator at a time and shut each down after its captures: the Studio is shared.

The Duo outer screen keeps a strip down its right side for the status bar, which shows over every
sheet; `build_set.sh` crops the Duo outer captures at x 1170 (`--crop`), where the app's content
has already ended.

## Rules

- Captions are plain claims about what the screen shows. A caption never names a feature the
  app does not have, never shows a price, and never names another platform.
- The status bar is forced to 9:41, full battery and full signal by `capture.sh`.
- `capture.sh` wipes the app's saved data on that simulator at the start, so every run begins
  from the same state. Do not point it at a simulator whose saved data matters.
- The iPhone Duo's fold cannot be driven from a shell script. Set it open or closed in the
  Simulator (a Claude session can do it with the iOS Simulator tool's `set_posture`), then run
  `capture.sh` with `duo-inner` or `duo-outer`.
- A Mac shows an iPad app's iPad screenshots on the Mac App Store, so App Store Connect has no
  slot for a Mac set. `docs/store/screenshots/mac/` is for Seth's own use (2880 x 1800): each
  shot is the app's own window on the Mac, captured with `screencapture -l <window id> -o`
  after `open ~/Applications/Geneva.app --args -genevaFirstRunDone 1 <the shot's args>`, then
  `tools/screenshots/build_set.sh mac 2880 1800`. The listening shot plays about three seconds
  of narration aloud.
- Look at every finished image before it goes to App Store Connect. A shot that caught a
  half-drawn screen is fixed by raising its `wait` in `shots.json`.
- App Store Connect's main iPhone slot ("iPhone with Dynamic Island, medium display") takes
  1206 x 2622 or 1179 x 2556, not the 6.9-inch size. For 1.0 the `phone` set was resampled:
  `sips -z 2622 1207 f.png && sips -c 2622 1206 f.png` on a copy of each file. The 6.9-inch
  originals can go in Media Manager's larger slot if wanted. The Duo slot takes both Duo sizes
  mixed (10 at most: the 6 outer, then 4 inner). One upload call through the Chrome tool is
  limited to 10 MB, so upload in groups.
