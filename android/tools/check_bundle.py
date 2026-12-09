#!/usr/bin/env python3
"""Checks a built Geneva bundle (.aab) or debug package (.apk) before it goes anywhere.

  python3 tools/check_bundle.py app/build/outputs/bundle/genevaRelease/app-geneva-release.aab [--signed]

Fails if the package holds any marginal-notes file (legal ledger item 171: the notes stay out of
every store build), if a book, a timing file or a chapter recording is missing, or if the manifest
asks for internet access or the advertising ID. A debug .apk carries only a few recordings, so the
audio count is checked on bundles only.
"""
import re, subprocess, sys, zipfile

def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    if not args:
        print(__doc__)
        return 64
    path = args[0]
    bundle = path.endswith('.aab')
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        sizes = {i.filename: i.file_size for i in z.infolist()}
        manifest_names = [n for n in names if n.endswith('AndroidManifest.xml')]
        manifests = b''.join(z.read(n) for n in manifest_names)
    problems = []
    notes = [n for n in names if re.search(r'notes-[A-Z0-9]+\.json$', n)]
    if notes:
        problems.append(f'{len(notes)} notes file(s) in the package, e.g. {notes[0]}')
    books = [n for n in names if re.search(r'assets/data/bible-[A-Z0-9]{3}\.json$', n)]
    timing = [n for n in names if re.search(r'assets/data/timing-[A-Z0-9]{3}\.json$', n)]
    audio = [n for n in names if re.search(r'assets/audio/[A-Z0-9]{3}-\d{3}\.m4a$', n)]
    index = [n for n in names if n.endswith('assets/data/bible-index.json')]
    for label, found, want in (('index', index, 1), ('book', books, 66), ('timing', timing, 66)):
        if len(found) != want:
            problems.append(f'{len(found)} {label} file(s), expected {want}')
    if bundle and len(audio) != 1189:
        problems.append(f'{len(audio)} chapter recordings, expected 1189')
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
    print(f'{path}: {len(names)} files, {total / 1e6:.0f} MB unpacked; {len(books)} books, {len(timing)} timing, '
          f'{len(audio)} recordings ' + ', '.join(f'{k} {v / 1e6:.0f} MB' for k, v in sorted(packs.items())))
    for p in problems:
        print('PROBLEM:', p)
    print('ok' if not problems else f'{len(problems)} problem(s)')
    return 1 if problems else 0

if __name__ == '__main__':
    sys.exit(main())
