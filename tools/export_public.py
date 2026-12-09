#!/usr/bin/env python3
"""Copies a commit of this repository into the public repository's folder, leaving out what is
not ours to publish or not meant for the public, then checks the result.

    python3 -I tools/export_public.py <public repo folder> [<commit>, default HEAD]

The folder must be a git checkout (its .git is kept); every other file in it is replaced. Nothing
is committed or pushed: read `git status` there, then commit by hand. Exits 1, leaving the folder
as written, if a check fails.

What is left out, and why:
- the 1599 marginal notes from the CrossWire module, which states no licence (`notes-*.json` in
  Geneva/Resources and the module itself);
- downloads whose licence has not been read (the M'Cheyne calendar copies; SOURCE.md stays);
- working documents for the stores, the editions' store material, and the notes-source research,
  which are the publisher's own records.
"""
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

EXCLUDE = [
    r"Geneva/Resources/notes-[0-9A-Z]{3}\.json",
    r"data/raw/crosswire/.*",
    r"data/raw/mcheyne/(?!SOURCE\.md$).*",
    r"docs/store/.*",
    r"docs/siblings/.*",
    r"docs/notes-source/.*",
]

# Text that must not appear in any exported file.
FORBIDDEN = [
    (r"/Users/(?!you/)[a-z]+/", "a home-folder path"),
    (r"[A-Za-z0-9._%+-]+@(hey\.com|gmail\.com|icloud\.com)", "a personal email address"),
    (r"claude\.ai/artifact", "a private artifact link"),
    (r"-----BEGIN [A-Z ]*PRIVATE KEY-----", "a private key"),
    (r"ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}", "a GitHub token"),
    (r"AKIA[0-9A-Z]{16}", "an AWS key"),
]
MAX_FILE = 50 * 1024 * 1024  # GitHub warns above 50 MB and refuses above 100 MB


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    dest = os.path.abspath(sys.argv[1])
    rev = sys.argv[2] if len(sys.argv) == 3 else "HEAD"
    if not os.path.isdir(os.path.join(dest, ".git")):
        sys.exit(f"{dest} is not a git checkout")
    if os.path.realpath(dest) == os.path.realpath(ROOT):
        sys.exit("the destination is this repository")
    commit = subprocess.run(["git", "-C", ROOT, "rev-parse", "--verify", rev + "^{commit}"],
                            check=True, capture_output=True, text=True).stdout.strip()

    for name in os.listdir(dest):
        if name == ".git":
            continue
        p = os.path.join(dest, name)
        shutil.rmtree(p) if os.path.isdir(p) and not os.path.islink(p) else os.remove(p)

    files = subprocess.run(["git", "-C", ROOT, "ls-tree", "-r", "-z", "--name-only", commit],
                           check=True, capture_output=True).stdout.decode().split("\0")
    excl = [re.compile(x) for x in EXCLUDE]
    keep = [f for f in files if f and not any(x.fullmatch(f) for x in excl)]
    left_out = len([f for f in files if f]) - len(keep)

    archive = subprocess.Popen(["git", "-C", ROOT, "archive", "--format=tar", commit, "--"] + keep,
                               stdout=subprocess.PIPE)
    subprocess.run(["tar", "-x", "-C", dest], stdin=archive.stdout, check=True)
    if archive.wait() != 0:
        sys.exit("git archive failed")

    problems = []
    for f in keep:
        p = os.path.join(dest, f)
        if os.path.islink(p):
            continue
        size = os.path.getsize(p)
        if size > MAX_FILE:
            problems.append(f"{f}: {size >> 20} MB")
        with open(p, "rb") as fh:
            data = fh.read()
        if b"\0" in data[:8192]:
            continue  # binary
        text = data.decode("utf-8", errors="replace")
        for pat, what in FORBIDDEN:
            m = re.search(pat, text)
            if m:
                line = text.count("\n", 0, m.start()) + 1
                problems.append(f"{f}:{line}: {what}")
    for f in keep:
        if re.search(r"(^|/)(keystore\.properties|local\.properties|.*\.jks|.*\.keystore|.*\.p8|.*\.p12|\.env)$", f):
            problems.append(f"{f}: a key or local settings file")

    print(f"exported {commit[:12]}: {len(keep)} files, {left_out} left out")
    if problems:
        print("NOT FIT TO PUBLISH:")
        for p in problems:
            print("  " + p)
        sys.exit(1)
    print("checks passed")


if __name__ == "__main__":
    main()
