#!/usr/bin/env python3
"""Pushes the Google Play store listing (en-US) for Geneva: title, short and full description from
docs/store/PLAY-LISTING.md, and the icon, feature graphic and screenshots under
docs/store/play/graphics/. One edit, one commit. Sign-in and HTTP helpers are borrowed from
Tideward's publisher (read only), as in play_upload.py.

  tools/play_listing.py [--dry-run] [--text-only]
"""
import argparse, importlib.util, json, pathlib, re, sys

PACKAGE = 'com.manugames.geneva'
TITLE = 'Geneva Bible: Read & Listen'
HERE = pathlib.Path(__file__).resolve()
STORE = HERE.parents[2] / 'docs' / 'store'
PUBLISHER = HERE.parents[3] / 'tideward-android' / 'docs' / 'play' / 'scripts' / 'play_publish.py'
IMAGES = [('icon', ['icon-512.png']), ('featureGraphic', ['feature-graphic-1024x500.png']),
          ('phoneScreenshots', 'screenshots/phone'), ('sevenInchScreenshots', 'screenshots/tablet7'),
          ('tenInchScreenshots', 'screenshots/tablet10')]


def section(doc, heading):
    m = re.search(r'^## ' + re.escape(heading) + r'[^\n]*\n(.*?)(?=^## |\Z)', doc, re.S | re.M)
    if not m:
        sys.exit(f'no "{heading}" section in PLAY-LISTING.md')
    return m.group(1).strip()


def unwrap(text):
    """Joins the hard-wrapped lines of a paragraph; bullets and headings keep their own lines."""
    out = []
    for block in text.split('\n\n'):
        lines = block.split('\n')
        joined = [lines[0]]
        for line in lines[1:]:
            if line.startswith('•') or joined[-1].isupper() or joined[-1].startswith('•'):
                joined.append(line)
            else:
                joined[-1] += ' ' + line
        out.append('\n'.join(joined))
    return '\n\n'.join(out)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--dry-run', action='store_true')
    p.add_argument('--text-only', action='store_true')
    args = p.parse_args()
    doc = (STORE / 'PLAY-LISTING.md').read_text()
    short = section(doc, 'Short description')
    full = unwrap(section(doc, 'Full description'))
    if len(TITLE) > 30 or len(short) > 80 or len(full) > 4000:
        sys.exit(f'too long: title {len(TITLE)}/30, short {len(short)}/80, full {len(full)}/4000')
    plan = []
    for kind, where in ([] if args.text_only else IMAGES):
        folder = STORE / 'play' / 'graphics'
        files = [folder / f for f in where] if isinstance(where, list) else sorted((folder / where).glob('*.png'))
        if not files or not all(f.exists() for f in files):
            sys.exit(f'missing images for {kind}')
        plan.append((kind, files))
    print(f'title {len(TITLE)}/30, short {len(short)}/80, full {len(full)}/4000')
    for kind, files in plan:
        print(f'  {kind}: {", ".join(f.name for f in files)}')
    if args.dry_run:
        print('--- full description ---\n' + full)
        return
    spec = importlib.util.spec_from_file_location('play_publish', PUBLISHER)
    pp = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(pp)
    token = pp.access_token(pp.load_key(None))
    with pp.Edit(token, PACKAGE) as e:
        pp.http('PUT', e.url('/listings/en-US'), token, json.dumps(
            {'language': 'en-US', 'title': TITLE, 'shortDescription': short, 'fullDescription': full}).encode())
        print('listing text set')
        for kind, files in plan:
            pp.http('DELETE', e.url(f'/listings/en-US/{kind}'), token)
            for f in files:
                pp.http('POST', f'{pp.UPLOAD_API}{PACKAGE}/edits/{e.id}/listings/en-US/{kind}?uploadType=media',
                        token, f.read_bytes(), 'image/png', timeout=600)
            print(f'{kind}: {len(files)} uploaded')


if __name__ == '__main__':
    main()
