#!/usr/bin/env python3
"""Proves that every check in check_bundle.py fails on broken input, using a real bundle.

  python3 tools/check_bundle_selftest.py app/build/outputs/bundle/martinRelease/app-martin-release.aab [--edition martin]

Makes a light copy of the bundle in a temporary folder (every file as it is, except that each
recording is replaced by zeros of the same length, so the copy is small and quick to write), checks
that the copy passes, then breaks it one way at a time and checks that check_bundle.py reports
exactly that. Exits 1 if the copy does not pass or any break goes unreported. Reads the bundle
only; writes nothing outside the temporary folder.
"""
import json, os, re, subprocess, sys, tempfile, zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHECK = os.path.join(HERE, 'check_bundle.py')
OTHER_ID = {'geneva': 'com.manugames.martin'}


def recording(name):
    return re.search(r'assets/audio/[A-Z0-9]{3}-\d{3}\.m4a$', name) is not None


def write(source, dest, drop=(), replace=None, add=None, resize=None):
    """Copies `source` to `dest` with recordings zeroed; `drop` leaves names out, `replace` maps a name
    to new bytes, `add` adds entries, `resize` maps a recording to a new length."""
    replace, add, resize = replace or {}, add or {}, resize or {}
    with zipfile.ZipFile(source) as zin, zipfile.ZipFile(dest, 'w', zipfile.ZIP_DEFLATED, compresslevel=1) as zout:
        for info in zin.infolist():
            name = info.filename
            if name in drop:
                continue
            if name in replace:
                data = replace[name]
            elif recording(name):
                data = bytes(resize.get(name, info.file_size))
            else:
                data = zin.read(name)
            zout.writestr(name, data)
        for name, data in add.items():
            zout.writestr(name, data)


def run(path, edition):
    out = subprocess.run([sys.executable, CHECK, path, '--edition', edition], capture_output=True, text=True)
    return out.returncode, out.stdout


def main() -> int:
    argv = sys.argv[1:]
    edition = None
    if '--edition' in argv:
        i = argv.index('--edition')
        edition = argv[i + 1]
        del argv[i:i + 2]
    if not argv:
        print(__doc__)
        return 64
    source = argv[0]
    if edition is None:
        m = re.search(r'app-([a-z]+)-', os.path.basename(source))
        edition = m.group(1) if m else None
    with zipfile.ZipFile(source) as z:
        names = z.namelist()
        read = {n: z.read(n) for n in names if n.endswith(('bible-index.json', 'shortcuts.xml', 'AndroidManifest.xml'))}
    def first(pattern):
        return next(n for n in names if re.search(pattern, n))
    book = first(r'assets/data/bible-[A-Z0-9]{3}\.json$')
    timing = first(r'assets/data/timing-[A-Z0-9]{3}\.json$')
    audio = first(r'assets/audio/GEN-001\.m4a$')
    index = first(r'assets/data/bible-index\.json$')
    shortcuts = first(r'res/xml/shortcuts\.xml$')
    banner = first(r'res/drawable[^/]*/tv_banner\.png$')
    widget = first(r'res/xml/today_widget_info\.xml$')
    ot_manifest = first(r'^narration_ot/manifest/AndroidManifest\.xml$')
    base_manifest = 'base/manifest/AndroidManifest.xml'
    sizes = first(r'assets/data/narration-sizes\.json$')
    other_index = json.loads(read[index])
    other_index['edition'] = 'Some Other Bible 1600'
    app_id = {'geneva': 'com.manugames.geneva', 'reinavalera': 'com.manugames.reinavalera',
              'diodati': 'com.manugames.diodati', 'martin': 'com.manugames.martin'}[edition]
    other_id = OTHER_ID.get(edition, 'com.manugames.geneva')
    # A different application id of the same length keeps the compiled XML's string lengths whole.
    wrong_id = (other_id + 'x' * len(app_id))[:len(app_id)] if len(other_id) < len(app_id) else other_id[:len(app_id)]
    cases = [
        ('a book is missing', dict(drop={book}), 'book file(s), expected'),
        ('a timing file is missing', dict(drop={timing}), 'timing file(s), expected'),
        ('a recording is missing', dict(drop={audio}), 'chapter recordings, expected'),
        ('another edition\'s Bible', dict(replace={index: json.dumps(other_index).encode()}), 'not this edition'),
        ('the shortcuts open another app', dict(replace={shortcuts: read[shortcuts].replace(app_id.encode(), wrong_id.encode())}), 'shortcut'),
        ('no TV banner', dict(drop={banner}), 'TV banner'),
        ('no widget', dict(drop={widget}), 'widget'),
        ('no TV launcher entry', dict(replace={base_manifest: read[base_manifest].replace(b'LEANBACK_LAUNCHER', b'LEANBACK_LAUNCHEX')}), 'LEANBACK_LAUNCHER'),
        ('another edition\'s narration', dict(resize={audio: 1234}), 'not the sizes narration-sizes.json states'),
        ('no narration sizes', dict(drop={sizes}), 'narration-sizes.json is missing'),
        ('an install-time pack', dict(replace={ot_manifest: read[ot_manifest].replace(b'on-demand', b'install-time')}), 'not an on-demand pack'),
        ('no curated verses', dict(drop={first(r'assets/data/scripture-verses\.json$')}), 'scripture-verses.json is missing'),
        ('a notes file', dict(add={'base/assets/data/notes-GEN.json': b'{}'}), 'notes file'),
        ('internet permission', dict(replace={base_manifest: read[base_manifest] + b'android.permission.INTERNET'}), 'INTERNET'),
    ]
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        light = os.path.join(tmp, f'app-{edition}-light.aab')
        write(source, light)
        code, out = run(light, edition)
        print(f'unbroken copy: {"passes" if code == 0 else "FAILS"}')
        if code != 0:
            print(out)
            return 1
        for title, change, expect in cases:
            broken = os.path.join(tmp, f'app-{edition}-broken.aab')
            write(source, broken, **change)
            code, out = run(broken, edition)
            caught = code == 1 and expect in out
            failures += not caught
            line = next((l for l in out.splitlines() if l.startswith('PROBLEM') and expect in l), out.strip().splitlines()[-1])
            print(f'{"caught" if caught else "MISSED"}: {title}: {line}')
            os.remove(broken)
    print('every check fails on broken input' if not failures else f'{failures} check(s) did not fail')
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
