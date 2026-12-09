#!/usr/bin/env python3
"""Spoken respelling of the 1599 text, for speech synthesis only.

A speech engine cannot say "sonne", "hee" or "shalbe". This writes, for every verse, the same
words in the same order respelt the way they are said today ("son", "he", "shall be"). Nothing
shown in the app changes; one printed word always stays one entry, so word timings still map
one to one.

How a spelling is found, strongest evidence first:
  1. tools/spoken_overrides.json (read by hand, wins over everything).
  2. The word is already a King James word: said as printed.
  3. Lined up word for word with the same King James verse, a similar King James word stands
     in its place often enough across the Bible ("sonne" beside "son").
  4. Old-spelling rules that land on a King James word ("selfe" -> "self").
  5. It is a word in the system dictionary: said as printed.
  6. Old-spelling rules that land on a dictionary word.
  7. Otherwise it is left as printed, and listed in the report.
A few words are real words either way (then/than, least/lest); those change only where the
King James verse has the other word in the same place.

Inputs: Geneva/Resources/bible-*.json (the app's own text) and the eBible King James USFM in
data/raw/ebible-kjv/usfm (public domain; used only as a spelling reference).
Output: data/voice/spoken/<ID>.json and tools/reports/spoken_text.txt.

Run from the repo root:  python3 -I tools/spoken_text.py
"""
import collections
import difflib
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Geneva", "Resources")
KJV_DIR = os.path.join(ROOT, "data", "raw", "ebible-kjv", "usfm")
OUT = os.path.join(ROOT, "data", "voice", "spoken")
REPORT = os.path.join(ROOT, "tools", "reports", "spoken_text.txt")
OVERRIDES = os.path.join(ROOT, "tools", "spoken_overrides.json")

CORE = re.compile(r"^([^A-Za-z]*)(.*?)([^A-Za-z]*)$")
# Real words either way: changed only where the King James verse has the other word in place.
CONTEXT_PAIRS = {("then", "than"), ("least", "lest"), ("of", "off"), ("to", "too"), ("loose", "lose"),
                 ("prophesy", "prophecy"), ("ye", "the")}       # "ye" is also the printer's short "the"


def split_word(word):
    """('(', 'Sonne', ',') for '(Sonne,'. The core may hold hyphens."""
    m = CORE.match(word)
    return m.group(1), m.group(2), m.group(3)


def skel(w):
    """Consonant frame: vowels and y out, k as c, doubled letters once."""
    w = w.lower().replace("k", "c").replace("ph", "f")
    w = re.sub(r"[aeiouy\-']", "", w)
    return re.sub(r"(.)\1+", r"\1", w)


def ratio(a, b):
    return difflib.SequenceMatcher(None, a, b).ratio()


def read_kjv():
    """{(book, chapter, verse): [lower-case words]} for the 66 books."""
    verses = {}
    for fname in sorted(os.listdir(KJV_DIR)):
        if not fname.endswith(".usfm"):
            continue
        with open(os.path.join(KJV_DIR, fname), encoding="utf-8-sig") as fh:
            text = fh.read()
        m = re.search(r"\\id (\w+)", text)
        if not m:
            continue
        book, chap = m.group(1), 0
        text = text.replace("æ", "ae").replace("Æ", "Ae")
        text = re.sub(r"\\f .*?\\f\*", " ", text, flags=re.S)
        text = re.sub(r"\\x .*?\\x\*", " ", text, flags=re.S)
        text = re.sub(r"\|[^\\]*?(?=\\)", "", text)          # |strong="..." word attributes
        for line in text.splitlines():
            if line.startswith("\\c "):
                chap = int(line.split()[1])
            elif line.startswith("\\v "):
                vm = re.match(r"\\v (\d+)\s+(.*)$", line)
                if not vm:
                    continue
                body = re.sub(r"\\\+?[a-z0-9]+\*", "", vm.group(2))      # closing markers
                body = re.sub(r"\\\+?[a-z0-9]+ ?", "", body)             # opening markers and their one space
                words = re.findall(r"[A-Za-z][A-Za-z\-]*", body.replace("’s", "s").replace("'s", "s"))
                verses[(book, chap, int(vm.group(1)))] = [w.lower() for w in words]
    return verses


def read_geneva():
    index = json.load(open(os.path.join(RES, "bible-index.json")))
    books = []
    for b in index["books"]:
        data = json.load(open(os.path.join(RES, f"bible-{b['id']}.json")))
        books.append((b["id"], data["chapters"]))
    return books


def rule_candidates(w):
    """Old-spelling rules, tried against a dictionary by the caller."""
    out = set()
    forms = {w}
    for _ in range(2):
        new = set()
        for f in forms:
            if f.endswith("e"):
                new.add(f[:-1])
            if f.endswith("es"):
                new.add(f[:-2] + "s")
            if f.endswith("ie"):
                new.add(f[:-2] + "y")
            if f.endswith("ies"):
                new.add(f[:-3] + "ys")
            if f.endswith("nesse"):
                new.add(f[:-5] + "ness")
            if f.endswith("lesse"):
                new.add(f[:-5] + "less")
            new.add(re.sub(r"(.)\1", r"\1", f, count=1))
            new.add(f.replace("y", "i", 1))
            new.add(f.replace("ee", "e", 1))
            new.add(f.replace("oo", "o", 1))
            new.add(f.replace("ou", "o", 1))
            new.add(f.replace("au", "a", 1))
            if f.endswith("ck"):
                new.add(f[:-1])
        forms |= new
        out |= new
    out.discard(w)
    return out


class Speller:
    def __init__(self, geneva, kjv):
        self.kjv = kjv
        self.kjv_vocab = collections.Counter(w for ws in kjv.values() for w in ws)
        self.dict = {w.strip().lower() for w in open("/usr/share/dict/words")}
        self.overrides = {}
        if os.path.exists(OVERRIDES):
            self.overrides = {k.lower(): v for k, v in json.load(open(OVERRIDES)).items() if not k.startswith("_")}
        self.how = {}          # form -> rule name
        self.map = {}          # form -> spoken (lower case; may hold a space)
        self.occ = collections.Counter()
        self.pairs_kjv = collections.Counter()       # (word, next word) in the King James text
        for ws in kjv.values():
            self.pairs_kjv.update(zip(ws, ws[1:]))
        self.verses = []       # (book, chapter, verse, [cores])
        for book, chapters in geneva:
            for ch in chapters:
                for v in ch["verses"]:
                    cores = [split_word(w)[1].lower() for w in v.get("m", v["o"]).split(" ")]
                    cores = [c for c in cores if c]
                    self.occ.update(cores)
                    self.verses.append((book, ch["n"], v["n"], cores))
        for form in self.occ:
            if form in self.overrides:
                self.map[form], self.how[form] = self.overrides[form].lower(), "override"
            elif form in self.kjv_vocab:
                self.map[form], self.how[form] = form, "kjv word"
        # Two rounds: the second lines the verses up using what the first learnt.
        for _ in range(2):
            self._decide(self._pairs())
        self._leftovers()

    def is_word(self, w):
        """In the King James text or the system dictionary, allowing for common endings the
        dictionary leaves out."""
        if w in self.kjv_vocab or w in self.dict:
            return True
        for end in ("s", "es", "ed", "d", "ing", "eth", "est", "er", "ers", "ly"):
            if w.endswith(end) and len(w) - len(end) >= 3 and w[: -len(end)] in self.dict:
                return True
        return False

    def fit_ending(self, form, cand):
        """A King James partner must be the same grammatical form, not just the same root.
        Returns the partner to use, or None to refuse it."""
        stem = form[:-1] if form.endswith("e") else form
        flat = lambda w: re.sub(r"(.)\1+", r"\1", w)
        frame = lambda w: re.sub(r"[aeiouy\-]", "", flat(w))
        if len(flat(form)) > len(flat(cand)) and flat(form).endswith(flat(cand)):
            return None                                   # a prefix was dropped: another word
        if abs(len(frame(form)) - len(frame(cand))) >= 2:
            return None
        if (form.endswith("er") and not cand.endswith("r")) or (form.endswith("ers") and not cand.endswith("rs")):
            return None
        if stem.endswith("s") and not stem.endswith("ss") and not cand.endswith("s") and not cand.endswith("se") and not cand.endswith("ce"):
            for alt in (cand + "s", cand + "es"):
                if self.is_word(alt):
                    return alt
            return None
        if cand.endswith("s") and not stem.endswith("s"):
            for alt in (cand[:-1], cand[:-3] + "y" if cand.endswith("ies") else ""):
                if alt and self.is_word(alt):
                    return alt
            return None
        for end in ("ing", "eth", "est", "ed"):
            if cand.endswith(end) and not stem.endswith(end) and len(cand) > len(stem) + 1:
                return None
        if form.endswith("eth") and not cand.endswith("th"):
            return None
        if form.endswith("est") and not cand.endswith("st"):
            return None
        if form.endswith("ing") and not cand.endswith("ing"):
            return None
        if form.endswith("ed") and cand[-1] not in "dt":
            return None
        if len(cand) > len(form) + 2:
            return None
        return cand

    def _pairs(self):
        """For every printed form no King James word matches, count the King James words that
        stand in the same place in the same verse."""
        pairs = collections.defaultdict(collections.Counter)
        for book, chap, verse, cores in self.verses:
            if all(self.how.get(c) in ("kjv word", "override") for c in cores):
                continue
            kjv = self.kjv.get((book, chap, verse))
            if not kjv:
                continue
            said = [self.map.get(c, c) for c in cores]
            sm = difflib.SequenceMatcher(None, said, kjv, autojunk=False)
            for tag, i1, i2, j1, j2 in sm.get_opcodes():
                if tag != "replace":
                    continue
                used = set()
                for i in range(i1, i2):
                    c = cores[i]
                    if self.how.get(c) in ("kjv word", "override"):
                        continue
                    best = None
                    for j in range(j1, j2):
                        if j in used:
                            continue
                        r = ratio(c, kjv[j])
                        if skel(c) == skel(kjv[j]):
                            r += 0.15
                        if r >= 0.5 and (best is None or r > best[0]):
                            best = (r, j)
                    if best:
                        used.add(best[1])
                        pairs[c][kjv[best[1]]] += 1
        return pairs

    def _decide(self, pairs):
        for form, seen in pairs.items():
            if self.how.get(form) in ("kjv word", "override"):
                continue
            n = self.occ[form]
            cand, score = max(((c, k * ratio(form, c) ** 2) for c, k in seen.items()), key=lambda x: x[1])
            count, r, same = seen[cand], ratio(form, cand), skel(form) == skel(cand)
            first = cand[0] == form[0] or (cand[0] in "aeiouyh" and form[0] in "aeiouyh") or r >= 0.8
            if not first or count < max(1, 0.3 * n):
                continue
            if form in self.dict:
                ok = count >= 0.5 * n and (same or r >= 0.8)       # a real word today: be sure
            elif n >= 4:
                ok = r >= 0.5 or same
            else:
                ok = (same and r >= 0.6) or r >= 0.75
            if ok:
                cand = self.fit_ending(form, cand)
                ok = cand is not None
            if ok:
                self.map[form], self.how[form] = cand, "kjv verse"

    def _leftovers(self):
        for form in self.occ:
            if form in self.map:
                continue
            if "-" in form:
                parts = [self.map.get(p, p if p in self.kjv_vocab or p in self.dict else None) for p in form.split("-")]
                if all(parts):
                    self.map[form], self.how[form] = "-".join(parts), "hyphen parts"
                    continue
            rules = rule_candidates(form)
            in_kjv = sorted((c for c in rules if c in self.kjv_vocab), key=lambda c: -ratio(form, c))
            in_dict = sorted((c for c in rules if c in self.dict), key=lambda c: -ratio(form, c))
            if self.is_word(form):
                self.map[form], self.how[form] = form, "dictionary word"
            elif in_kjv:
                self.map[form], self.how[form] = in_kjv[0], "rule, kjv word"
            elif in_dict:
                self.map[form], self.how[form] = in_dict[0], "rule, dictionary"
            else:
                self.map[form], self.how[form] = form, "left"

    def speak(self, word):
        pre, core, post = split_word(word)
        if not core:
            return word
        spoken = self.map.get(core.lower(), core.lower())
        if "-" in spoken and core[0].isupper() and " " not in spoken:
            spoken = spoken.replace("-", "")      # a hyphenated name is said as one word: Beth-el, Bethel
        if core.isupper() and len(core) > 1:
            spoken = spoken.upper()
        elif core[0].isupper():
            spoken = spoken[0].upper() + spoken[1:]
        return pre + spoken + post

    def verse(self, book, chap, v):
        words = v.get("m", v["o"]).split(" ")
        spoken = [self.speak(w) for w in words]
        # Context pairs: only where the King James verse has the other word in the same place.
        cores = [split_word(w)[1].lower() for w in spoken]
        wanted = {a for a, _ in CONTEXT_PAIRS} & set(cores)
        changed = []
        if wanted:
            kjv = self.kjv.get((book, chap, v["n"]), [])
            sm = difflib.SequenceMatcher(None, cores, kjv, autojunk=False)
            settled = set()
            for tag, i1, i2, j1, j2 in sm.get_opcodes():
                if tag == "equal":
                    settled |= set(range(i1, i2))
                if tag == "replace" and i2 - i1 == j2 - j1:
                    for i, j in zip(range(i1, i2), range(j1, j2)):
                        if (cores[i], kjv[j]) in CONTEXT_PAIRS:
                            pre, core, post = split_word(spoken[i])
                            new = kjv[j].capitalize() if core[0].isupper() else kjv[j]
                            spoken[i] = pre + new + post
                            changed.append((cores[i], kjv[j]))
                            settled.add(i)
            # "ye" the King James verse does not settle: the printer's short "the" stands before
            # a noun, the pronoun beside a verb. Decide from the words around it.
            for i, c in enumerate(cores):
                if c != "ye" or i in settled:
                    continue
                nxt = cores[i + 1].split(" ")[0] if i + 1 < len(cores) else ""
                prev = cores[i - 1].split(" ")[-1] if i else ""
                ye_n, the_n = self.pairs_kjv[("ye", nxt)], self.pairs_kjv[("the", nxt)]
                ye_p, the_p = self.pairs_kjv[(prev, "ye")], self.pairs_kjv[(prev, "the")]
                article = (the_n >= 3 and the_n > 3 * ye_n and ye_p < 3) or (ye_n == 0 and ye_p == 0 and the_p >= 5) \
                    or (ye_n == 0 and the_n >= 20)
                if article:
                    pre, core, post = split_word(spoken[i])
                    spoken[i] = pre + ("The" if core[0].isupper() else "the") + post
                    changed.append(("ye", "the (by its neighbours)"))
        return words, spoken, changed


def main():
    geneva, kjv = read_geneva(), read_kjv()
    if len(kjv) < 31000:
        sys.exit(f"King James text looks incomplete: {len(kjv)} verses")
    sp = Speller(geneva, kjv)
    os.makedirs(OUT, exist_ok=True)
    context = collections.Counter()
    total = respelt = 0
    for book, chapters in geneva:
        out = []
        for ch in chapters:
            rows = []
            for v in ch["verses"]:
                words, spoken, changed = sp.verse(book, ch["n"], v)
                assert len(words) == len(spoken)
                context.update(changed)
                total += len(words)
                respelt += sum(1 for a, b in zip(words, spoken) if a != b)
                rows.append([v["n"], spoken])
            out.append({"n": ch["n"], "verses": rows})
        with open(os.path.join(OUT, f"{book}.json"), "w", encoding="utf-8") as fh:
            json.dump({"id": book, "chapters": out}, fh, ensure_ascii=False, separators=(",", ":"))

    by_rule = collections.Counter()
    tokens_by_rule = collections.Counter()
    for form, how in sp.how.items():
        by_rule[how] += 1
        tokens_by_rule[how] += sp.occ[form]
    lines = [f"Spoken respelling: {total} words, {respelt} said differently from how they are printed.", ""]
    lines.append("How each distinct printed form was decided (forms / word count):")
    for how, n in by_rule.most_common():
        lines.append(f"  {how:16} {n:6} / {tokens_by_rule[how]}")
    lines += ["", "Changed by the King James verse beside them:"]
    lines += [f"  {a} -> {b}: {n}" for (a, b), n in context.most_common()]
    for how in ("left", "rule, dictionary", "rule, kjv word", "kjv verse", "hyphen parts", "dictionary word", "override"):
        forms = sorted((f for f, h in sp.how.items() if h == how), key=lambda f: -sp.occ[f])
        lines += ["", f"== {how} ({len(forms)} forms), most frequent first: printed -> spoken (count)"]
        lines += [f"  {f} -> {sp.map[f]} ({sp.occ[f]})" for f in forms]
    with open(REPORT, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    print("\n".join(lines[:14]))


if __name__ == "__main__":
    main()
