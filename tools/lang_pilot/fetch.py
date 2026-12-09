#!/usr/bin/env python3
"""Download the candidate texts for the language pilot into data/raw/lang-pilot/<id>/.

Each candidate gets its own directory holding the archive as downloaded, the publisher's licence
statement copied out of it (copr.htm or the module .conf), and SOURCE.txt (URL, date, sha256). Nothing is unpacked here;
audit.py reads the zips in memory. Run from anywhere:  python3 -I tools/lang_pilot/fetch.py
"""
import contextlib
import datetime
import hashlib
import os
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEST = os.path.join(ROOT, "data", "raw", "lang-pilot")

EBIBLE = ["ita1885", "fra_fob", "spaRV1909"]
CROSSWIRE = ["ItaDio", "FreBDM1744", "FreGeneve1669", "SpaRV1865"]


def get(url):
    # curl, because it checks certificates against the system store (python.org builds ship none).
    return subprocess.run(["curl", "-sS", "-f", "-L", "--max-time", "180", url], check=True, capture_output=True).stdout


def save(folder, name, data, url, log):
    with open(os.path.join(folder, name), "wb") as fh:
        fh.write(data)
    log.append(f"{name}\n  from {url}\n  sha256 {hashlib.sha256(data).hexdigest()}\n  bytes {len(data)}")


def main():
    only = set(sys.argv[1:])
    today = datetime.date.today().isoformat()
    jobs = [(i, [(f"{i}_usfm.zip", f"https://ebible.org/Scriptures/{i}_usfm.zip")]) for i in EBIBLE]
    jobs += [(i, [(f"{i}.zip", f"https://crosswire.org/ftpmirror/pub/sword/packages/rawzip/{i}.zip")]) for i in CROSSWIRE]
    # The versification table the two French SWORD modules are keyed to ("Calvin"); read as data by texts.py.
    jobs.append(("sword-canon", [("canon_calvin.h", "https://crosswire.org/svn/sword/trunk/include/canon_calvin.h")]))
    for ident, files in jobs:
        if only and ident not in only:
            continue
        folder = os.path.join(DEST, ident)
        os.makedirs(folder, exist_ok=True)
        log = [f"Downloaded {today} for the language pilot (audit only)."]
        for name, url in files:
            if os.path.exists(os.path.join(folder, name)):
                data = open(os.path.join(folder, name), "rb").read()
                log.append(f"{name}\n  from {url}\n  sha256 {hashlib.sha256(data).hexdigest()}\n  bytes {len(data)}")
                continue
            save(folder, name, get(url), url, log)
        # Keep the publisher's own licence statement beside the archive, readable without unpacking.
        with zipfile.ZipFile(os.path.join(folder, files[0][0])) if files[0][0].endswith(".zip") else contextlib.nullcontext() as z:
            for n in (z.namelist() if z else []):
                if n == "copr.htm" or (n.startswith("mods.d/") and n.endswith(".conf")):
                    with open(os.path.join(folder, "LICENCE-" + os.path.basename(n)), "wb") as fh:
                        fh.write(z.read(n))
                    log.append(f"LICENCE-{os.path.basename(n)}: {n} copied out of {files[0][0]}")
        with open(os.path.join(folder, "SOURCE.txt"), "w") as fh:
            fh.write("\n".join(log) + "\n")
        print(ident, "ok", flush=True)


if __name__ == "__main__":
    main()
