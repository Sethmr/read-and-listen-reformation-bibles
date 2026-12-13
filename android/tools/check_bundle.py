#!/usr/bin/env python3
"""Checks a built bundle (.aab) or debug package (.apk) of any of the four editions before it goes anywhere.

  python3 tools/check_bundle.py app/build/outputs/bundle/martinRelease/app-martin-release.aab [--edition martin] [--signed]

The edition is taken from --edition, else from the file name (app-<edition>-...). Every count is
the edition's own, read from the data the build took (Geneva/Resources for the English app,
Editions/<id>/Bundle for a sibling), so nothing here is hard-coded to the English Bible.

Fails if:
  - the package holds any marginal-notes file (legal ledger item 171: the notes stay out of every
    store build);
  - a book, a timing file or the index is missing, or the index is not this edition's (the build
    took another edition's data);
  - (bundles) the number of chapter recordings is not the number of tracks the edition's timing
    files name; a recording is inside the app itself; a narration pack is not on-demand (an
    install-time pack would put 1.2 GB back into every install); data/narration-sizes.json is
    missing, or the recordings in the packs are not the sizes it states book by book (the packs
    hold another edition's narration: tools/link_audio.sh was run for a different edition);
  - the launcher shortcuts name another application id than this edition's (they would open
    another app, or nothing);
  - the Home Screen widget, the Android TV banner or the TV launcher entry is missing;
  - the scripture notifications' curated verses (data/scripture-verses.json) are missing;
  - the manifest asks for internet access, network state or the advertising ID;
  - with --signed, the bundle is not signed.

A debug .apk carries only a few recordings and no packs, so the audio checks run on bundles only.
`tools/check_bundle_selftest.py` proves each check fails on broken input.
"""
import json, os, re, subprocess, sys, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
EDITIONS = {
    'geneva': 'com.manugames.geneva',
    'reinavalera': 'com.manugames.reinavalera',
    'diodati': 'com.manugames.diodati',
    'martin': 'com.manugames.martin',
}


def data_dir(edition):
    return os.path.join(ROOT, 'Geneva', 'Resources') if edition == 'geneva' else os.path.join(ROOT, 'Editions', edition, 'Bundle')


def expected(edition):
    """What the edition's own data says the package must hold."""
    folder = data_dir(edition)
    with open(os.path.join(folder, 'bible-index.json'), encoding='utf-8') as fh:
        index = json.load(fh)
    books = [b['id'] for b in index['books']]
    tracks = {}
    for book in books:
        path = os.path.join(folder, f'timing-{book}.json')
        if os.path.isfile(path):
            with open(path, encoding='utf-8') as fh:
                tracks[book] = [t['file'] for t in json.load(fh)['tracks']]
    return {'edition': index['edition'], 'books': books, 'tracks': tracks}


def edition_of(path):
    m = re.search(r'app-([a-z]+)-', os.path.basename(path))
    return m.group(1) if m else None


def main() -> int:
    argv = sys.argv[1:]
    edition = None
    if '--edition' in argv:
        i = argv.index('--edition')
        edition = argv[i + 1]
        del argv[i:i + 2]
    args = [a for a in argv if not a.startswith('--')]
    if not args:
        print(__doc__)
        return 64
    path = args[0]
    edition = edition or edition_of(path)
    if edition not in EDITIONS:
        print(f'Which edition is {path}? Give --edition, one of {", ".join(EDITIONS)}.')
        return 64
    app_id = EDITIONS[edition]
    want = expected(edition)
    bundle = path.endswith('.aab')
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        sizes = {i.filename: i.file_size for i in z.infolist()}
        manifest_names = [n for n in names if n.endswith('AndroidManifest.xml')]
        manifests = b''.join(z.read(n) for n in manifest_names)
        base_manifest = next((z.read(n) for n in manifest_names if n in ('base/manifest/AndroidManifest.xml', 'AndroidManifest.xml')), b'')

        def read(suffix):
            found = [n for n in names if n.endswith(suffix)]
            return z.read(found[0]) if found else None

        index_raw = read('assets/data/bible-index.json')
        sizes_raw = read('assets/data/narration-sizes.json')
        shortcuts = read('res/xml/shortcuts.xml')
        pack_manifests = {pack: z.read(m[0]) if (m := [n for n in manifest_names if n.startswith(pack + '/')]) else None
                          for pack in ('narration_ot', 'narration_nt')}
    problems = []
    notes = [n for n in names if re.search(r'notes-[A-Z0-9]+\.json$', n)]
    if notes:
        problems.append(f'{len(notes)} notes file(s) in the package, e.g. {notes[0]}')
    books = [n for n in names if re.search(r'assets/data/bible-[A-Z0-9]{3}\.json$', n)]
    timing = [n for n in names if re.search(r'assets/data/timing-[A-Z0-9]{3}\.json$', n)]
    audio = [n for n in names if re.search(r'assets/audio/[A-Z0-9]{3}-\d{3}\.m4a$', n)]
    n_books, n_timed = len(want['books']), len(want['tracks'])
    n_tracks = sum(len(t) for t in want['tracks'].values())
    for label, found, count in (('book', books, n_books), ('timing', timing, n_timed)):
        if len(found) != count:
            problems.append(f'{len(found)} {label} file(s), expected {count} ({edition})')
    if index_raw is None:
        problems.append('assets/data/bible-index.json is missing')
    else:
        packaged = json.loads(index_raw).get('edition')
        if packaged != want['edition']:
            problems.append(f'the bundled Bible is {packaged!r}, not this edition\'s {want["edition"]!r}')
    if bundle:
        if len(audio) != n_tracks:
            problems.append(f'{len(audio)} chapter recordings, expected {n_tracks} ({edition})')
        for pack, raw in pack_manifests.items():
            if raw is None:
                problems.append(f'no {pack} asset pack')
            elif b'on-demand' not in raw or b'install-time' in raw:
                problems.append(f'{pack} is not an on-demand pack')
        in_base = [n for n in audio if n.startswith('base/')]
        if in_base:
            problems.append(f'{len(in_base)} recording(s) inside the app itself, e.g. {in_base[0]}')
        if sizes_raw is None:
            problems.append('assets/data/narration-sizes.json is missing (the card could not state the size)')
        else:
            stated = json.loads(sizes_raw).get('books', {})
            packed = {}
            for n in audio:
                book = os.path.basename(n).split('-')[0]
                packed[book] = packed.get(book, 0) + sizes[n]
            differ = sorted(b for b in set(stated) | set(packed) if stated.get(b) != packed.get(b))
            if differ:
                problems.append(f'the recordings in the packs are not the sizes narration-sizes.json states for {len(differ)} book(s), '
                                f'e.g. {differ[0]}: the packs may hold another edition\'s narration (run tools/link_audio.sh {edition})')
    if shortcuts is None:
        problems.append('res/xml/shortcuts.xml is missing (the launcher shortcuts)')
    else:
        for link in ('listen', 'today'):
            if f'{app_id}://{link}'.encode() not in shortcuts:
                problems.append(f'the "{link}" shortcut does not open {app_id}://{link}')
        # The target class is the shared code's (com.manugames.geneva.MainActivity) in every
        # edition, so only the links and the package are compared.
        others = [a for a in EDITIONS.values() if a != app_id and f'{a}://'.encode() in shortcuts]
        if others:
            problems.append(f'the launcher shortcuts open {others[0]}://, another edition\'s app')
    if not any(n.endswith('res/xml/today_widget_info.xml') for n in names):
        problems.append('the Home Screen widget (res/xml/today_widget_info.xml) is missing')
    if not any(re.search(r'res/drawable[^/]*/tv_banner\.png$', n) for n in names):
        problems.append('the Android TV banner (res/drawable-xhdpi/tv_banner.png) is missing')
    if b'android.intent.category.LEANBACK_LAUNCHER' not in base_manifest and \
            'android.intent.category.LEANBACK_LAUNCHER'.encode('utf-16-le') not in base_manifest:
        problems.append('no Android TV launcher entry (LEANBACK_LAUNCHER) in the manifest')
    if not any(n.endswith('assets/data/scripture-verses.json') for n in names):
        problems.append('assets/data/scripture-verses.json is missing (scripture notifications would fall back to any verse)')
    for credit in ('assets/data/ATTRIBUTION.txt', 'assets/data/LICENSES.txt'):
        if not any(n.endswith(credit) for n in names):
            problems.append(f'{credit} is missing')
    # The manifest is binary (protobuf in a bundle, binary XML in an apk); permission names are
    # stored as plain or UTF-16 strings either way.
    for permission in ('android.permission.INTERNET', 'com.google.android.gms.permission.AD_ID',
                       'android.permission.ACCESS_NETWORK_STATE'):
        if permission.encode() in manifests or permission.encode('utf-16-le') in manifests:
            problems.append(f'the manifest asks for {permission}')
    if '--signed' in sys.argv:
        check = subprocess.run(['jarsigner', '-verify', path], capture_output=True, text=True)
        if 'jar verified' not in check.stdout:
            problems.append('the bundle is not signed')
    packs = {}
    for n in audio:
        packs.setdefault(n.split('/')[0], 0)
        packs[n.split('/')[0]] += sizes[n]
    total = sum(sizes.values())
    print(f'{path} ({edition}, {app_id}): {len(names)} files, {total / 1e6:.0f} MB unpacked; {len(books)} books, {len(timing)} timing, '
          f'{len(audio)} recordings ' + ', '.join(f'{k} {v / 1e6:.0f} MB' for k, v in sorted(packs.items())))
    for p in problems:
        print('PROBLEM:', p)
    print('ok' if not problems else f'{len(problems)} problem(s)')
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
