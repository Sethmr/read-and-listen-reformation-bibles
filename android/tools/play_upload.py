#!/usr/bin/env python3
"""Uploads the signed Geneva bundle to a Google Play testing track as a draft release.

It borrows the sign-in, edit and HTTP helpers from Tideward's publisher
(../../tideward-android/docs/play/scripts/play_publish.py, read only) and skips that script's
Tideward-only paid-gate check. The publishing account may release to testing tracks only, so
this never touches production: the production release is made in Play Console from the
uploaded bundle.

  tools/play_upload.py app/build/outputs/bundle/genevaRelease/app-geneva-release.aab [--track internal] [--dry-run]
  tools/play_upload.py --check        read-only: list the tracks
"""
import argparse, importlib.util, json, pathlib, sys

PACKAGE = 'com.manugames.geneva'
HERE = pathlib.Path(__file__).resolve()
PUBLISHER = HERE.parents[3] / 'tideward-android' / 'docs' / 'play' / 'scripts' / 'play_publish.py'


def publisher():
    spec = importlib.util.spec_from_file_location('play_publish', PUBLISHER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    p = argparse.ArgumentParser()
    p.add_argument('aab', nargs='?')
    p.add_argument('--track', default='internal', choices=['internal', 'alpha', 'beta'])
    p.add_argument('--release-name', default='1.0 (1)')
    p.add_argument('--mapping')
    p.add_argument('--check', action='store_true')
    p.add_argument('--dry-run', action='store_true')
    args = p.parse_args()
    pp = publisher()

    if args.check:
        token = pp.access_token(pp.load_key(None))
        with pp.Edit(token, PACKAGE, commit=False) as e:
            for t in pp.http('GET', e.url('/tracks'), token).get('tracks', []):
                rel = [f"{r.get('status')}:{','.join(r.get('versionCodes', []))}" for r in t.get('releases', [])]
                print(f"  {t['track']:12} {' '.join(rel) or '(empty)'}")
        return

    if not args.aab:
        sys.exit('name the .aab file, or pass --check')
    aab = pathlib.Path(args.aab)
    if not aab.exists() or aab.suffix != '.aab':
        sys.exit(f'{aab} is not an .aab file')
    release = {'status': 'draft', 'name': args.release_name}
    if args.dry_run:
        print(f'would upload {aab} ({aab.stat().st_size / 1e6:.1f} MB) to {PACKAGE}, track {args.track}, release {release}')
        return

    token = pp.access_token(pp.load_key(None))
    with pp.Edit(token, PACKAGE) as e:
        up = pp.http('POST', f'{pp.UPLOAD_API}{PACKAGE}/edits/{e.id}/bundles?uploadType=media&ackBundleInstallationWarning=true',
                     token, aab.read_bytes(), 'application/octet-stream', timeout=3600)
        vc = str(up['versionCode'])
        print(f'bundle uploaded: versionCode {vc}, sha256 {up.get("sha256", "?")}')
        if args.mapping:
            pp.http('POST', f'{pp.UPLOAD_API}{PACKAGE}/edits/{e.id}/apks/{vc}/deobfuscationFiles/proguard?uploadType=media',
                    token, pathlib.Path(args.mapping).read_bytes(), 'application/octet-stream', timeout=600)
            print('R8 mapping uploaded')
        release['versionCodes'] = [vc]
        pp.http('PUT', e.url(f'/tracks/{args.track}'), token,
                json.dumps({'track': args.track, 'releases': [release]}).encode())
        print(f'track {args.track}: draft release with versionCode {vc}')


if __name__ == '__main__':
    main()
