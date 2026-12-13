# Casting the Bible to a TV (Android)

Seth, 2026-12-10, for iPhone: AirPlay "in case they want to cast to their tv instead of downloading
the tv app. And do the android equivilent". This is the Android side, branch `claude/android-cast`.

The published Geneva-family policy says the apps contain no third-party SDKs and make no network
requests. Google's Cast SDK (`play-services-cast-framework`) is a Google SDK and casting needs the
network, so the default build carries neither; a Cast prototype sits behind a build flag that is
off (as In-App Review does, ledger 213).

## In every build (no Google SDK, no network)

### Play on another device (the narration's sound)

The player bar's speaker button (in the More menu when the bar is narrow) and the button on the
Show on a TV page open Android's own output switcher for the narration's media session
(`audio/OutputSwitcher.kt`): Android 14 and later through `MediaRouter2.showSystemOutputSwitcher()`,
12 and 13 through System UI's broadcast, 11 through the Settings panel, older phones the Bluetooth
settings (the same order as AndroidX's `SystemOutputSwitcherDialogController`, without the library).
The manifest names those system screens in `<queries>`, which Android 11 and later require.

What the system offers there without the Cast SDK (Android 14 to 16):
- the phone's speaker, wired and USB headphones, Bluetooth speakers and headsets, hearing aids;
  on phones with LE Audio, Android 16's audio sharing to two headsets (Auracast);
- **not** Cast speakers or TVs: Google documents moving a session to a Cast device from the output
  switcher as a Cast SDK feature (Android 13 and later), so an app without the SDK is not offered
  them. The narration's `MediaSession` (Media3) is already what the switcher and the media
  controls drive, so nothing more is needed for the local outputs.

### The read-along on a second screen

`SecondScreen.kt`: when the phone has a display the system offers for presentations, the app shows
the read-along there with Android's `Presentation`: the chapter in large type, its name at the top,
the spoken word marked from the timing files, scrolling with the voice (the TV app's
`ChapterText`, `ui/tv/ReadAlongScreen.kt`). The phone stays the remote: the reader, the player
bar, the notification and a headset drive it; the second screen takes no input. It follows the
chapter being heard, else the reader's place.

Which screens qualify:
- a TV or monitor on a USB-C (DisplayPort alt mode) or HDMI adapter, on phones that put out video
  over USB (Pixel 8 and later on Android 15/16, Samsung, many tablets);
- a wireless display that the system exposes as a presentation display (Miracast on phones that
  still support it);
- **not** Google Cast screen mirroring: it mirrors the phone's screen and adds no second display,
  so the TV shows the phone's own screen. That still works for the read-along: it is what the help
  page tells the reader to do.

Android ties a presentation to the activity that shows it, so the second screen shows while the
app is in front on the phone; "Keep the screen on" (Reading settings) keeps it there. The second
screen's own screen stays on while the narration plays.

### Show on a TV (Reading settings)

A row and page (`ui/ShowOnTv.kt`). The row's value names the second screen while one shows the
read-along ("Showing on HDMI screen"). The page explains the three ways (cable; the system's screen
cast, Quick Settings > Screen Cast, Smart View or Screen mirroring on some phones; the sound alone
through Play on another device), with a "Cast the screen" button to the system's Cast settings
where the phone has them (`android.settings.CAST_SETTINGS`), the output switcher button, and a note
that on Android TV or Google TV the app can be installed on the TV itself. The code cannot tell
whether a Cast device is on the network without the Cast SDK, so the page is always there.

## Behind `-Pgeneva.cast=true` (off): a Google Cast prototype

`src/cast/` replaces `src/nocast/` and adds `src/cast/AndroidManifest.xml` (INTERNET and
ACCESS_NETWORK_STATE, which the main manifest otherwise strips, and the Cast options provider). On
the Show on a TV page it lists the Cast devices found on the network (androidx.mediarouter;
the stock `MediaRouteButton` needs a `FragmentActivity`, which this Compose app does not use).
Choosing one starts a Cast session; the app then serves the chapter's recording from the phone
over the home network (`AudioServer.kt`: GET and HEAD only, a random token in the path, byte
ranges, only the narration's own files) and loads it on Google's Default Media Receiver from where
the phone had got to, pausing the phone. The TV's remote, the phone's Cast notification and the
lock screen control it. Sound only.

Not done in the prototype: the next chapter does not follow on the TV; the phone's player does
not mirror the TV's position; a plan's day plays only its first chapter.

**Text on the TV over Cast** would need a custom Web Receiver, not built:
1. a web page (HTML and JavaScript with Google's Cast Web Receiver SDK) hosted on HTTPS, showing
   the chapter's text and marking the spoken word from the media element's `currentTime` and the
   chapter's timing data (sent by the phone over a custom message namespace, or fetched from the
   host);
2. registering it in the Google Cast SDK Developer Console (Seth's Google account, a one-time
   fee), which gives the receiver app ID the phone asks for, and registering test devices;
3. hosting it (Cloudflare Pages would do), which is a new data flow: Cast devices fetch the page
   from that host, which sees their IP addresses;
4. the same TV layout as the TV app's read-along, in HTML, per edition (fonts, the four languages).

## What shipping the Cast prototype would take

- A policy change (material: a new SDK and a new data flow): drafted sentence sent to the store
  lane (`bibles-store`) for the legal gate, 2026-12-10:

  > If you choose to cast the narration to a TV or speaker that supports Google Cast, the app uses
  > Google's Cast software to find those devices on your home network and to tell the one you pick
  > to play the chapter. The recording goes from your phone to that device over your home network;
  > nothing is sent to us. Google provides the Cast software under its own terms, and what it
  > collects is described in Google's privacy policy. The app has no access to the network unless
  > this version with casting is installed.

  (The last sentence only if a separate build carries it; otherwise drop it and revise "makes no
  network requests".)
- Play's Data safety form for what the Cast SDK itself collects (Google publishes the SDK's data
  disclosure; read it at the time, do not assume).
- Seth's yes, as for In-App Review.
- From the store lane's gate (2026-12-10, ledger item 220): the default build needs no policy
  change. The Cast flag is material once any Android reader exists (before the first Android
  release it would simply be part of the first Android text); the sentence ends "Manu Games
  receives nothing", and the policy's SDK sentence must then name every Google library in the
  build (the narration download library, Cast, and Play's rating card if that is on). Also owed:
  Data safety re-read against Google's Cast SDK disclosure, the Cast SDK developer terms (Seth),
  Google's Cast branding rules, and the local-network permission the newest Android versions
  require for finding devices on the home network. A custom Web Receiver is a hosted page and
  needs its own gate. Store text in every build names no casting, Google Cast, Chromecast,
  Miracast or "show on a TV" until it has been seen on a real TV. Wording:
  docs/store/1.2/ANDROID-POLICY.md, "If Google Cast is ever switched on" (store lane's branch).

## Verified (2026-12-10, phone emulator, Android 17 image)

- A second display (`adb shell settings put global overlay_display_devices 1280x720/213`, which
  the system offers as a presentation display): with the app in front on the phone and John 3
  read aloud, the second screen showed the read-along, the spoken word marked and the text
  following the voice, while the phone kept the reader and the player bar. Launch the app with
  `am start --display 0`: Android 16 and later otherwise start it on the last display used.
- Reading settings showed "Show on a TV · Showing on Overlay #1"; the page's "Cast the screen"
  opened the system's Google Cast screen; "Play on another device" (the player's More menu, and
  the page) opened the system's output switcher for the narration ("John 3 · Geneva Bible, 1599",
  This phone, Connect Device).
- The default build's merged manifest has no INTERNET, no ACCESS_NETWORK_STATE and no Cast
  classes; `-Pgeneva.cast=true` compiles, and its manifest has both permissions and the Cast
  options provider. `tools/check_bundle.py` fails any bundle with INTERNET.
- Not verified: a real TV on a cable, Miracast, a real Cast device (the prototype was compiled,
  not run against one), the output switcher on a real phone, Bluetooth.
