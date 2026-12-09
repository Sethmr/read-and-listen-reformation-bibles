"""Modern letters for the 1599 Geneva text: swap only u/v and i/j where the modern word does.

The 1599 printing chose u or v, and i or j, by position in the word rather than by sound
(heauen, vnto, Iesus, ioy). This module turns each word into its modern-letter form without
touching any other 1599 spelling (shepheard, kingdome and hee stay).

The rule is conservative. Every u/v and i/j variant of a word is checked against lexicons,
strongest first (the notes module's modern-spelling vocabulary, then /usr/share/dict/words),
and a swap is made only when the evidence picks one variant and does not accept the word as
printed. Position rules (initial v before a consonant, u between vowels, initial I before a
vowel) back up weaker evidence; only the two initial-letter rules act alone, and only when no
lexicon knows the word in any form. Words left alone that a rule points at are listed in
tools/reports/modern_letters_unsure.tsv for review; decisions go in OVERRIDES below.
"""

import itertools
import re

# Explicit decisions after reading the change and unsure reports. Keys are lower-case 1599
# words, values the lower-case modern-letter form (only u/v and i/j may differ; checked).
# A value equal to its key pins the word unchanged.
OVERRIDES = {
    # Pinned unchanged.
    "deuel": "deuel",  # the name Deuel (Num 1:14): a vowel u that the dictionary would swap
    "eues": "eues",  # damaged word in Hos 6:9 (theeues); no safe reading
    "renuest": "renuest",  # renewest, misprinted; "renvest" would be wrong
    "reu": "reu",  # the name Reu (Gen 11:18)
    # Names and words no lexicon knows, read one by one; the modern (KJV) form in brackets.
    "iuah": "ivah",  # Ivah, 2 Ki 18:34 (the initial-I rule alone would give Juah)
    "ioshauiah": "joshaviah",  # Joshaviah
    "shepharuaim": "shepharvaim",  # Sepharvaim
    "sepharuims": "sepharvims",
    "auim": "avim", "auims": "avims", "auites": "avites", "auith": "avith",  # Avim, Avith
    "ahauah": "ahavah",  # Ahava
    "archeuaie": "archevaie",  # Archevites
    "asinaueth": "asinaveth",  # Azmaveth
    "bauai": "bavai",  # Bavai
    "birzauith": "birzavith",  # Birzavith
    "dehaue": "dehave",  # Dehavites
    "hattaauah": "hattaavah", "kibrothhattaauah": "kibrothhattaavah",  # Kibroth-hattaavah
    "hauoth": "havoth",  # Havoth-jair
    "hazarmaueth": "hazarmaveth", "hazermaueth": "hazermaveth",  # Hazarmaveth
    "heuah": "hevah",  # Eve (Hebrew Havah)
    "hiui": "hivi",  # Hivite
    "hodauiah": "hodaviah", "hodiuah": "hodivah",  # Hodaviah, Hodevah
    "mahauite": "mahavite",  # Mahavite
    "nineue": "nineve", "niniue": "ninive",  # Nineveh
    "phuuah": "phuvah",  # Phuvah
    "sceua": "sceva",  # Sceva
    "seueneh": "seveneh",  # Syene
    "shaueh": "shaveh",  # Shaveh
    "tauan": "tavan",  # Javan (the T is the source's)
    "zaauan": "zaavan",  # Zaavan
    "iaala": "jaala", "iaan": "jaan", "iaare": "jaare", "ianna": "janna",  # Jaala, Dan-jaan, Jaare-oregim, Janna
    "ieedo": "jeedo", "ieiiah": "jeijah", "iewrie": "jewrie",  # Iddo (Jeedo), Jehiah, Jewry
    "aruad": "arvad", "aruadi": "arvadi", "aruadite": "arvadite",  # Arvad
    "mehuiael": "mehujael",  # Mehujael
    "iiphtah": "jiphtah", "iipthtah": "jipthtah", "iimnah": "jimnah", "iimna": "jimna",
    "iimnites": "jimnites", "iidlaph": "jidlaph",  # Jiphtah, Jimnah, Jidlaph (but Iim stays)
    "aiia": "aija", "aiialon": "aijalon", "aiieleth": "aijeleth", "antothiiah": "antothijah",
    "hodiiah": "hodijah", "ibniiah": "ibnijah", "zidkiiah": "zidkijah",  # ii before a vowel is ij
    # Audit: the rest of the ii-before-a-vowel names, which the lexicons left half done or
    # untouched (Ishijah, Mijamin, Hizkijah, Jehudijah are the KJV forms).
    "isshiiah": "isshijah", "ishiiah": "ishijah", "neriiah": "nerijah", "miiamin": "mijamin",
    "hizkiiah": "hizkijah", "hilkiiah": "hilkijah", "hezekiiah": "hezekijah", "aiiah": "aijah",
    "vziiah": "uzijah", "iehudiiah": "jehudijah", "iediiah": "jedijah", "iaaziiah": "jaazijah",
    "iie": "ije",  # Iie-abarim, Ije-abarim (Num 33:44)
    "vaiezatha": "vajezatha",  # Vajezatha (Est 9:9)
    "ieshimoth": "jeshimoth", "iarkon": "jarkon",  # Beth-jeshimoth, Me-jarkon
    # Ordinary words, several misprinted in the source.
    "seruaunt": "servaunt", "seruaunts": "servaunts", "seruauntes": "servauntes", "seruat": "servat",
    "seruats": "servats", "seruaut": "servaut", "theselues": "theselves", "reueile": "reveile",
    "skiruie": "skirvie", "maruaile": "marvaile", "swarued": "swarved", "conuay": "convay",
    "inuenters": "inventers", "karuing": "karving", "aduauncing": "advauncing",
    "wheateharuest": "wheateharvest", "iawebone": "jawebone", "iudgemets": "judgemets",
    "iugde": "jugde", "iugdement": "jugdement",
    "adioyned": "adjoyned", "auantageth": "avantageth", "coceiued": "coceived", "deuider": "devider",
    "eleueth": "eleveth", "horsehooues": "horsehooves", "iayler": "jayler", "indeuour": "indevour",
    "ingraued": "ingraved", "ingrauen": "ingraven", "naues": "naves", "priuities": "privities",
    "prouader": "provader", "prouocatios": "provocatios", "raueth": "raveth", "recouering": "recovering",
    "reuereced": "revereced", "reueger": "reveger", "reuilest": "revilest", "sauegard": "savegard",
    "seruantes": "servantes", "seruent": "servent", "seuetenth": "sevetenth", "seuetie": "sevetie",
    "shoouel": "shoovel", "vncouering": "uncovering",
}

_SWAP = {"u": "v", "v": "u", "i": "j", "j": "i", "U": "V", "V": "U", "I": "J", "J": "I"}
_VOWELS = set("aeiouy")
_LETTER_RUN = re.compile(r"[A-Za-z]+")
_MAX_POSITIONS = 10


def loose(word):
    """A forgiving key that ignores 1599 spelling habits but keeps u/v and i/j apart.

    It must keep v distinct from u and j distinct from i, or it could not tell the variants of
    one word apart.
    """
    w = word.lower().replace("y", "i")
    w = re.sub(r"(.)\1+", r"\1", w)
    w = w.replace("ck", "k")
    if len(w) > 3 and w.endswith("e"):
        w = w[:-1]
    if len(w) > 3:
        # Not at the start, where an i may be the j in question (Iered).
        w = w[0] + w[1:].replace("ie", "e").replace("ei", "e")
    return re.sub(r"(.)\1+", r"\1", w)


def skeleton(word):
    """Consonants only, keeping v and j (the consonant halves of the letter pairs)."""
    w = re.sub(r"[aeiouy]", "", word.lower())
    return re.sub(r"(.)\1+", r"\1", w)


def _apply(word, positions, combo):
    chars = list(word)
    for p, flip in zip(positions, combo):
        if flip:
            chars[p] = _SWAP[chars[p]]
    return "".join(chars)


def _hinted_positions(word):
    """Positions where a position rule suggests the other letter."""
    lw = word.lower()
    out = set()
    if len(lw) > 1 and lw[0] == "v" and lw[1] not in _VOWELS:
        out.add(0)
    if len(word) > 1 and lw[0] == "i" and lw[1] in "aeou":
        out.add(0)
    for i in range(1, len(lw) - 2):
        # ii before a vowel is ij (Abiiah, Aiialon); not Iim or Zeboiim.
        if lw[i - 1:i + 1] == "ii" and lw[i + 1] in "aeou":
            out.add(i)
    for i in range(1, len(lw) - 1):
        if lw[i] == "u" and lw[i - 1] in _VOWELS and lw[i + 1] in _VOWELS and lw[i - 1] != "q" and lw[i:] != "uel":
            out.add(i)
    return out


def _initial_rule(word):
    """The two position rules trusted when no lexicon decides: in this printing a word never
    starts with v before a consonant (vnto, vs, Vzziah) and a capital I before a, e, o or u
    at the start of a word of three or more letters is J (Iesus, Ioab, Iudah). The pronoun I,
    Iim and Ai fall outside both. A lexicon match for the printed word still wins."""
    lw = word.lower()
    if len(lw) > 1 and lw[0] == "v" and lw[1] not in _VOWELS:
        return "initial v before consonant"
    if len(word) > 2 and word[0] == "I" and lw[1] in "aeou":
        return "initial I before vowel"
    return None


def _hint(word):
    """Name the position rule that suggests a swap in a word left unchanged, or None."""
    lw = word.lower()
    if len(lw) > 1 and lw[0] == "v" and lw[1] not in _VOWELS:
        return "initial v before consonant"
    for i in range(1, len(lw) - 1):
        # Names in -uel keep a vowel u (Deuel, Geuel, Reuel).
        if lw[i] == "u" and lw[i - 1] in _VOWELS and lw[i + 1] in _VOWELS and lw[i - 1] != "q" and lw[i:] != "uel":
            return "u between vowels"
    if len(word) > 1 and lw[0] == "i" and lw[1] in "aeou":
        return "initial i before vowel"
    if re.search(r"ii[aeou]", lw[1:]):
        return "ii before vowel"
    return None


class ModernLetters:
    def __init__(self, notes_vocab, dict_words):
        """notes_vocab: dict lower-case word -> count (modern spelling, from the notes module).
        dict_words: iterable of words (/usr/share/dict/words)."""
        self.kjv = dict(notes_vocab)
        self.kjv_loose = {}
        for w, n in self.kjv.items():
            k = loose(w)
            self.kjv_loose[k] = self.kjv_loose.get(k, 0) + n
        self.kjv_skel = {}
        for w in sorted(self.kjv):
            self.kjv_skel.setdefault(skeleton(w), set()).add((w[0], len(w)))
        self.dict = {w.lower() for w in dict_words}
        self.dict_loose = {loose(w) for w in self.dict}
        self._cache = {}
        self.changes = {}  # (old, new, basis) -> count
        self.unsure = {}  # (word, reason) -> count
        for old, new in OVERRIDES.items():
            if not _is_swap_only(old, new):
                raise ValueError(f"override {old!r} -> {new!r} changes more than u/v or i/j")

    def _tiers(self, cand):
        lc = cand.lower()
        lo = loose(lc)
        return (
            ("notes", lc in self.kjv),
            ("notes-loose", lo in self.kjv_loose),
            ("dict", lc in self.dict),
            ("dict-loose", lo in self.dict_loose),
        )

    def _skel_match(self, cand):
        sk = skeleton(cand)
        if len(sk) < 3:
            return False
        first, n = cand[0].lower(), len(cand)
        return any(f == first and abs(length - n) <= 2 for f, length in self.kjv_skel.get(sk, ()))

    def _decide(self, word, depth=0):
        """Return (new_word, basis, unsure_reason)."""
        lw = word.lower()
        if lw in OVERRIDES:
            new_lower = OVERRIDES[lw]
            new = "".join(_SWAP[o] if o.lower() != n else o for o, n in zip(word, new_lower))
            return new, "override", None
        positions = [i for i, ch in enumerate(word) if ch in _SWAP]
        if not positions:
            return word, None, None
        if len(positions) > _MAX_POSITIONS:
            return word, None, "too many u/v/i/j positions"
        rule = _initial_rule(word)
        cands = [_apply(word, positions, combo) for combo in itertools.product((0, 1), repeat=len(positions))]
        if rule:
            # The first letter follows the rule in every variant except the word as printed.
            cands = [c for c in cands if c == word or c[0] != word[0]]
        hint = _hint(word)
        names = ("notes", "notes-loose", "dict", "dict-loose")
        tier_hits = [[] for _ in range(4)]
        for c in cands:
            for t, (_, hit) in enumerate(self._tiers(c)):
                if hit:
                    tier_hits[t].append(c)
        for t, hits in enumerate(tier_hits):
            if not hits:
                continue
            if word in hits:
                if rule and t >= 2:
                    return word, None, f"{rule}, but the printed form is a dictionary word"
                return word, None, None
            # The word as printed matches no lexicon at this tier but some variant does.
            identity_valid = any(word in h for h in tier_hits[t + 1:])
            if len(hits) == 1:
                choice = hits[0]
            else:
                ranked = sorted(hits, key=lambda c: (-self._count(c), c))
                if t < 2 and self._count(ranked[0]) >= 5 * max(self._count(ranked[1]), 1):
                    choice = ranked[0]
                else:
                    return word, None, "ambiguous: " + "/".join(sorted(h.lower() for h in hits))
            if t >= 2 and identity_valid:
                return word, None, f"weak swap to {choice.lower()} ({names[t]})"
            if t == 3 and not (hint or rule):
                # Loose dictionary evidence alone is too weak (renuest is not "renvest").
                return word, None, f"loose dictionary swap to {choice.lower()} without a position rule"
            basis = names[t] + ("; printed form also in a weaker lexicon" if identity_valid else "")
            return choice, basis, None
        # Consonant skeleton against the notes vocabulary (1599 vowels differ: deuided/divided,
        # Iorden/Jordan). Weaker evidence, so taken only where a position rule points at every
        # swapped letter.
        if hint or rule:
            allowed = _hinted_positions(word)
            hits = sorted({c for c in cands if c != word and self._skel_match(c)
                           and all(i in allowed for i, (a, b) in enumerate(zip(word, c)) if a != b)})
            if len(hits) == 1:
                return hits[0], "notes-consonants + " + (rule or hint), None
            if len(hits) > 1:
                return word, None, "ambiguous by consonants: " + "/".join(h.lower() for h in hits)
        if depth == 0:
            # An inflection or possessive of a word that resolves on its own (Dauids, deliueredst).
            for suf in ("s", "es", "st", "est", "th", "eth", "d", "ed", "ing", "er", "ers"):
                stem = word[: -len(suf)]
                if len(stem) >= 3 and lw.endswith(suf):
                    new, basis, reason = self._decide(stem, depth + 1)
                    strong = basis in ("notes", "override") or (basis or "").startswith("notes;")
                    if new != stem and basis and not basis.startswith("dict") and (strong or len(stem) >= 5):
                        return new + word[len(stem):], f"stem {stem.lower()} ({basis})", None
            # A compound of two words that each resolve from the notes (euilfauoured). Kept
            # strict: both parts at least 4 letters, each a frequent notes word as converted,
            # and a position rule behind it.
            found = set()
            for k in range(4, len(word) - 3) if (hint or rule) else ():
                parts = []
                for part in (word[:k], word[k:]):
                    new, basis, reason = self._decide(part, depth + 1)
                    if reason or self.kjv.get(new.lower(), 0) < 3 or (basis and not basis.startswith("notes")):
                        break
                    parts.append(new)
                else:
                    if "".join(parts) != word:
                        found.add("".join(parts))
            if len(found) == 1:
                return found.pop(), "compound of two notes words", None
            if len(found) > 1:
                return word, None, "ambiguous compound: " + "/".join(sorted(f.lower() for f in found))
        if rule:
            return _SWAP[word[0]] + word[1:], "rule: " + rule, None
        return word, None, (f"no lexicon match; hint: {hint}" if hint else None)

    def _count(self, cand):
        lc = cand.lower()
        return self.kjv.get(lc, self.kjv_loose.get(loose(lc), 0))

    def convert_word(self, word):
        if word not in self._cache:
            self._cache[word] = self._decide(word)
        new, basis, reason = self._cache[word]
        if new != word:
            key = (word, new, basis)
            self.changes[key] = self.changes.get(key, 0) + 1
        elif reason:
            key = (word, reason)
            self.unsure[key] = self.unsure.get(key, 0) + 1
        return new

    def convert_verse(self, text):
        out = _LETTER_RUN.sub(lambda m: self.convert_word(m.group(0)), text)
        check_verse(text, out)
        return out


def _is_swap_only(a, b):
    if len(a) != len(b):
        return False
    return all(x == y or _SWAP.get(x) == y for x, y in zip(a, b))


def check_verse(o, m):
    """The invariant the app relies on: same length, same words, only u/v and i/j differ."""
    if len(o) != len(m):
        raise AssertionError(f"modern letters changed length: {o!r} -> {m!r}")
    if len(o.split(" ")) != len(m.split(" ")):
        raise AssertionError(f"modern letters changed word count: {o!r} -> {m!r}")
    if not _is_swap_only(o, m):
        raise AssertionError(f"modern letters changed a letter other than u/v or i/j: {o!r} -> {m!r}")
