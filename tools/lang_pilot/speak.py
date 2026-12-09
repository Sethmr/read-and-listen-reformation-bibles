#!/usr/bin/env python3
"""Kokoro narration samples in Italian, French and Spanish, with a time for every printed word.

Kokoro's own pipeline returns word times only for English. Here they are rebuilt from what the
model itself predicts: one duration per phoneme character (`pred_dur`, 25 ms units). The phoneme
string keeps the spaces between words, so the characters between two spaces are one spoken word,
and its time is the sum of the durations before it to the sum through its last sound.

  HF_HOME=$PWD/.build/tts/hf .build/tts/venv/bin/python -I tools/lang_pilot/speak.py voices
  HF_HOME=$PWD/.build/tts/hf .build/tts/venv/bin/python -I tools/lang_pilot/speak.py check     # whole text, no audio
  HF_HOME=$PWD/.build/tts/hf .build/tts/venv/bin/python -I tools/lang_pilot/speak.py speak     # the samples

check   phonemises every verse of each recommended text (.build/lang-pilot/text-<id>.json, written by
        passages.py) and counts: verses where spoken words and printed words do not pair up one to one,
        verses too long for one pass of the model (510 phoneme characters), and words whose phonemes are
        far longer than their letters (the phonemiser spelling something out).
        Writes docs/lang-pilot/timing/g2p-<lang>.json.
speak   speaks docs/lang-pilot/samples/passages.json with every voice the language has and writes
        docs/lang-pilot/samples/<language>/<voice>-<passage>.m4a and .json (words with start and end).
"""
import argparse
import collections
import glob
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True

RATE = 24000
FRAME = 600 / RATE              # one pred_dur unit, seconds
VERSE_GAP = 0.40                # as tools/build_voice.py
LOUDNESS = "loudnorm=I=-18:TP=-3:LRA=11"
LIMIT = 510
LANGS = {"it": ("i", "Italian", "italian"), "fr": ("f", "French", "french"), "es": ("e", "Spanish", "spanish"),
         "fr-1669": ("f", "French (1669 spelling)", "french"), "es-419": ("e", "Spanish (Latin American sounds)", "spanish")}
SUFFIX = {"fr-1669": "-1669-spelling", "es-419": "-latin-american"}
PUNCT = set(',.;:!?—…"()“”')
SAMPLES = os.path.join(ROOT, "docs", "lang-pilot", "samples")
TIMING = os.path.join(ROOT, "docs", "lang-pilot", "timing")


def vocab():
    cfg = glob.glob(os.path.join(os.environ.get("HF_HOME", ""), "hub", "models--hexgrad--Kokoro-82M", "snapshots", "*", "config.json"))
    return json.load(open(cfg[0]))["vocab"]


def groups_of(ps, voc):
    """Phoneme string -> (characters the model keeps, [[index, ...] per spoken word]).
    A run made only of punctuation is not a word; it joins the word before it."""
    kept = [ch for ch in ps if ch in voc]
    groups, cur = [], []
    for i, ch in enumerate(kept + [" "]):
        if ch == " ":
            if cur:
                if all(kept[j] in PUNCT for j in cur) and groups:
                    groups[-1] += cur
                else:
                    groups.append(cur)
            cur = []
        else:
            cur.append(i)
    return kept, groups


def split_long(g2p, words, voc):
    """Split a verse's spoken words into parts the model takes in one pass, breaking after punctuation."""
    ps = g2p(" ".join(words))[0]
    if len(ps) <= LIMIT:
        return [(words, ps)]
    best = None
    for i in range(1, len(words)):
        if words[i - 1][-1] in ",;:.!?":
            if best is None or abs(i - len(words) / 2) < abs(best - len(words) / 2):
                best = i
    best = best or len(words) // 2
    return split_long(g2p, words[:best], voc) + split_long(g2p, words[best:], voc)


def has_sound(word):
    return any(ch.isalnum() for ch in word)


STEPS = [(1, 1), (2, 1), (3, 1), (4, 1), (1, 2), (1, 3)]


def pair(g2p, words, kept, groups):
    """Pair printed words with spoken words when the phonemiser has run words together ("parce que"
    comes back as one) or split one. Returns [(first word, word count, first group, group count)] covering
    both lists in order, or None. Each word's own phonemes (phonemised alone) say how long it should be."""
    def size(g):
        return sum(1 for j in g if kept[j] not in PUNCT and kept[j] not in "ˈˌ")
    want = [max(1, sum(1 for ch in g2p(w)[0] if ch not in PUNCT and ch not in "ˈˌ ")) for w in words]
    got = [size(g) for g in groups]
    n, m = len(words), len(groups)
    INF = float("inf")
    best = [[INF] * (m + 1) for _ in range(n + 1)]
    back = [[None] * (m + 1) for _ in range(n + 1)]
    best[0][0] = 0.0
    for i in range(n + 1):
        for j in range(m + 1):
            if best[i][j] == INF:
                continue
            for di, dj in STEPS:
                if i + di <= n and j + dj <= m:
                    c = best[i][j] + abs(sum(want[i:i + di]) - sum(got[j:j + dj])) + (0 if (di, dj) == (1, 1) else 1.0)
                    if c < best[i + di][j + dj]:
                        best[i + di][j + dj] = c
                        back[i + di][j + dj] = (di, dj)
    if best[n][m] == INF:
        return None
    out, i, j = [], n, m
    while i or j:
        di, dj = back[i][j]
        i, j = i - di, j - dj
        out.append((i, di, j, dj))
    return out[::-1], want


def word_spans(g2p, words, kept, groups):
    """-> ([(first kept index, last kept index, share start, share end) per printed word], how it was done).
    A share other than (0, 1) means several printed words were spoken as one and split its time by length.
    Printed tokens with no letter or digit (a lone dash) get no span of their own."""
    idx = [k for k, w in enumerate(words) if has_sound(w)]
    sounding = [words[k] for k in idx]
    spans = [None] * len(words)

    def span(gs):
        sound = [j for g in gs for j in g if kept[j] not in PUNCT] or [j for g in gs for j in g]
        return sound[0], sound[-1]

    if len(groups) == len(sounding):
        for k, g in zip(idx, groups):
            spans[k] = span([g]) + (0.0, 1.0)
        how = "one-to-one"
    else:
        paired = pair(g2p, sounding, kept, groups)
        if paired is None:
            return None, "failed"
        segs, want = paired
        for i, di, j, dj in segs:
            a, b = span(groups[j:j + dj])
            total, at = sum(want[i:i + di]), 0
            for k in range(di):
                spans[idx[i + k]] = (a, b, at / total, (at + want[i + k]) / total)
                at += want[i + k]
        how = "paired"
    last = None
    for k in range(len(words)):          # a lone dash sits at the end of the word before it
        if spans[k] is None:
            spans[k] = (last[1], last[1], 1.0, 1.0) if last else None
        else:
            last = spans[k]
    nxt = next((x for x in spans if x), None)
    spans = [x if x else (nxt[0], nxt[0], 0.0, 0.0) for x in spans]
    return spans, how


# ------------------------------------------------------------------ check (no audio)

def check(args):
    from misaki import espeak
    from passages import RECOMMENDED, spoken
    voc = vocab()
    os.makedirs(TIMING, exist_ok=True)
    for lang, ident in RECOMMENDED.items():
        g2p = espeak.EspeakG2P(language={"it": "it", "fr": "fr-fr", "es": "es"}[lang])
        text = json.load(open(os.path.join(ROOT, ".build", "lang-pilot", f"text-{ident}.json")))
        import phonemizer
        home = {"it": "it", "fr": "fr", "es": "es"}[lang]
        flags = phonemizer.backend.EspeakBackend(language={"it": "it", "fr": "fr-fr", "es": "es"}[lang], preserve_punctuation=True,
                                                 with_stress=True, language_switch="keep-flags")
        n = n_words = off = too_long = 0
        mism, dropped, long_words = [], collections.Counter(), collections.Counter()
        hows, merges, switched, tried = collections.Counter(), collections.Counter(), collections.Counter(), {}
        longest = 0
        started = time.time()
        for b in text["order"]:
            if args.books and b not in args.books:
                continue
            for c, verses in text["books"][b].items():
                for v, printed in verses:
                    sp = spoken(lang, printed)
                    words = sp.split(" ")
                    ps = g2p(sp)[0]
                    kept, groups = groups_of(ps, voc)
                    for ch in ps:
                        if ch not in voc:
                            dropped[ch] += 1
                    n += 1
                    n_words += len(words)
                    longest = max(longest, len(ps))
                    if len(ps) > LIMIT:
                        too_long += 1
                    spans, how = word_spans(g2p, words, kept, groups)
                    hows[how] += 1
                    if how != "one-to-one":
                        off += 1
                        if how == "paired":
                            sounding = [w for w in words if has_sound(w)]
                            for i, di, j, dj in pair(g2p, sounding, kept, groups)[0]:
                                if (di, dj) != (1, 1):
                                    merges[" ".join(re.sub(r"^\W+|\W+$", "", w).lower() for w in sounding[i:i + di]) + f" -> {dj}"] += 1
                        if len(mism) < 40:
                            mism.append({"ref": f"{b} {c}:{v}", "printed_words": len(words), "spoken_words": len(groups), "how": how, "text": sp, "phonemes": ps})
                    if len(groups) == len(words):
                        for w, g in zip(words, groups):
                            letters = sum(ch.isalpha() for ch in w)
                            sounds = sum(1 for j in g if kept[j] not in PUNCT and kept[j] not in "ˈˌː")
                            if letters and sounds > 1.8 * letters + 2:
                                long_words[re.sub(r"^\W+|\W+$", "", w)] += 1
                    # Words espeak decides are another language and reads by that language's rules.
                    flagged = flags.phonemize([sp])[0]
                    if "(" in flagged and re.search(r"\([a-z-]{2,6}\)", flagged):
                        for w in words:
                            core = re.sub(r"^\W+|\W+$", "", w)
                            if core and core.lower() not in tried:
                                tried[core.lower()] = bool(re.search(r"\((?!%s)[a-z-]{2,6}\)" % home, flags.phonemize([core])[0]))
                            if core and tried[core.lower()]:
                                switched[core.lower()] += 1
        res = {"text": ident, "verses": n, "words": n_words, "verses_not_one_to_one": off,
               "share_not_one_to_one": round(off / n, 5), "verses_over_510_phonemes": too_long, "longest_verse_phonemes": longest,
               "characters_the_model_drops": dict(dropped.most_common()),
               "words_spoken_much_longer_than_spelt": dict(long_words.most_common(60)),
               "words_spoken_much_longer_than_spelt_total": sum(long_words.values()),
               "how_words_were_paired": dict(hows),
               "words_run_together_by_the_phonemiser": dict(merges.most_common(40)),
               "words_run_together_total": sum(merges.values()),
               "words_read_as_another_language": dict(switched.most_common(200)),
               "words_read_as_another_language_total": sum(switched.values()),
               "mismatch_examples": mism}
        with open(os.path.join(TIMING, f"g2p-{lang}.json"), "w", encoding="utf-8") as fh:
            json.dump(res, fh, ensure_ascii=False, indent=1)
        print(f"{lang} {ident}: {n} verses, {n_words} words; pairing {dict(hows)}; over {LIMIT} phonemes {too_long}; "
              f"spelled-out suspects {sum(long_words.values())}; read as another language {sum(switched.values())} "
              f"({len(switched)} distinct); {time.time() - started:.0f}s", flush=True)


# ------------------------------------------------------------------ voices

def voices_for(prefix):
    from huggingface_hub import list_repo_files
    return sorted(os.path.basename(f)[:-3] for f in list_repo_files("hexgrad/Kokoro-82M")
                  if f.startswith("voices/" + prefix) and f.endswith(".pt"))


def voices(args):
    for lang in ("it", "fr", "es"):
        print(lang, voices_for(LANGS[lang][0]))


# ------------------------------------------------------------------ speak

def speak_verse(pipe, pack, voc, spoken_text):
    """-> (samples, [(start_s, end_s) per spoken word] or None, phonemes, exact)"""
    import numpy as np
    words = spoken_text.split(" ")
    audio, times, phon, exact, offset = [], [], [], True, 0.0
    for part_words, ps in split_long(pipe.g2p, words, voc):
        out = pipe.model(ps, pack[len(ps) - 1], 1.0, return_output=True)
        a = out.audio.detach().cpu().numpy().astype("float32")
        dur = out.pred_dur.tolist()
        kept, groups = groups_of(ps, voc)
        if len(dur) != len(kept) + 2 or abs(sum(dur) * 600 - len(a)) > 600:
            raise SystemExit(f"durations do not describe the audio: {len(dur)} durations, {len(kept)} characters, "
                             f"{sum(dur) * 600} vs {len(a)} samples")
        cum = [0]
        for d in dur:
            cum.append(cum[-1] + d)          # cum[i + 1] = frames before kept[i]; cum[i + 2] = frames through it
        spans, how = word_spans(pipe.g2p, part_words, kept, groups)
        if spans:
            exact = exact and how == "one-to-one"
            for a0, b0, f0, f1 in spans:
                t0, t1 = cum[a0 + 1] * FRAME, cum[b0 + 2] * FRAME
                times.append((offset + t0 + (t1 - t0) * f0, offset + t0 + (t1 - t0) * f1))
        else:
            exact = False
            total = len(a) / RATE
            times += [(offset + total * k / len(part_words), offset + total * (k + 1) / len(part_words)) for k in range(len(part_words))]
        audio.append(a)
        phon.append(ps)
        offset += len(a) / RATE
    return np.concatenate(audio), times, " ".join(phon), exact


def speak(args):
    import warnings
    warnings.filterwarnings("ignore")
    import numpy as np
    import soundfile as sf
    from kokoro import KPipeline
    voc = vocab()
    passages = json.load(open(os.path.join(SAMPLES, "passages.json")))
    work = args.work
    os.makedirs(work, exist_ok=True)
    report = []
    model = None
    for lang, entry in passages.items():
        if args.langs and lang not in args.langs:
            continue
        code, _, folder = LANGS[lang]
        pipe = KPipeline(lang_code=code, repo_id="hexgrad/Kokoro-82M", device=args.device, model=model or True)
        model = pipe.model
        if lang == "es-419":
            from misaki import espeak
            pipe.g2p = espeak.EspeakG2P(language="es-419")     # the pipeline's own choice is "es" (Castilian)
        os.makedirs(os.path.join(SAMPLES, folder), exist_ok=True)
        for voice in voices_for(code):
            pack = pipe.load_voice(voice).to(model.device)
            for name, verses in entry["passages"].items():
                stem = f"{voice}-{name}" + SUFFIX.get(lang, "")
                parts, out_verses, pos, exact_all = [], [], 0.0, True
                for i, vs in enumerate(verses):
                    samples, times, ps, exact = speak_verse(pipe, pack, voc, vs["spoken"])
                    exact_all = exact_all and exact
                    printed = vs["printed"].split(" ")
                    out_verses.append({"v": vs["v"], "start_ms": round(pos * 1000), "exact": exact, "phonemes": ps,
                                       "words": [[w, round((pos + s) * 1000), round((pos + e) * 1000)] for w, (s, e) in zip(printed, times)]})
                    gap = np.zeros(round((VERSE_GAP if i < len(verses) - 1 else 0.3) * RATE), dtype="float32")
                    parts += [samples, gap]
                    pos += (len(samples) + len(gap)) / RATE
                audio = np.concatenate(parts)
                wav = os.path.join(work, f"{folder}-{stem}.wav")
                sf.write(wav, audio, RATE, subtype="PCM_16")
                dst = os.path.join(SAMPLES, folder, stem + ".m4a")
                cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", wav, "-af", LOUDNESS, "-ar", "44100", "-ac", "1",
                       "-c:a", "aac_at", "-profile:a", "4", "-b:a", "32k", "-movflags", "+faststart", dst]
                done = subprocess.run(cmd, capture_output=True)
                if done.returncode != 0:
                    raise SystemExit(f"ffmpeg failed: {done.stderr.decode()[-400:]}")
                with open(os.path.join(SAMPLES, folder, stem + ".json"), "w", encoding="utf-8") as fh:
                    json.dump({"language": lang, "text": entry["text"], "voice": voice, "passage": name, "seconds": round(pos, 2),
                               "every_word_timed_from_model": exact_all, "verses": out_verses}, fh, ensure_ascii=False, indent=1)
                n_words = sum(len(v["words"]) for v in out_verses)
                n_chars = sum(len(vs["printed"]) for vs in verses)
                report.append({"language": lang, "voice": voice, "passage": name, "seconds": round(pos, 2), "words": n_words,
                               "chars": n_chars, "exact": exact_all, "file": os.path.relpath(dst, ROOT)})
                print(f"{lang} {voice} {name}: {pos:.1f}s, {n_words} words, every word timed: {exact_all}", flush=True)
    os.makedirs(TIMING, exist_ok=True)
    with open(os.path.join(TIMING, "samples.json"), "w", encoding="utf-8") as fh:
        json.dump(report, fh, ensure_ascii=False, indent=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("stage", choices=["voices", "check", "speak"])
    ap.add_argument("--device", default="mps")
    ap.add_argument("--langs", nargs="*")
    ap.add_argument("--books", nargs="*")
    ap.add_argument("--work", default=os.path.join(ROOT, ".build", "lang-pilot", "wav"))
    args = ap.parse_args()
    {"voices": voices, "check": check, "speak": speak}[args.stage](args)


if __name__ == "__main__":
    main()
