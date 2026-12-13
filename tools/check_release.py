"""Pre-release check: is an edition's bundle fit to ship?

Run by hand before making an App Store archive:
    python3 -I tools/check_release.py                                   the English app (Geneva/Resources)
    python3 -I tools/check_release.py --edition martin                  a sibling (Editions/martin/Bundle)
After the archive is made, check the built app too:
    python3 -I tools/check_release.py --app <Geneva.app>
    python3 -I tools/check_release.py --edition martin --app <Martin.app>
`--audio <dir>` reads the narration from another folder (a worktree has none: point it at the main
checkout's Geneva/Resources/Audio or Editions/<id>/Bundle/Audio).
It only reads. It prints one line per check and exits 1 if any check fails, 0 if all pass.

Geneva/Resources/Audio is gitignored (about 1 GB of narration), so a fresh checkout has the
timing files but no audio. An archive must be made on the Mac that holds the audio, and this
check must pass there first; an archive made anywhere else ships a reader that cannot speak.

Checks (formats are in docs/DATA_FORMAT.md, "Voice pack"):
  - every book in bible-index.json has a timing-<ID>.json, and all of them name one voice;
  - every verse of each book appears once, in order, in that book's timing tracks, with one
    start and end time for every printed word;
  - every track has its audio file in Geneva/Resources/Audio;
  - every audio file is as long as its track says, within LENGTH_TOLERANCE_MS (measured with
    ffprobe, or afinfo when ffprobe is not installed);
  - no file sits in Geneva/Resources/Audio that no timing file lists;
  - Geneva/PrivacyInfo.xcprivacy is there and is a readable property list;
  - the Release build leaves the Geneva marginal notes out (`notes-*.json`). Seth ruled on
    2026-12-07 that the notes stay out of the store build, because their source (the CrossWire
    module) states no licence (legal ledger item 171). The app hides every notes control and
    credit when the files are absent;
  - with `--app <path to Geneva.app>`: the built app holds every book and timing file, not one
    notes file and not one audio file (since 1.2 the narration is a download of asset packs,
    docs/NARRATION_DOWNLOAD.md), the narration size file the first-run card reads, and the
    NarrationDownloader extension the system downloads the packs through;
  - narration-sizes.json lists every book's audio at the size the files in Geneva/Resources/Audio
    have now (rebuild it with tools/build_asset_packs.py whenever the voice changes).
For a sibling edition (`--edition <id>`, docs/SIBLINGS.md) the same checks run on
Editions/<id>/Bundle and its Audio folder, and also:
  - the books, chapters (one track each) and verses are the counts `expect` in
    Editions/<id>/edition.json gives;
  - the bundle holds no notes file at all (no sibling ships study notes);
  - with `--app`: no audio, no notes, the narration size file, a narration downloader extension
    (any extension declaring the Background Assets downloader point), a widget extension, the
    Background Assets keys with the App Group `group.<bundle id>`, and one language (.lproj).
It also reports the size of the bundle folder.
"""

import concurrent.futures
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# The edition being checked; main() points these at a sibling's bundle for --edition.
RES = os.path.join(ROOT, "Geneva", "Resources")
AUDIO = os.path.join(RES, "Audio")
EDITION = None  # None: the English app; else the sibling's edition.json
PRIVACY = os.path.join(ROOT, "Geneva", "PrivacyInfo.xcprivacy")
PROJECT = os.path.join(ROOT, "Geneva.xcodeproj", "project.pbxproj")
HELD_OUT = "notes-*.json"  # kept out of the Release build (legal ledger item 171)

EXPECT_BOOKS = 66
LENGTH_TOLERANCE_MS = 250
SHOW = 8  # how many problems to list under a failed check before "... and N more"
JOBS = 8  # audio files measured at once


class Report:
    def __init__(self):
        self.failed = 0

    def line(self, status, text, problems=()):
        print(f"  {status:<5} {text}")
        for p in problems[:SHOW]:
            print(f"          {p}")
        if len(problems) > SHOW:
            print(f"          ... and {len(problems) - SHOW} more")

    def check(self, name, problems, ok_text):
        """One check: passes with `ok_text` when `problems` is empty, else fails and lists them."""
        if problems:
            self.failed += 1
            self.line("FAIL", f"{name}: {len(problems)} problem{'s' if len(problems) != 1 else ''}", problems)
        else:
            self.line("ok", f"{name}: {ok_text}")


def rel(path):
    """A path as this report names it: inside the repo, from its root."""
    full = os.path.abspath(path)
    return os.path.relpath(full, ROOT) if full.startswith(ROOT + os.sep) else full


def load_json(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def track_label(track, index):
    name = track.get("file") if isinstance(track, dict) else None
    return name if isinstance(name, str) and name else f"track {index + 1}"


def check_timing_files(book_ids):
    """Returns (timings by book id, problems, voices found)."""
    timings, problems, voices = {}, [], {}
    for bid in book_ids:
        name = f"timing-{bid}.json"
        path = os.path.join(RES, name)
        if not os.path.isfile(path):
            problems.append(f"{name} is missing")
            continue
        try:
            doc = load_json(path)
            tracks = doc["tracks"]
            voice = doc["voice"]
            if doc.get("id") != bid:
                problems.append(f"{name} says it is for {doc.get('id')!r}")
            if not isinstance(tracks, list) or not tracks:
                problems.append(f"{name} lists no tracks")
                continue
        except (OSError, ValueError, KeyError, TypeError) as exc:
            problems.append(f"{name} cannot be read: {exc!r}")
            continue
        timings[bid] = doc
        voices.setdefault(voice, []).append(bid)
    if len(voices) > 1:
        ranked = sorted(voices.items(), key=lambda kv: -len(kv[1]))
        problems.append("more than one voice: " + "; ".join(
            f"{v!r} in {len(ids)} books" + (f" ({', '.join(ids[:6])}{', ...' if len(ids) > 6 else ''})" if i else "")
            for i, (v, ids) in enumerate(ranked)))
    known = {f"timing-{bid}.json" for bid in book_ids}
    for f in sorted(os.listdir(RES)):
        if re.fullmatch(r"timing-.*\.json", f) and f not in known:
            problems.append(f"{f} is for no book in bible-index.json")
    return timings, problems, voices


def check_verses(book_ids, timings):
    """Each book's tracks against its text: the same verses in the same order, and one pair of
    times for every word. One line per book that differs."""
    problems, n_verses = [], 0
    for bid in book_ids:
        if bid not in timings:
            continue
        try:
            text = load_json(os.path.join(RES, f"bible-{bid}.json"))
            want = [(ch["n"], v["n"], len(v["o"].split(" "))) for ch in text["chapters"] for v in ch["verses"]]
        except (OSError, ValueError, KeyError, TypeError) as exc:
            problems.append(f"bible-{bid}.json cannot be read: {exc!r}")
            continue
        try:
            got = [(v[0], v[1], len(v[3]), track_label(t, i))
                   for i, t in enumerate(timings[bid]["tracks"]) for v in t["verses"]]
        except (KeyError, TypeError, IndexError) as exc:
            problems.append(f"timing-{bid}.json has a malformed track: {exc!r}")
            continue
        n_verses += len(got)
        # Verse counts per chapter first: the plainest way to say what is wrong.
        want_counts, got_counts = {}, {}
        for c, _v, _w in want:
            want_counts[c] = want_counts.get(c, 0) + 1
        for c, _v, _w, _t in got:
            got_counts[c] = got_counts.get(c, 0) + 1
        bad = [c for c in sorted(set(want_counts) | set(got_counts), key=str) if want_counts.get(c) != got_counts.get(c)]
        if bad:
            c = bad[0]
            more = f" (and {len(bad) - 1} more chapters)" if len(bad) > 1 else ""
            problems.append(f"{bid} {c}: the text has {want_counts.get(c, 0)} verses, the timing has {got_counts.get(c, 0)}{more}")
            continue
        for (wc, wv, words), (gc, gv, times, track) in zip(want, got):
            if (wc, wv) != (gc, gv):
                problems.append(f"{bid} {track}: expected verse {wc}:{wv}, found {gc}:{gv}")
                break
            if times != 2 * words:
                problems.append(f"{bid} {wc}:{wv} ({track}): {words} words printed, {times / 2:g} timed")
                break
    return problems, n_verses


def probe_command():
    """The tool that measures an audio file, as (name, path), or None."""
    for name in ("ffprobe", "afinfo"):
        path = shutil.which(name) or next(
            (p for p in (f"/opt/homebrew/bin/{name}", f"/usr/local/bin/{name}", f"/usr/bin/{name}") if os.path.isfile(p)), None)
        if path:
            return name, path
    return None


def audio_ms(tool, path):
    """Length of an audio file in milliseconds; raises ValueError when it cannot be measured."""
    name, exe = tool
    if name == "ffprobe":
        cmd = [exe, "-v", "error", "-show_entries", "format=duration", "-of", "default=noprint_wrappers=1:nokey=1", path]
    else:
        cmd = [exe, path]
    try:
        done = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise ValueError(f"{name} did not run: {exc!r}")
    out = done.stdout.strip()
    if name == "afinfo":
        m = re.search(r"estimated duration:\s*([0-9.]+)", out)
        out = m.group(1) if m else ""
    try:
        if done.returncode != 0:
            raise ValueError
        return float(out) * 1000
    except ValueError:
        raise ValueError(f"{name} could not measure it: {(done.stderr.strip() or out or 'no output')[:120]}")


def check_audio(book_ids, timings):
    """Returns (missing, wrong length, unlisted, summary numbers)."""
    listed = {}  # audio file name -> track ms
    missing, repeated = [], []
    for bid in book_ids:
        for i, t in enumerate(timings.get(bid, {}).get("tracks", [])):
            if not isinstance(t, dict) or not isinstance(t.get("file"), str) or not isinstance(t.get("ms"), (int, float)):
                missing.append(f"timing-{bid}.json track {i + 1} has no file name or no length")
                continue
            name = t["file"] + ".m4a"
            if name in listed:
                repeated.append(f"{name} is listed twice")
            listed[name] = t["ms"]
    present = []
    for name in sorted(listed):
        path = os.path.join(AUDIO, name)
        if not os.path.isfile(path):
            missing.append(f"{name} is not in {rel(AUDIO)}")
        elif os.path.getsize(path) == 0:
            missing.append(f"{name} is empty")
        else:
            present.append(name)

    lengths = []
    tool = probe_command()
    if tool is None:
        lengths.append("neither ffprobe nor afinfo was found, so no audio length could be checked")
    else:
        def measure(name):
            try:
                return name, audio_ms(tool, os.path.join(AUDIO, name)), None
            except ValueError as exc:
                return name, None, str(exc)

        with concurrent.futures.ThreadPoolExecutor(max_workers=JOBS) as pool:
            for name, ms, error in pool.map(measure, present):
                if error:
                    lengths.append(f"{name}: {error}")
                elif abs(ms - listed[name]) > LENGTH_TOLERANCE_MS:
                    lengths.append(f"{name}: the file is {ms:.0f} ms long, its track says {listed[name]} ms "
                                   f"({ms - listed[name]:+.0f} ms)")

    unlisted = []
    if os.path.isdir(AUDIO):
        for name in sorted(os.listdir(AUDIO)):
            if not name.startswith(".") and name not in listed:
                unlisted.append(f"{name} is in {rel(AUDIO)} but no timing file lists it")
    return missing + repeated, lengths, unlisted, (len(listed), len(present), tool[0] if tool else None)


def check_privacy():
    if not os.path.isfile(PRIVACY):
        return ["Geneva/PrivacyInfo.xcprivacy is missing"]
    try:
        with open(PRIVACY, "rb") as fh:
            doc = plistlib.load(fh)
    except Exception as exc:  # plistlib raises several unrelated types on bad input
        return [f"Geneva/PrivacyInfo.xcprivacy is not a readable property list: {exc!r}"]
    return [] if isinstance(doc, dict) else ["Geneva/PrivacyInfo.xcprivacy is not a dictionary"]


def check_notes_held_out():
    """The Release configuration of every app target must leave the notes files out.

    The Geneva target names them (`EXCLUDED_SOURCE_FILE_NAMES = "notes-*.json"`). A sibling
    edition's target (docs/SIBLINGS.md) may instead leave out the whole of Geneva/Resources,
    which holds the notes, as tools/edition_target.py writes it.
    """
    try:
        with open(PROJECT, encoding="utf-8") as fh:
            project = fh.read()
    except OSError as exc:
        return [f"Geneva.xcodeproj/project.pbxproj cannot be read: {exc!r}"]
    # One configuration's settings each: the match may not run on into a second buildSettings.
    blocks = re.finditer(r"buildSettings = \{((?:(?!buildSettings = \{).)*?)\};\s*name = Release;", project, re.S)
    release = [m.group(1) for m in blocks if re.search(r"(?<![A-Z_])PRODUCT_BUNDLE_IDENTIFIER = ", m.group(1))]
    if not release:
        return ["no Release configuration of the app target found in the project file"]
    wanted = f'EXCLUDED_SOURCE_FILE_NAMES = "{HELD_OUT}";'
    whole = '"$(SRCROOT)/Geneva/Resources/*",'
    # The read-along targets (tvOS, visionOS) leave out the whole Geneva folder, Resources included.
    folder = '"$(SRCROOT)/Geneva/*",'
    problems = []
    found_geneva = False

    def holds_out(block):
        # One name (`= "notes-*.json";`) or a list of names (`= ( "notes-*.json", "*.m4a", );`).
        m = re.search(r"EXCLUDED_SOURCE_FILE_NAMES = (\([^)]*\)|[^;]+);", block)
        return bool(m) and f'"{HELD_OUT}"' in m.group(1)

    for block in release:
        # A whole setting name only: DERIVE_MACCATALYST_PRODUCT_BUNDLE_IDENTIFIER = NO is not a bundle id.
        bundle = re.search(r"(?<![A-Z_])PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);", block).group(1).strip('"')
        if bundle.count(".") > 2:
            # An extension inside an app (com.manugames.<app>.widgets, ….NarrationDownloader). It
            # is built into the app's PlugIns or Extensions, so `--app` walks it with the app.
            continue
        if bundle == "com.manugames.geneva":
            found_geneva = True
            if not holds_out(block) and folder not in block:
                problems.append(f"the Release configuration of {bundle} lacks {wanted}")
        elif not holds_out(block) and whole not in block and folder not in block:
            problems.append(f"the Release configuration of {bundle} leaves neither {HELD_OUT} nor Geneva/Resources out")
    if not found_geneva:
        problems.append("no Release configuration of com.manugames.geneva found in the project file")
    return problems


def extension_points(app):
    """{extension bundle name: its extension point} for the extensions inside a built app."""
    found = {}
    for folder in ("PlugIns", "Extensions"):
        base = os.path.join(app, folder)
        if not os.path.isdir(base):
            continue
        for name in sorted(os.listdir(base)):
            info_path = os.path.join(base, name, "Info.plist")
            if not name.endswith(".appex") or not os.path.isfile(info_path):
                continue
            with open(info_path, "rb") as fh:
                info = plistlib.load(fh)
            point = ((info.get("NSExtension") or {}).get("NSExtensionPointIdentifier")
                     or (info.get("EXAppExtensionAttributes") or {}).get("EXExtensionPointIdentifier"))
            found[f"{folder}/{name}"] = point
    return found


def check_built_app(app, book_ids, n_tracks):
    """What is inside a built app: everything the reader needs, no notes file and no audio, and
    what the narration download and the widgets need."""
    if not os.path.isfile(os.path.join(app, "Info.plist")):
        return [f"{app} is not an app bundle (no Info.plist)"]
    names = []
    for _base, _dirs, files in os.walk(app):
        names += files
    problems = [f"{n} is in the built app; the notes must stay out of the store build"
                for n in sorted(names) if re.fullmatch(r"notes-[0-9A-Z]{3}\.json", n)]
    have = set(names)
    for kind in ("bible", "timing"):
        missing = [b for b in book_ids if f"{kind}-{b}.json" not in have]
        if missing:
            problems.append(f"{len(missing)} {kind}-<ID>.json files are missing from the built app (first: {missing[0]})")
    for single in ("bible-index.json", "ATTRIBUTION.txt", "PrivacyInfo.xcprivacy"):
        if single not in have:
            problems.append(f"{single} is missing from the built app")
    audio = sum(1 for n in names if n.endswith(".m4a"))
    if audio:
        problems.append(f"{audio:,} audio files in the built app; the narration ships as asset packs")
    if "narration-sizes.json" not in have:
        problems.append("narration-sizes.json is missing from the built app (the first-run card states the size from it)")
    points = extension_points(app)
    downloaders = [n for n, p in points.items() if p == "com.apple.background-asset-downloader-extension"]
    if not any(n.startswith("Extensions/") for n in downloaders):
        problems.append("no narration downloader extension in the built app's Extensions folder "
                        "(an .appex declaring com.apple.background-asset-downloader-extension)")
    with open(os.path.join(app, "Info.plist"), "rb") as fh:
        info = plistlib.load(fh)
    for key in ("BAHasManagedAssetPacks", "BAUsesAppleHosting"):
        if info.get(key) is not True:
            problems.append(f"Info.plist {key} is not YES")
    bundle = info.get("CFBundleIdentifier", "")
    if info.get("BAAppGroupID") != f"group.{bundle}":
        problems.append(f"Info.plist BAAppGroupID is {info.get('BAAppGroupID')!r}, expected 'group.{bundle}'")
    if EDITION is not None:
        if not any(p == "com.apple.widgetkit-extension" and n.startswith("PlugIns/") for n, p in points.items()):
            problems.append("no widget extension in the built app's PlugIns folder")
        languages = sorted(n for n in os.listdir(app) if n.endswith(".lproj") and n != "Base.lproj")
        if len(languages) != 1:
            problems.append(f"the app should carry one language, it has {len(languages)}: {', '.join(languages) or 'none'}")
        for name, point in points.items():
            if point == "com.apple.widgetkit-extension":
                if not os.path.isfile(os.path.join(app, name, "widget-samples.json")):
                    problems.append(f"{name} lacks widget-samples.json (its first-launch and gallery snapshots)")
    return problems


def check_counts(book_ids, timings):
    """A sibling's books, tracks (one a chapter) and verses against `expect` in its edition.json."""
    expect = (EDITION or {}).get("expect") or {}
    if not expect:
        return ["edition.json has no \"expect\" counts"]
    tracks = sum(len(t.get("tracks", [])) for t in timings.values())
    verses = sum(len(tr.get("verses", [])) for t in timings.values() for tr in t.get("tracks", []))
    problems = []
    for what, got in (("books", len(book_ids)), ("chapters", tracks), ("verses", verses)):
        if expect.get(what) != got:
            problems.append(f"{what}: edition.json expects {expect.get(what)}, the bundle has {got}"
                            + (" (a track for each chapter)" if what == "chapters" else ""))
    return problems


def check_no_notes():
    """No sibling ships study notes, in any build."""
    return [f"{rel(os.path.join(RES, n))} is in the bundle; no sibling ships study notes"
            for n in sorted(os.listdir(RES)) if re.fullmatch(r"notes-.*\.json", n)]


def check_sizes(book_ids):
    """narration-sizes.json against the audio files it describes."""
    path = os.path.join(RES, "narration-sizes.json")
    if not os.path.isfile(path):
        return [f"{rel(path)} is missing; run tools/build_asset_packs.py"]
    sizes = load_json(path).get("books", {})
    problems = []
    for book in book_ids:
        timing = load_json(os.path.join(RES, f"timing-{book}.json"))
        actual = sum(os.path.getsize(os.path.join(AUDIO, f"{t['file']}.m4a")) for t in timing["tracks"]
                     if os.path.isfile(os.path.join(AUDIO, f"{t['file']}.m4a")))
        if sizes.get(book) != actual:
            problems.append(f"{book}: narration-sizes.json says {sizes.get(book)}, the files are {actual}")
    return problems


def folder_size(path):
    """(bytes, files) under a folder, not following links."""
    total = files = 0
    for base, _dirs, names in os.walk(path):
        for name in names:
            full = os.path.join(base, name)
            if not os.path.islink(full):
                total += os.path.getsize(full)
                files += 1
    return total, files


def megabytes(n):
    return f"{n / 1e6:,.1f} MB"


def option(name):
    """The value given after `name` on the command line, or None."""
    args = sys.argv[1:]
    if name not in args:
        return None
    at = args.index(name)
    return args[at + 1] if at + 1 < len(args) else ""


def main():
    global RES, AUDIO, EDITION
    edition = option("--edition")
    if edition:
        path = os.path.join(ROOT, "Editions", edition, "edition.json")
        if not os.path.isfile(path):
            print(f"no such edition: {rel(path)}")
            return 1
        EDITION = load_json(path)
        RES = os.path.join(ROOT, "Editions", edition, "Bundle")
        AUDIO = os.path.join(RES, "Audio")
    if option("--audio"):
        AUDIO = os.path.abspath(option("--audio"))
    name = EDITION["ios"]["displayName"] if EDITION else "Geneva"
    print(f"{name} release check (reads only): {rel(RES)}, audio from {rel(AUDIO)}")
    report = Report()

    try:
        book_ids = [b["id"] for b in load_json(os.path.join(RES, "bible-index.json"))["books"]]
    except (OSError, ValueError, KeyError, TypeError) as exc:
        report.check("book index", [f"{rel(RES)}/bible-index.json cannot be read: {exc!r}"], "")
        print("RESULT: NOT SHIPPABLE (nothing else could be checked)")
        return 1
    report.check("book index", [] if len(book_ids) == EXPECT_BOOKS else [f"{len(book_ids)} books, expected {EXPECT_BOOKS}"],
                 f"{len(book_ids)} books")

    timings, problems, voices = check_timing_files(book_ids)
    voice = next(iter(voices)) if len(voices) == 1 else None
    report.check("timing files", problems, f"{len(timings)} of {len(book_ids)}, all voice {voice!r}")

    problems, n_verses = check_verses(book_ids, timings)
    report.check("verses in timing", problems, f"{n_verses:,} verses match the text, each word timed")
    if EDITION is not None:
        report.check("edition counts", check_counts(book_ids, timings),
                     "books, chapters and verses as edition.json expects")

    missing, lengths, unlisted, (n_listed, n_present, tool) = check_audio(book_ids, timings)
    report.check("audio files", missing, f"all {n_listed:,} tracks have their file")
    report.check("audio lengths", lengths,
                 f"{n_present:,} files within {LENGTH_TOLERANCE_MS} ms of their track ({tool})")
    if lengths and n_present:
        report.line("", f"({n_present:,} files measured with {tool}; tolerance {LENGTH_TOLERANCE_MS} ms)")
    report.check("unlisted audio", unlisted, "none")
    report.check("narration sizes", check_sizes(book_ids), "narration-sizes.json matches the audio")

    report.check("privacy manifest", check_privacy(), "Geneva/PrivacyInfo.xcprivacy is there")
    report.check("notes held out", check_notes_held_out(), f"the Release build excludes {HELD_OUT}")
    if EDITION is not None:
        report.check("no notes", check_no_notes(), "the bundle has no notes file")

    if "--app" in sys.argv[1:]:
        app = option("--app")
        report.check("built app", check_built_app(app, book_ids, n_listed),
                     f"{os.path.basename(app.rstrip('/'))} has every book and timing file, the downloader extension, "
                     + ("the widgets, one language, " if EDITION is not None else "")
                     + "and no notes or audio file")

    total, files = folder_size(RES)
    audio_total, audio_files = folder_size(AUDIO) if os.path.isdir(AUDIO) else (0, 0)
    report.line("size", f"{rel(RES)} is {megabytes(total)} in {files:,} files "
                        f"(audio {megabytes(audio_total)} in {audio_files:,} files)")

    if report.failed:
        print(f"RESULT: NOT SHIPPABLE ({report.failed} check{'s' if report.failed != 1 else ''} failed)")
        return 1
    print("RESULT: ok to archive on this Mac")
    return 0


if __name__ == "__main__":
    sys.exit(main())
