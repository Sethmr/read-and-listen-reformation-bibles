"""Independent audit of notes-*.json against the raw SWORD module and the generated text.

python3 -I tools/audit/audit_notes.py [SAMPLE_OUT]
Own zCom reader and similarity; uses only the KJV verse-count table from tools/ (its totals are
checked against the module index and against the published KJV totals 23145 / 7957).
"""
import bisect, html, json, os, random, re, struct, sys, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
sys.dont_write_bytecode = True
from kjv_versification import KJV_VERSE_COUNTS as K  # noqa: E402

RES = os.path.join(ROOT, "Geneva/Resources")
MOD = os.path.join(ROOT, "data/raw/crosswire/sword/modules/comments/zcom/geneva")
fails = []


def entries(t):
    rd = lambda e: open(os.path.join(MOD, f"{t}.{e}"), "rb").read()
    bzs, bzv, bzz = rd("bzs"), rd("bzv"), rd("bzz")
    blocks = [zlib.decompress(bzz[o:o + c]) for o, c, u in struct.iter_unpack("<III", bzs)]
    out = []
    for blk, off, size in struct.iter_unpack("<IIH", bzv):
        out.append(blocks[blk][off:off + size].rstrip(b"\0").decode("utf-8") if size else "")
    return out


def norm(s):
    s = re.sub(r"<[^>]*>", " ", s)
    s = html.unescape(s)
    return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()


def toks(s):
    stop = set("the and of to a in that he i it his is be for unto shall with them they not all thou him was which but my me ye their from as by upon this so when then were".split())
    out = set()
    for w in re.findall(r"[a-z]+", s.lower().replace("v", "u").replace("j", "i")):
        if w in stop or len(w) < 3:
            continue
        w = re.sub(r"(.)\1+", r"\1", w.replace("y", "i"))
        out.add(w[0] + re.sub(r"[aeiou]", "", w[1:])[:4])
    return out


def main():
    sample_out = sys.argv[1] if len(sys.argv) > 1 else None
    assert sum(sum(K[b]) for b in list(K)[:39]) == 23145 and sum(sum(K[b]) for b in list(K)[39:]) == 7957
    ids = list(K)
    kjv = {}  # (book, c, v) -> raw entry
    for t, books in (("ot", ids[:39]), ("nt", ids[39:])):
        e = entries(t)
        i = 2
        for b in books:
            i += 1
            for c, n in enumerate(K[b], 1):
                i += 1
                for v in range(1, n + 1):
                    kjv[(b, c, v)] = e[i]
                    i += 1
        if i != len(e):
            fails.append(f"{t}: walk ended at {i} of {len(e)}")
    idx = json.load(open(os.path.join(RES, "bible-index.json")))
    stats = dict(notes=0, w=0, anchor=0, bad_text=0, unfound=0, ambiguous=0, misplaced=0, w_mismatch=0)
    rows = []
    for b in idx["books"]:
        bid = b["id"]
        text = json.load(open(os.path.join(RES, f"bible-{bid}.json")))
        nd = json.load(open(os.path.join(RES, f"notes-{bid}.json")))
        if list(nd)[:1] != ["id"] or list(nd)[-1] != "chapters" or set(nd) - {"id", "argument", "chapters"}:
            fails.append(f"{bid}: notes keys {list(nd)}")
        order = [(c["n"], v["n"]) for c in text["chapters"] for v in c["verses"]]
        pos = {cv: i for i, cv in enumerate(order)}
        vt = {(c["n"], v["n"]): v for c in text["chapters"] for v in c["verses"]}
        gtok = [toks(vt[cv]["o"]) for cv in order]
        # Concatenate this book's KJV entries (normalised) for substring lookup.
        keys = [k for k in kjv if k[0] == bid and kjv[k]]
        starts, buf = [], []
        at = 0
        for k in keys:
            s = " " + norm(kjv[k]) + " |"
            starts.append(at)
            buf.append(s)
            at += len(s)
        big = "".join(buf)
        for cs, verses in nd["chapters"].items():
            for vs, notes in verses.items():
                cv = (int(cs), int(vs))
                if cv not in vt:
                    fails.append(f"{bid} {cv} not in text")
                    continue
                o = vt[cv]["o"]
                words = o.split(" ")
                for n in notes:
                    stats["notes"] += 1
                    kk = list(n)
                    if kk[0] != "k" or kk[-1] != "text" or not set(kk) <= {"k", "anchor", "w", "text"} or kk != [x for x in ("k", "anchor", "w", "text") if x in n]:
                        fails.append(f"{bid} {cv} key order {kk}")
                    t = n["text"]
                    if (not t or re.search(r"[<>{}]|&[a-z#0-9]+;|\s{2}|[\x00-\x1f]", t) or t != t.strip()
                            or not re.fullmatch(r"[a-z]|\d{1,2}", n["k"])):
                        stats["bad_text"] += 1
                        if stats["bad_text"] < 15:
                            fails.append(f"{bid} {cv} bad text {t[:80]!r}")
                    if "w" in n:
                        stats["w"] += 1
                        if not (isinstance(n["w"], int) and 0 <= n["w"] < len(words)):
                            fails.append(f"{bid} {cv} w out of range")
                    if "anchor" in n:
                        stats["anchor"] += 1
                    # Find the source entry by the note's text.
                    probe = norm(t)[:60]
                    hits = set()
                    p = big.find(probe)
                    while p >= 0:
                        hits.add(keys[bisect.bisect_right(starts, p) - 1])
                        p = big.find(probe, p + 1)
                    if not hits:
                        stats["unfound"] += 1
                        if stats["unfound"] < 10:
                            fails.append(f"{bid} {cv} note text not found in module: {t[:60]!r}")
                        continue
                    if len(hits) > 1:
                        # Same note text in several entries (duplicated slots): take the nearest.
                        stats["ambiguous"] += 1
                    src = min(hits, key=lambda k: abs(k[1] * 200 + k[2] - cv[0] * 200 - cv[1]))
                    lemma = kjv[src].split("<br />")[0]
                    lt = toks(re.sub(r"\{[^}]*\}", " ", lemma))
                    i = pos[cv]
                    sc = lambda j: len(lt & gtok[j]) / len(lt) if lt else 0.0
                    here = sc(i)
                    best = max(range(max(0, i - 4), min(len(order), i + 5)), key=lambda j: (sc(j), -abs(j - i)))
                    flag = ""
                    if lt and len(lt) >= 3 and sc(best) - here >= 0.34 and best != i:
                        flag = f"BETTER {order[best]} {sc(best):.2f}"
                        stats["misplaced"] += 1
                    wword = words[n["w"]] if "w" in n else None
                    rows.append(dict(book=bid, cv=cv, src=src, k=n["k"], here=round(here, 2), flag=flag,
                                     anchor=n.get("anchor"), wword=wword, w=n.get("w"),
                                     verse=o, lemma=re.sub(r"<[^>]*>", "", lemma), note=t))
    print(json.dumps(stats))
    flagged = [r for r in rows if r["flag"]]
    print("flagged as clearly better elsewhere:", len(flagged))
    for r in flagged[:40]:
        print(" ", r["book"], r["cv"], "src KJV", r["src"][1:], r["k"], r["flag"], "here", r["here"], "|", r["lemma"][:70])
    moved = [r for r in rows if r["src"][1:] != r["cv"]]
    print("notes whose source KJV verse differs from placement:", len(moved))
    low = [r for r in rows if r["here"] < 0.2 and not r["flag"]]
    print("notes with low similarity (<0.2) and no better neighbour:", len(low))
    if sample_out:
        json.dump(rows, open(sample_out, "w"), ensure_ascii=False)
    print("FAILURES:" if fails else "no failures")
    for f in fails[:40]:
        print("  ", f)
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
