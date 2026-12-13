# Narration as a download: design note

Status: decided by Seth 2026-12-09 (question cards in the narration-download session; see
"Decisions" at the end). Branch `narration-download`.

## What Seth asked for

Seth, 2026-12-09: "I'm cool with downloading after launch so long as there is a good way to
handle it where they eventually have it all if they want it. You could make it something that
asks the user if they want to be able to access it at all and state the size of it in an
onboarding process. I don't think I want to offer a streaming service, so it would be the only
way to listen to it."

So:

- The store download carries the text, the word timings (11 MB) and everything else. Reading,
  search, plans, notes and old words work offline from the first launch, as today.
- The narration (1,189 tracks, 1.1 GB) is not in the app. A first-run card asks whether the
  reader wants it, states the size, and on yes downloads all of it in the background.
- The download survives the app being closed or killed and carries on where it was. Progress
  shows in Settings (Listening). A reader who said "Not now" can start it from Settings or from
  any listen button (the play button, "Listen from here", CarPlay).
- No streaming. A chapter plays only from the device. Once everything is down, the app works
  offline exactly as 1.1 does.
- "Remove narration" in Settings gives the space back; it can be downloaded again.

## Where the files live: three options

| | Apple-hosted asset packs (Background Assets) | On-Demand Resources | A host of our own (e.g. Cloudflare R2) |
|---|---|---|---|
| Who serves the files | Apple, from App Store Connect, like the app itself | Apple | Manu Games |
| OS floor | **iOS 26** (`AssetPackManager`, checked in the iOS 27.2 SDK) | iOS 9 | iOS 17 with `URLSession` background downloads |
| Status | Apple's current answer (WWDC25), still growing in iOS 27 | **Deprecated in iOS 27.** From early 2027 App Store Connect refuses ODR uploads from apps that never used it, which is Geneva. Not viable. | Ours to keep running |
| Limits | 200 GB and 200 packs per app record; included in the developer membership, no cost | 512 MB a pack before iOS 18 | Storage about 2 cents a month for 1.2 GB; R2 has no egress fee; one Worker or bucket per edition |
| Background download | Yes: the system downloads through a small downloader extension, also while the app is closed, and resumes | Only while the app holds a request | Yes, `URLSession` background session |
| Removed by the system? | No: "the system won't automatically remove your asset packs while your app is installed" (Apple's docs) | Yes, purgeable when storage is low | No (our files in Application Support) |
| Network code in the app | None of ours: the app asks the system for a pack and the system fetches it | None of ours | Ours: a `URLSession` to a Manu Games address |
| Privacy | The device talks to Apple only, as it does to update the app. "Never contacts Manu Games" stays true. Label stays "Data Not Collected". | Same as Apple-hosted | Our server sees each reader's IP address and what they fetched. The policy's "never contacts Manu Games" breaks; that is a material change with 30 days' notice under the policy's own promise, and the README's "no network code at all" goes. |
| Build changes | A downloader-extension target, an App Group on the app and the extension, three Info.plist keys, packs uploaded to App Store Connect apart from the build | Tags in the project | A download manager, a bucket, upload script |
| Testing before release | `xcrun ba-serve` mock server on the Mac (needs a local HTTPS certificate trusted by the simulator), then TestFlight | Xcode | Any server |

**Recommendation: Apple-hosted asset packs.** It is the only choice that keeps every privacy
promise intact, costs nothing, needs no server, and Apple guarantees the files stay once
downloaded. Its one problem is the OS floor.

## The OS floor: iOS 26 versus the app's iOS 17

Asset packs need iOS 26. 1.1 (in review now) lowered the floor to iOS 17. After iOS 18 Apple's
numbering jumped to 26, so the older group is iOS 17 and 18: the iPhone XS, XS Max and XR and
older (iOS 26 runs on the iPhone 11 and later). One build goes to every OS version; app thinning
varies what a device gets by model, never by OS version, so audio kept inside the app for iOS 17
and 18 would also be inside it on iOS 26. Three ways to square it:

1. **Raise the floor to iOS 26 in 1.2 (recommended).** iPhones on iOS 17 and 18 cannot install
   1.2; the App Store offers them the last version that runs, 1.1, which keeps the whole
   narration inside it. They keep a complete, offline app, frozen at 1.1 (no plan playback or
   widgets). Every iPhone from the 11 on runs iOS 26, so this is the older-phone minority.
   To check before relying on it: the App Store's "last compatible version" offer is certain
   for people who already had the app; for someone new on an old phone it has historically
   needed a prior download on that Apple ID.
2. Keep iOS 17 and give iOS 17 and 18 no narration in 1.2 (read only, with "Listening needs
   iOS 26 or later"). Worse than 1: an older phone that updates from 1.1 loses narration it had.
3. Keep iOS 17 and serve iOS 17 and 18 from our own host. Two download systems, and every privacy
   cost of the own-host column for a shrinking group.

## People who already have the narration (1.0.1 is live, 1.1 in review)

An update replaces the app, so updating to 1.2 removes the 1.1 GB that came inside it; nothing
can carry it over. The app knows an updater (a saved reading place, or a saved listening
position, from before 1.2), and for them the card says so plainly: "The narration is now a
separate download, so this update made the app smaller. Download it again (1.1 GB)?" Someone
who had been listening gets the card on first launch; someone who only read gets the same card
a new reader gets. The What's New must say it too (draft below, for Seth).

## How it works (with option 1)

- **Packs**: one asset pack per book, 66 packs (`audio-GEN` ... `audio-REV`, of the 200
  allowed), each with the "on demand" policy so nothing downloads without the reader's yes.
  Per-book packs let the reader's current book come first, make a book playable as soon as it
  lands, and mean a failure costs one book, not the whole download. A pack holds
  `Audio/<BOOK>-<NNN>.m4a`, the same names as today. `tools/build_asset_packs.py` writes the
  manifests and runs `xcrun ba-package`; uploading is a separate step (Transporter or App Store
  Connect) for Seth's account.
- **The app**: a `NarrationLibrary` keeps the wanted/not-wanted choice and asks
  `AssetPackManager` for the missing books, a few at a time, the current book first.
  `AudioOutput` finds a track's file through it (the pack's file, or the bundle in a debug
  build that still has `Resources/Audio`). Listening is offered for a verse only when its
  book's pack is on the device; otherwise the listen buttons open the download card.
- **Kill and resume**: the system keeps downloading while the app is closed. On launch the app
  asks again for every book it still wants; books already down return at once, others pick up.
- **Storage full**: before starting, the app checks the free space the system would give an
  important download (`volumeAvailableCapacityForImportantUsage`) against what is left to
  fetch, and if it is short says how much is needed. A download that fails for space stops and
  says so, keeping what it has.
- **Cellular**: the card says the size and suggests Wi-Fi. The system decides the network
  for asset packs; the app does not add network code of its own to check it. (To verify on a
  device on cellular before release.)
- **No network at all**: the reader can still read everything. A listen button on a book that
  is not down explains it needs a connection once, then works offline.
- **CarPlay**: a book not yet downloaded is greyed, as a book with no recording is today.

## The sibling editions

Reina-Valera, Diodati and Martin each have their own app record, bundle id and voice pack, so
each uploads its own 66 packs to its own record; the code is shared and the pack names are the
same. Their own card text goes through `phrases.json` like every other string.

Built for all three on branch `ios-siblings-parity` (2026-12-10, Seth: all four apps get every
1.2 feature): iOS 26 floor, `NARRATION_PACKS=1`, Release without `*.m4a`, a downloader target
each (`<Target>NarrationDownloader`, `<bundle id>.NarrationDownloader`, App Group
`group.<bundle id>`), and `Editions/<id>/Bundle/narration-sizes.json`. Packs built (not in git)
in the main checkout's `data/asset-packs/<id>-1.2/` with
`tools/build_asset_packs.py --audio …/Editions/<id>/Bundle/Audio --data Editions/<id>/Bundle --out …`:
Martin 1.09 GB, 74.0 hours; Reina-Valera 0.98 GB, 66.2 hours; Diodati 1.19 GB, 80.9 hours.
`tools/check_release.py --edition <id> [--audio <dir>] [--app <built app>]` checks a sibling.

Martin is on the App Store (1.0, audio inside the app), so Martin 1.2 has Geneva's updater
problem: an update removes the narration that came inside 1.0, and the card's "updated" wording
shows for a reader who had listened. The 1.2 privacy and listing wording for Martin
(`docs/store/martin/`) must say the narration is a download, as Geneva's does; that is the store
lane's and Seth's (the earlier line "Bible Martin and the other siblings keep the narration
inside their apps" no longer holds from 1.2).

## Android (Seth: "Now, alongside iOS")

Google's equivalent is Play Asset Delivery: on-demand asset packs served by Google Play, no
server of ours, and Android's floor is not an issue. Same shape, separate work: the Android app
today ships the narration as two install-time packs (`narration_ot`, `narration_nt`); they become
on-demand packs read through the asset-delivery library, with a Kotlin port of `Narration` and the
same card. Built on branch `narration-download-android` (from this branch), 2026-12-10: see
"Built (Android)" below. The public wording below was written to stay true either way; the one
Android line to change once it ships is marked there.

## What changes in public text (each needs Seth's approval, after the legal gate)

- Listing: "stored on your device", "Works with no internet connection", and "The download is
  about 1.3 GB because the full narration is included".
- App Review notes: "Nothing is downloaded after install" and the size paragraph.
- Privacy policy: "the Bible text and the narration are both inside the app".
- README (public repo): "carries ... its whole narration inside the app", "No network code at
  all", the "network use: none" badge.

Drafts of each are in "Public wording for Seth" at the end of this note.

## Decisions (Seth, 2026-12-09, question cards)

1. Hosting: "Apple-hosted (Recommended)".
2. Older iPhones: he first asked "iOS 17-18 keeps the audio in the app, but iOS 26+ uses this
   system. Can we do that?" Told that one build goes to every OS version, so the way to get that
   is for 1.2 to need iOS 26 while iOS 17 and 18 get 1.1 with the audio inside: "Yes, 1.2 needs
   iOS 26".
3. Android: "Now, alongside iOS". The Android section below is the plan for it.

## Built (iOS), 2026-12-09

- `GenevaCore/Sources/GenevaCore/Narration.swift`: the choice, the books on the device, order,
  space, progress and failures; `NarrationTests.swift` (20 tests). `narration.json` in Application
  Support keeps the choice, the books last found on the device (so a play at launch works before
  the system has been asked again) and whether the install came from a version with the narration
  inside.
- `Geneva/Listen/NarrationPacks.swift`: `AssetPackManager` behind `NarrationFetching`. On-device
  checks are local file lookups: `assetPackIsAvailableLocally` refreshes the server manifest first
  (7 s, then a failure with no connection, seen on the simulator).
- `NarrationDownloader/` (ExtensionKit target, `StoreDownloaderExtension`), the App Group
  `group.com.manugames.geneva` (the same id the widgets branch uses), and the three `BA…` keys in
  `Config/Info.plist`, behind `#if NARRATION_PACKS` (every app target defines it since 1.2).
- The app targets' floor is iOS 26.0. Their Release builds leave `*.m4a` out.
- `Geneva/Chrome/NarrationViews.swift`: the card and the Reading settings section. Listen
  buttons, "Listen from here", Magic Tap and CarPlay offer or grey a book that is not downloaded.
- `tools/build_asset_packs.py` writes `narration-sizes.json` and the 66 `.aar` packs;
  `tools/check_release.py --app` now checks the built app has no audio, the size file, the
  extension and the keys.

### Tried on the iPhone Duo simulator (iOS 27.2), against Apple's mock server

Fresh install: no audio in the app (47 MB debug build), the reader works, and the card states
"1.21 GB" and "more than 80 hours". Download: all 66 packs came from the mock server. Killed the
app twice mid-download: on relaunch 3 of 66, then 44 of 66 were there (the system kept fetching
after the kill), and the app carried on without asking again to 66 of 66. Listening after: Genesis
1 and, at launch, Revelation 22 played from the packs with the words marked. Reading settings
showed "On this device 1.21 GB"; Remove asked first and left "Not downloaded" with a Download
button. Not tried on the simulator: a Listen press on a book not downloaded (covered by
`listeningRefusesABookNotDownloadedAndOffersIt`), no connection, a full disk, cellular, and any
real device. On the simulator, deleting the app left the packs in the system's store; Apple's
documentation says they go with the app on a device.

### Testing locally (how it was done)

1. `python3 -I tools/build_asset_packs.py --audio <Resources/Audio> --out <dir>` on the Mac with
   the audio.
2. A self-made CA and a `localhost` certificate (openssl); the identity in a throwaway keychain
   added to the search list for the test only (Seth's yes, 2026-12-09); the CA given to the
   simulator with `xcrun simctl keychain <udid> add-root-cert ca.pem`.
3. `xcrun ba-serve serve <dir>/*.aar --host localhost --port 59162 --choose-identity-automatically`.
4. The override: the simulator's Settings, Developer, Development Overrides pane fails to load on
   the iOS 27.2 runtime, and `ba-serve url-override` run inside the simulator reports success but
   stores nothing. What worked: `xcrun simctl spawn <udid> defaults write
   com.apple.backgroundassets.managed MBAURLOverride -data <hex>`, where the hex is
   `NSKeyedArchiver.archivedData(withRootObject: URL(string: "https://localhost:59162")! as NSURL,
   requiringSecureCoding: false)`, then restart the app.

### Before release (Seth)

- Upload the 66 packs to App Store Connect for the Geneva record (Transporter, or the asset pack
  page) and test them in TestFlight on a real iPhone on iOS 26, including cellular and a Mac
  running the iPad app (Apple-hosted packs on "Designed for iPad" are unverified).
- Approve the public wording below; the legal gate runs first.

## Built (Android), 2026-12-10 (branch `narration-download-android`)

One Android codebase serves every edition, so the English app and the three siblings all get the
download (on iOS only Geneva does).

- **Packs**: `android/narration_ot` and `narration_nt` are now `on-demand` (were `install-time`).
  Two packs, not 66: the Old Testament is 929 MB and the New 285 MB, each under Play's 1.5 GB
  per-pack limit (Play allows 100 packs and 30 GB of on-demand packs per app; read 2026-12-09 at
  support.google.com/googleplay/android-developer/answer/9859372). Splitting per book, as on iOS,
  would let a book play as soon as it lands; it needs 66 Gradle modules and is left as a possible
  later step. `tools/check_bundle.py` now fails a bundle whose packs are not on-demand, that has
  recordings in the base, or that lacks the size file.
- **Library**: `com.google.android.play:asset-delivery-ktx:2.3.0` (latest on Google's Maven,
  2024-12-17). `audio/NarrationPacks.kt` asks for a pack with `fetch`, listens to its states,
  finds the files at `getPackLocation(pack).assetsPath()/audio/<BOOK>-<NNN>.m4a`, removes with
  `removePack`, and reads free space with `StorageManager.getAllocatableBytes`. `AudioEngine`
  plays a pack file by path; a debug APK keeps its sample chapters in its own assets and then never
  offers the download (`-Pgeneva.debugAudio=false` leaves them out).
- **Core**: `core/Narration.kt` ports `Narration.swift`: the same choice, `narration.json` with
  the same keys and values, books known at launch, the reader's testament first, the space check
  with the 200 MB margin, offline and space failures, Try again, Remove. Packs are fetched one at a
  time (iOS: two books at a time). Android adds two states: `WaitingForWifi` (Play holds a download
  over 200 MB on mobile data until Wi-Fi, or until the reader allows mobile data in Play's own
  dialog, `showConfirmationDialog`) and a `NoPlay` failure (a copy not installed from Play).
  `ListeningModel` gains `NotDownloaded` and `bookOnDevice` as on iOS. `NarrationTests.kt`: the 20
  iOS tests ported, plus the testament order, waiting for Wi-Fi and the record's shape (23).
- **Interface** (`ui/NarrationViews.kt`): the card at first launch (Done is "ask me later", as a
  swipe down is on iOS), the Narration part of Reading settings with progress, Stop downloading,
  Remove with a confirm, and the Listen button and "Listen from here" offering the card for a book
  not downloaded. The English is the iOS English except where Android differs: "The testament you
  were reading comes first, and it can be played as soon as it arrives" (iOS: "The book ... each
  book"), the Wi-Fi and Google Play lines. The 34 new phrases are in each edition's
  `phrases.json`, translated by an Opus agent, `"reviewed": false`, doubts listed.
- **Size**: the Gradle task `narrationSizes<Edition>` writes `data/narration-sizes.json` (the iOS
  shape) from the edition's `Audio/` and timing files at build time, or copies the committed file
  when the audio is not on the Mac. For Geneva it gives 1.21 GB and 82 hours, as iOS does.
- **What the library adds to the manifest** (merged manifest, checked): the permission
  `FOREGROUND_SERVICE_DATA_SYNC`; Play Core's `AssetPackExtractionService` and
  `ExtractionForegroundService` (type `dataSync`, which unpacks a pack Play delivered into the app's
  storage; the class is really used, checked in the library's bytecode), its
  `SessionStateBroadcastReceiver` (guarded by `INSTALL_PACKAGES`) and `PlayCoreDialogWrapperActivity`;
  WorkManager and Room components (WorkManager runs the extraction); the Play services version
  meta-data. No `INTERNET`, and `ACCESS_NETWORK_STATE` stays removed (WorkManager declares it; the
  app's manifest removes it, and the emulator run had no crash without it).
- **Backup**: only `save/` is backed up, so the packs (1.2 GB in `files/assetpacks`) never go to
  the cloud. `narration.json` does: a reader restoring onto a new phone who had said yes gets the
  download started again at first launch (the same on iOS, whose Application Support is backed up).

### Tried on the tw_phone emulator (Android 37), bundletool local testing, 2026-12-10

bundletool 1.18.3 from the Gradle cache (AGP depends on it; nothing downloaded), run with
`build-apks --local-testing --aapt2=<sdk>/build-tools/37.0.0/aapt2`, then `install-apks`, on a
read-only boot of tw_phone under the emulator lock. The debug bundle was built with
`-Pgeneva.debugAudio=false :app:bundleGenevaDebug`; Gradle's signing step ran out of heap (as it
does for release, which `bundle_release.sh` signs with jarsigner), and bundletool took the packaged
`intermediary-bundle.aab`, which `check_bundle.py` passed.

- Fresh install: 45 MB on the device, no audio, no `assetpacks` folder. The card at first launch:
  "more than 80 hours ... a separate download of 1.21 GB", "Download 1.21 GB", "Not now".
- Not now, then Listen: the card again; `narration.json` said `declined`.
- From John 3, Download: the New Testament (279 MB) came first, about 3 s, and its 27 books went
  into `narration.json`; then the Old (about 26 s). John 3 played from the pack (PLAYING, word
  mark moving). Reading settings: "On this device 1.21 GB", Remove narration.
- Remove: "Remove the narration from this device? This frees 1.21 GB."; after it the packs were
  gone and Settings said "Not downloaded" with "Download narration (1.21 GB)".
- From Genesis 1, Download, then the app force-stopped with the Old Testament about 580 of 929 MB
  in: on relaunch no card, the download carried on by itself (Old Testament first, then New), both
  on the device 24 s later. Genesis 1 played from the pack with the word mark.
- Not seen: progress within a pack. Local testing hands a pack over as one chunk, so the bar went
  from 0 to the whole pack at once (it showed "0 B of 1.21 GB" mid-pack). Real Play sends
  `DOWNLOADING` states with bytes; to check on internal app sharing. Also untried: Wi-Fi waiting and
  mobile data, no connection, a full disk (local testing cannot simulate them, Google's test page
  says), a real Play install, an update over a 1.0 install, and the three sibling editions.

### Before release (Seth, Play Console)

- **Foreground service declaration**: App content, Foreground service permissions: declare
  `dataSync` for the narration download (user-initiated network transfer, a download); Play asks
  for a short video of the reader pressing Download. Without it a build targeting Android 14+ with
  this permission is rejected.
- **Data safety**: Google's Play Asset Delivery terms say the library collects "Device metadata,
  Application version" to serve the right pack, encrypted, not shared, deleted after a fixed
  period, and that the developer decides how to answer the form
  (developer.android.com/guide/playcore/asset-delivery, "Terms of service and data safety", read
  2026-12-09). Whether that changes Geneva's "No data collected" is a legal-gate call (it is Google
  serving its own store, like the app download itself), not decided here.
- Upload a bundle with on-demand packs (each edition's own audio, `bundle_release.sh <edition>`)
  and try it through internal app sharing on a real phone, on Wi-Fi and on mobile data.
- Public wording: the support page line "On Android the narration comes with the app" goes when
  this ships; the rest of the drafts above already cover Android.

## Legal gate, 2026-12-09 (this branch)

Triggers: T1 (the Geneva privacy policy at manugames.com/geneva/privacy says "the Bible text and
the narration are both inside the app"), T2 checked, T7 (listing, support page, What's New and
README lines that say the narration is inside the app or that nothing is downloaded). Not
triggered: T3, T5, T6, T8, T9, T10, T11. T4 in part: a new Apple surface (an ExtensionKit
downloader extension and App Group `group.com.manugames.geneva`), registered only with Seth's yes.

- **T2 PASS.** The app adds no request of its own: `NarrationPacks.swift` calls Apple's
  `AssetPackManager`, and the system downloads the packs from Apple's servers, as it downloads the
  app and its updates. No server, SDK, analytics or account; Manu Games receives nothing about the
  reader. Apple's App privacy details page leaves out data the operating system collects, which the
  developer cannot reach, so the App Privacy label stays "Data Not Collected"
  (https://developer.apple.com/support/app-privacy-on-the-app-store, read 2026-12-09). The
  downloader extension only answers "yes, download" (`shouldDownload` returns true); it reads and
  sends nothing.
- **T1: NOT material, Seth's ruling.** Claude first ruled it material (a stated promise withdrawn;
  borderline). Seth, on a question card in this session (2026-12-09 night): "Approve, not material".
  So the privacy sentence changes with the Last updated date only: no notice, no 30-day clock of its
  own. The new sentence is true both before and after 1.2 (narration "with the app or as a separate
  download"), so it may be posted with item 206's change or on its own. 1.2 is still held by item
  206's Effective date.
- **T7.** (Ledger item 212.) Every changed listing, support, What's New and README line below was
  approved by Seth on 2026-12-09 night (question cards in this session).
  No line may claim the download works on a Mac until it has been seen there.
- **App Review 4.2.3(iii)** (an app must say how big a download is and ask before it starts): the
  card states the size and downloads only on "Download"; nothing starts on its own.
- **Updaters.** 1.1 users lose the narration that came inside the app when they update to 1.2.
  It is free and nothing bought is taken away, so the gate's grandfathering rule is not engaged;
  the card says so and offers the download at once, and the What's New says it too.
- Bible Martin and the other siblings keep the narration inside their apps (the keys and the
  extension are Geneva only), so their policies do not change with this branch.

## Public wording (APPROVED by Seth 2026-12-09 night, nothing published)

Seth's answers on question cards in this session: privacy "Approve, not material"; listing and App
Review notes "Approve both"; support answer and What's New "Approve both"; README "Approve". None is
applied to `docs/store/` or `README.md` on this branch, so a merge before release publishes nothing
early: the release step copies each line into its source file, then the store, the page or
`export_public.py`. They describe the iPhone and iPad
build on this branch; where Android differs, the text says so, so nothing needs changing again
when the Android download lands except where marked.

### Privacy policy (manugames.com/geneva/privacy; NOT material by Seth's ruling: Last updated only)

| Old (published December 9, 2026) | New (approved) |
|---|---|
| It never contacts Manu Games, and the Bible text and the narration are both inside the app. | It never contacts Manu Games. The Bible text is inside the app. The narration comes from the App Store or Google Play, either with the app or as a separate download that the app offers first, stating its size, and that starts only if you choose it. Apple or Google delivers it under its terms, as it delivers the app; Manu Games receives nothing about you from it. |

The rest of the policy stays. "The only things it keeps outside your device" (item 206's wording)
is still true: the narration is not something the app keeps outside the device.

### App Store listing

| Where | Old | New (approved) |
|---|---|---|
| Description, LISTEN | • The whole Bible read aloud, more than 80 hours, stored on your device. | • The whole Bible read aloud, more than 80 hours. Download it once and it plays with no connection. |
| Description, YOURS | • Works with no internet connection. | • Reading needs no internet connection, and neither does listening once the narration is downloaded. |
| Description, end | The download is about 1.3 GB because the full narration is included. | The narration is an optional download of about 1.2 GB. The app asks first and tells you the size, and you can start it later from Reading settings or any listen button. |
| Promotional text | The Bible of the Reformation, complete and offline. ... | Unchanged (the text is complete and offline). |
| App Privacy basis (internal) | the app has no network code at all | the app has no network code of its own; the narration download is made by the system from Apple's servers (Background Assets), which the label does not cover |

### Notes for App Review (replace the matching paragraphs)

> Geneva is a self-contained Bible reader. It needs no account and makes no network requests of
> its own. From version 1.2 the narration is delivered as Apple-hosted asset packs (Background
> Assets), one per book of the Bible, 66 in all, about 1.2 GB.
>
> To hear the narration: on first launch a card offers it and states its size. Press Download;
> the book on the page comes first, then the rest in the background, and the app can be closed
> meanwhile. If the card was dismissed, press play on any chapter or open Reading settings,
> Narration. Then tap the middle of the page to show the controls and press play; a player
> bar appears and playback continues with the screen locked. That is the only use of the audio
> background mode.
>
> The app asks before downloading and states the size; nothing is downloaded unless the reader
> chooses it, and the whole text works without it.

"The app is about 1.3 GB ... Nothing is downloaded after install." is removed.

### Support page (manugames.com/geneva)

| Old | New (approved) |
|---|---|
| Free, with no ads, no account and no internet connection needed. | Free, with no ads and no account, and no internet connection needed to read. |
| **Why is the app more than 1 GB?** The whole narration, more than 80 hours, is inside the app so it works with no connection. | **How do I get the narration?** On iPhone and iPad, the app offers it the first time you open it: more than 80 hours, a download of about 1.2 GB. Choose Download and it comes in the background, a book at a time, while you read; you can close the app and it carries on. If you chose Not now, press any listen button, or open Reading settings, Narration. Once it is downloaded it plays with no connection, and you can remove it in the same place to free the space. On Android the narration comes with the app. |

The last sentence goes when the Android download ships.

### What's New in 1.2 (the narration half; joins the plans and widgets lines)

> The narration is now a separate download, so the app itself is much smaller. The first time you
> open it, it offers the whole narration and tells you the size. If you had it in an earlier
> version, download it once more from the same card; it is free.

1.2 needs iOS 26. iPhones that cannot run it keep 1.1, with the narration inside.

### README (public repo; goes out through `export_public.py`)

| Old | New (approved) |
|---|---|
| The Bibles of the Reformation, read aloud, word by word, with no internet needed. | Unchanged (true once downloaded). |
| Badge "network use: none" | Badge "network code: none" (the apps make no requests of their own; the store delivers the narration). |
| Each one carries its whole Bible and its whole narration inside the app, so it works on a plane, ... | Each one carries its whole Bible inside the app, and its whole narration on the device once you download it, so it works on a plane, ... |
| 🔊 **Reads aloud, fully offline.** The whole Bible is narrated inside the app, with each word marked as it is spoken. | 🔊 **Reads aloud, fully offline.** The whole Bible is narrated, with each word marked as it is spoken; the narration downloads once from the App Store or Google Play and then needs no connection. |
| **No network code at all.** The apps contain no internet requests, so there is nothing to send, even by accident. | **No network code of our own.** The apps make no internet requests; the narration is delivered by the App Store or Google Play, as the app is. There is nothing to send, even by accident. |
| A contribution that adds network use, an account, analytics or ads will not be accepted. | A contribution that adds a network request, an account, analytics or ads will not be accepted. |
| Quick start: "the apps run on iOS 17 and later" | "the apps run on iOS 17 and later (Geneva from 1.2: iOS 26)". |
