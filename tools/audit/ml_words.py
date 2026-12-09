"""Dump word-level modern-letter decisions from the generated data (o word -> m word, counts).

python3 -I tools/audit/ml_words.py OUTDIR  -> OUTDIR/changed.tsv, OUTDIR/unchanged.tsv
"""
import collections, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RES = os.path.join(ROOT, "Geneva/Resources")
out = sys.argv[1]
idx = json.load(open(os.path.join(RES, "bible-index.json")))
pairs = collections.Counter()
where = {}
for b in idx["books"]:
    doc = json.load(open(os.path.join(RES, f"bible-{b['id']}.json")))
    for c in doc["chapters"]:
        for v in c["verses"]:
            o, m = v["o"], v.get("m", v["o"])
            for a, z in zip(re.finditer(r"[A-Za-zæ]+", o), re.finditer(r"[A-Za-zæ]+", m)):
                pairs[(a.group(0), z.group(0))] += 1
                where.setdefault((a.group(0), z.group(0)), f"{b['id']} {c['n']}:{v['n']}")
with open(os.path.join(out, "changed.tsv"), "w") as fh:
    for (a, z), n in sorted(pairs.items(), key=lambda kv: -kv[1]):
        if a != z:
            fh.write(f"{n}\t{a}\t{z}\t{where[(a, z)]}\n")
with open(os.path.join(out, "unchanged.tsv"), "w") as fh:
    for (a, z), n in sorted(pairs.items(), key=lambda kv: -kv[1]):
        if a == z and re.search(r"[uvijUVIJ]", a):
            fh.write(f"{n}\t{a}\t{where[(a, z)]}\n")
# same o word mapped two ways?
by_o = collections.defaultdict(set)
for (a, z) in pairs:
    by_o[a].add(z)
print("inconsistent:", {a: s for a, s in by_o.items() if len(s) > 1})
