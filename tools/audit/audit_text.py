"""Independent audit: text fidelity (raw USFM vs bible-*.json), index, files, m invariants.

Run from anywhere: python3 -I tools/audit/audit_text.py
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
USFM = os.path.join(ROOT, "data/raw/ebible/usfm")
RES = os.path.join(ROOT, "Geneva/Resources")
SW = {"u": "v", "v": "u", "i": "j", "j": "i", "U": "V", "V": "U", "I": "J", "J": "I"}
fails = []


def fail(msg):
    fails.append(msg)


def parse_usfm(path):
    """Minimal reader, written separately from build_data: tokenise on backslash markers."""
    raw = open(path, "rb").read()
    text = raw.decode("utf-8")
    if text.startswith("﻿"):
        text = text[1:]
    meta, chapters, cur = {}, {}, None
    # Every marker starts at a backslash; content runs to the next backslash.
    for m in re.finditer(r"\\([a-z0-9]+)([^\\]*)", text):
        tag, body = m.group(1), m.group(2)
        if tag in ("id", "h", "toc1", "toc2", "toc3", "mt1"):
            meta[tag] = " ".join(body.split())
        elif tag == "c":
            cur = int(body.split()[0])
            chapters[cur] = []
        elif tag == "v":
            num, _, rest = body.strip().partition(" ")
            chapters[cur].append((int(num), " ".join(rest.split(" ")).strip()))
        elif tag == "p":
            if body.strip():
                fail(f"{path}: text after \\p")
        else:
            fail(f"{path}: unknown marker {tag}")
    return meta, chapters


def collapse(s):
    return re.sub(r" +", " ", s.replace("\t", " ").replace("\r", " ").replace("\n", " ")).strip()


def main():
    files = sorted(f for f in os.listdir(USFM) if f.endswith(".usfm"))
    idx = json.load(open(os.path.join(RES, "bible-index.json"), encoding="utf-8"))
    books = idx["books"]
    if len(files) != 66 or len(books) != 66:
        fail(f"files {len(files)} books {len(books)}")
    nverses = ndiff = nm = 0
    odd_chars = {}
    for ordinal, (fname, b) in enumerate(zip(files, books), 1):
        meta, chs = parse_usfm(os.path.join(USFM, fname))
        bid = meta["id"].split()[0]
        if b["id"] != bid: fail(f"{fname}: id {b['id']} != {bid}")
        if b["ordinal"] != ordinal: fail(f"{bid} ordinal")
        if b["testament"] != ("OT" if ordinal <= 39 else "NT"): fail(f"{bid} testament")
        for k, src in (("name", "h"), ("longName", "toc1"), ("abbrev", "toc3")):
            if b[k] != meta[src]: fail(f"{bid} {k}: {b[k]!r} != {meta[src]!r}")
        if b["verseCounts"] != [len(chs[c]) for c in sorted(chs)]: fail(f"{bid} verseCounts")
        if sorted(chs) != list(range(1, len(chs) + 1)): fail(f"{bid} chapters not 1..n")
        doc = json.load(open(os.path.join(RES, f"bible-{bid}.json"), encoding="utf-8"))
        if list(doc) != ["id", "chapters"] or doc["id"] != bid: fail(f"{bid} doc keys")
        if [c["n"] for c in doc["chapters"]] != sorted(chs): fail(f"{bid} chapter numbers")
        for c in doc["chapters"]:
            src = chs[c["n"]]
            if len(src) != len(c["verses"]): fail(f"{bid} {c['n']} verse count")
            for (sn, st), v in zip(src, c["verses"]):
                nverses += 1
                keys = list(v)
                if keys not in (["n", "o"], ["n", "o", "m"]): fail(f"{bid} {c['n']}:{sn} keys {keys}")
                if v["n"] != sn or v["o"] != collapse(st):
                    ndiff += 1
                    if ndiff < 10: fail(f"{bid} {c['n']}:{sn} differs: {v['o'][:60]!r} vs {collapse(st)[:60]!r}")
                for ch in v["o"]:
                    if not (ch.isalpha() and ch.isascii()) and ch not in " ,.;:?!'()-":
                        odd_chars[ch] = odd_chars.get(ch, 0) + 1
                if "m" in v:
                    nm += 1
                    o, m = v["o"], v["m"]
                    if m == o: fail(f"{bid} {c['n']}:{sn}: m equals o")
                    if len(o) != len(m) or len(o.split(" ")) != len(m.split(" ")):
                        fail(f"{bid} {c['n']}:{sn}: m length/words")
                    if any(a != b2 and SW.get(a) != b2 for a, b2 in zip(o, m)):
                        fail(f"{bid} {c['n']}:{sn}: m differs beyond u/v i/j")
    # Files
    names = sorted(os.listdir(RES))
    expected = {"bible-index.json", "ATTRIBUTION.txt"} | {f"bible-{b['id']}.json" for b in books} | {f"notes-{b['id']}.json" for b in books}
    extra = set(n for n in names if not n.startswith(".")) - expected
    missing = expected - set(names)
    total = 0
    for n in sorted(expected - missing):
        p = os.path.join(RES, n)
        data = open(p, "rb").read()
        total += len(data)
        s = data.decode("utf-8")
        if n.endswith(".json"):
            obj = json.loads(s)
            mini = json.dumps(obj, ensure_ascii=False, separators=(",", ":"))
            if mini != s: fail(f"{n} not minified canonical")
    print(f"verses compared {nverses}, differences {ndiff}, verses with m {nm}")
    print(f"non-letter/punct chars in o: {odd_chars}")
    print(f"files expected {len(expected)}, missing {sorted(missing)}, extra {sorted(extra)}, bytes {total}")
    print(f"index source {idx['source']!r} edition {idx['edition']!r} keys {list(idx)}")
    print("FAILURES:" if fails else "no failures")
    for f in fails[:50]:
        print("  ", f)
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
