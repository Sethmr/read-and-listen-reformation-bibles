#!/usr/bin/env python3
"""Narrate one sibling edition with the Kokoro speech model, with a time for every printed word.

Kokoro's own pipeline returns word times only for English. Here they come from what the model
itself predicts, one duration per phoneme character: the phoneme string keeps the spaces between
words, so the durations between two spaces are one spoken word (the language pilot's method,
docs/lang-pilot/REPORT.md section 3; the grouping code is tools/lang_pilot/speak.py).

Three stages. The first needs no audio and is where a new language's spoken rules are worked out;
the other two are apart so pauses and loudness can change without speaking the Bible again:

  check     Phonemise every verse as it would be spoken (edition.json "spoken" rules applied) and
            report what a listener would trip on: verses whose spoken and printed words do not pair
            one to one (timed by the fallback), verses too long for one pass, words spoken far
            longer than they are spelt (the phonemiser is spelling out letters), and words the
            phonemiser reads by another language's rules (names, mostly). Fix them with "respell",
            "words" or "phonemes" in edition.json and run it again. About two minutes; no audio.
            Writes tools/reports/<id>/voice-check.json.

  speak     For each chapter, speak a heading (and the psalm title, if the chapter has one) and
            every verse, and store the raw audio plus, for every printed word, when it starts and
            ends. Resumable: a chapter whose spoken text has not changed is skipped, so the run can
            be stopped (Ctrl-C, or kill) and started again at any time.
            Writes data/voice/<id>/<voice>-<sounds>/raw/<ID>-<NNN>.flac and .json.

  assemble  Join heading and verses with pauses, write Editions/<id>/Bundle/Audio/<ID>-<NNN>.m4a
            and Editions/<id>/Bundle/timing-<ID>.json (docs/DATA_FORMAT.md, "Voice pack"), and
            check that every verse appears once, in order, with one time per printed word. A book
            gets a timing file only when every one of its chapters has been spoken.

  HF_HOME=$PWD/.build/tts/hf HF_HUB_OFFLINE=1 .build/tts/venv/bin/python -I tools/edition_voice.py reinavalera check
  HF_HOME=$PWD/.build/tts/hf HF_HUB_OFFLINE=1 .build/tts/venv/bin/python -I tools/edition_voice.py reinavalera speak --books JHN
  python3 -I tools/edition_voice.py reinavalera assemble --audio

check and speak need the Python environment in .build/tts (kokoro, misaki, torch, soundfile; README,
"Rebuild the voice pack") and the voice file in .build/tts/hf; assemble needs only ffmpeg.

speak is one process and holds about 3 GB. Before each chapter it reads how much memory the Mac
has free and waits while that is under --min-free-gb (default 12), so a long run steps aside for
a build instead of pushing the machine out of memory.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS)                                   # -I drops the script directory from the path
sys.path.insert(0, os.path.join(TOOLS, "lang_pilot"))
sys.dont_write_bytecode = True

from edition_common import ROOT, EditionError, bundle_dir, check, load  # noqa: E402

RATE = 24000
FRAME = 600 / RATE            # one predicted-duration unit, in seconds
LIMIT = 510                   # phoneme characters the model takes in one pass
VERSE_GAP = 0.40              # seconds of silence added between verses, as tools/build_voice.py
HEAD_GAP = 0.70               # after the spoken chapter heading
LOUDNESS = "loudnorm=I=-18:TP=-3:LRA=11"
NNBSP = " "
PUNCT = set(',.;:!?—…"()“”')


def variant(cfg):
    v = cfg["voice"]
    return f"{v['voice']}-{v['sounds']}"


def work_dir(cfg):
    return os.path.join(ROOT, "data", "voice", cfg["id"], variant(cfg))


def track_name(book_id, chapter):
    return f"{book_id}-{chapter:03d}"


def index(cfg):
    return json.load(open(os.path.join(bundle_dir(cfg["id"]), "bible-index.json"), encoding="utf-8"))["books"]


def book_text(cfg, book_id):
    return json.load(open(os.path.join(bundle_dir(cfg["id"]), f"bible-{book_id}.json"), encoding="utf-8"))["chapters"]


# ------------------------------------------------------------------ spoken form

def core_of(word):
    return re.sub(r"^\W+|\W+$", "", word)


def spoken_units(printed, rules):
    """One spoken string per printed word, in order. The page never changes; only what the voice
    is given does. Rules, from edition.json "spoken":

    respell   [pattern, replacement] regular expressions over the whole verse. Each must keep the
              number of words (checked).
    words     {"word": "respelling"}: a hand list, matched on the whole word without regard to
              capitals. A respelling may be more than one spoken word.
    Words printed all in capitals are spoken as ordinary words (the phonemiser would spell out
    their letters)."""
    s = printed.replace(NNBSP, "").replace("’", "'")
    n = len(s.split(" "))
    for pat, rep in rules.get("respell", []):
        s = re.sub(pat, rep, s)
    check(len(s.split(" ")) == n, f"a respell rule changed the number of words: {printed[:60]!r}")
    words_map = rules.get("words", {})
    out = []
    for w in s.split(" "):
        core = core_of(w)
        if core:
            new = core
            if core.lower() in words_map:
                new = words_map[core.lower()]
            elif len(core) >= 2 and core.isupper() and core.isalpha():
                new = core[0] + core[1:].lower()
            if new != core:
                at = w.index(core)
                w = w[:at] + new + w[at + len(core):]
        out.append(w)
    return out


def heading(cfg, book, chapter, n_chapters, title):
    sp = cfg["spoken"]
    name = cfg["books"][book["id"]].get("spoken") or book["name"]
    if book["id"] == "PSA":
        head = sp["headings"]["psalm"]
    elif n_chapters == 1:
        head = sp["headings"]["singleChapter"]
    else:
        head = sp["headings"]["chapter"]
    head = head.replace("{book}", name).replace("{n}", str(chapter))
    if title:
        head += " " + " ".join(spoken_units(title, sp))
        if head[-1] not in ".!?":
            head += "."
    return head


# ------------------------------------------------------------------ word times from phoneme durations

def has_sound(word):
    return any(ch.isalnum() for ch in word)


def split_long(g2p, units):
    """Split a verse's units into parts the model takes in one pass, breaking after punctuation."""
    ps = g2p(" ".join(units))[0]
    if len(ps) <= LIMIT or len(units) < 2:
        return [units]
    best = None
    for i in range(1, len(units)):
        if units[i - 1][-1] in ",;:.!?":
            if best is None or abs(i - len(units) / 2) < abs(best - len(units) / 2):
                best = i
    best = best or len(units) // 2
    return split_long(g2p, units[:best]) + split_long(g2p, units[best:])


def override_phonemes(ps, units, phonemes):
    """Put the hand-listed pronunciation in place of the phonemiser's for the words in
    edition.json "spoken.phonemes" ({"word": "phonemes"}). Only when the phoneme string has one
    run per spoken word, so the right run is known."""
    if not phonemes:
        return ps, 0
    pieces = [p for u in units for p in u.split(" ") if has_sound(p)]
    runs = ps.split(" ")
    if len(runs) != len(pieces):
        return ps, 0
    used = 0
    for i, piece in enumerate(pieces):
        ph = phonemes.get(core_of(piece).lower())
        if ph:
            run = runs[i]
            a = 0
            while a < len(run) and run[a] in PUNCT:
                a += 1
            b = len(run)
            while b > a and run[b - 1] in PUNCT:
                b -= 1
            runs[i] = run[:a] + ph + run[b:]
            used += 1
    return " ".join(runs), used


def unit_spans(g2p, units, kept, groups, speak_mod):
    """-> ([(first kept index, last kept index, share start, share end) per unit], how).
    A share other than (0, 1) means several printed words were spoken as one run and split its
    time between them by length."""
    idx = [k for k, u in enumerate(units) if has_sound(u)]
    spans = [None] * len(units)

    def span(gs):
        sound = [j for g in gs for j in g if kept[j] not in PUNCT] or [j for g in gs for j in g]
        return sound[0], sound[-1]

    counts = [sum(1 for p in units[k].split(" ") if has_sound(p)) for k in idx]
    if len(groups) == sum(counts):
        at = 0
        for k, n in zip(idx, counts):
            spans[k] = span(groups[at:at + n]) + (0.0, 1.0)
            at += n
        how = "one-to-one"
    else:
        paired = speak_mod.pair(g2p, [units[k] for k in idx], kept, groups)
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
    for k in range(len(units)):            # a lone dash sits at the end of the word before it
        if spans[k] is None:
            spans[k] = (last[1], last[1], 1.0, 1.0) if last else None
        else:
            last = spans[k]
    nxt = next((x for x in spans if x), None)
    if nxt is None:
        return None, "failed"
    return [x if x else (nxt[0], nxt[0], 0.0, 0.0) for x in spans], how


def speak_units(pipe, pack, voc, units, speed, phonemes, speak_mod):
    """-> (float32 samples, [(start_s, end_s) per unit], exact, overrides used)"""
    import numpy as np
    audio, times, exact, offset, used = [], [], True, 0.0, 0
    for part in split_long(pipe.g2p, units):
        ps = pipe.g2p(" ".join(part))[0]
        ps, n_used = override_phonemes(ps, part, phonemes)
        used += n_used
        check(len(ps) <= LIMIT, f"a passage is {len(ps)} phoneme characters after splitting; the model takes {LIMIT}")
        out = pipe.model(ps, pack[len(ps) - 1], speed, return_output=True)
        a = out.audio.detach().cpu().numpy().astype("float32")
        dur = out.pred_dur.tolist()
        kept, groups = speak_mod.groups_of(ps, voc)
        check(len(dur) == len(kept) + 2 and abs(sum(dur) * 600 - len(a)) <= 600,
              f"durations do not describe the audio: {len(dur)} durations, {len(kept)} characters")
        cum = [0]
        for d in dur:
            cum.append(cum[-1] + d)        # cum[i + 1] = frames before kept[i]; cum[i + 2] = frames through it
        spans, how = unit_spans(pipe.g2p, part, kept, groups, speak_mod)
        if spans:
            exact = exact and how == "one-to-one"
            for a0, b0, f0, f1 in spans:
                t0, t1 = cum[a0 + 1] * FRAME, cum[b0 + 2] * FRAME
                times.append((offset + t0 + (t1 - t0) * f0, offset + t0 + (t1 - t0) * f1))
        else:
            exact = False
            total = len(a) / RATE
            times += [(offset + total * k / len(part), offset + total * (k + 1) / len(part)) for k in range(len(part))]
        audio.append(a)
        offset += len(a) / RATE
    samples = np.concatenate(audio)
    total = len(samples) / RATE
    fixed, last = [], 0.0                  # never backwards, never past the end
    for s, e in times:
        s = min(max(s, last), total)
        e = min(max(e, s), total)
        fixed.append((s, e))
        last = s
    return samples, fixed, exact, used


def free_gb():
    try:
        total = int(subprocess.run(["sysctl", "-n", "hw.memsize"], capture_output=True, text=True).stdout) / 2 ** 30
        pct = int(subprocess.run(["sysctl", "-n", "kern.memorystatus_level"], capture_output=True, text=True).stdout)
        return total * pct / 100
    except Exception:
        return 1e9


def wait_for_memory(min_gb):
    told = False
    while free_gb() < min_gb:
        if not told:
            print(f"  {free_gb():.0f} GB free, under {min_gb}; waiting ({time.strftime('%H:%M')})", flush=True)
            told = True
        time.sleep(60)


# ------------------------------------------------------------------ check (no audio)

def check_stage(cfg, args):
    import collections
    import warnings
    warnings.filterwarnings("ignore")
    check(os.environ.get("HF_HOME"), "set HF_HOME=$PWD/.build/tts/hf (and HF_HUB_OFFLINE=1) so the model's vocabulary is read from this repo's cache")
    import phonemizer
    from misaki import espeak
    import speak as speak_mod
    from edition_common import reports_dir

    v, rules = cfg["voice"], cfg["spoken"]
    phonemes = rules.get("phonemes", {})
    voc = speak_mod.vocab()
    g2p = espeak.EspeakG2P(language=v["sounds"])
    flags = phonemizer.backend.EspeakBackend(language=v["sounds"], preserve_punctuation=True, with_stress=True,
                                             language_switch="keep-flags")
    home = v["sounds"].split("-")[0]
    n = n_words = too_long = longest = 0
    hows, merges, switched, long_words, dropped = (collections.Counter() for _ in range(5))
    tried, examples = {}, []
    started = time.time()
    for b in index(cfg):
        if args.books and b["id"] not in args.books:
            continue
        for ch in book_text(cfg, b["id"]):
            for vs in ch["verses"]:
                units = spoken_units(vs["o"], rules)
                text = " ".join(units)
                ps = g2p(text)[0]
                ps, _ = override_phonemes(ps, units, phonemes)
                kept, groups = speak_mod.groups_of(ps, voc)
                dropped.update(c for c in ps if c not in voc)
                n += 1
                n_words += len(units)
                longest = max(longest, len(ps))
                too_long += len(ps) > LIMIT
                spans, how = unit_spans(g2p, units, kept, groups, speak_mod)
                hows[how] += 1
                ref = f"{b['id']} {ch['n']}:{vs['n']}"
                if how != "one-to-one":
                    sounding = [u for u in units if has_sound(u)]
                    paired = speak_mod.pair(g2p, sounding, kept, groups) if how == "paired" else None
                    for i, di, j, dj in (paired[0] if paired else []):
                        if (di, dj) != (1, 1):
                            merges[" ".join(core_of(w).lower() for w in sounding[i:i + di]) + f" -> {dj}"] += 1
                    if len(examples) < 40:
                        examples.append({"ref": ref, "how": how, "printed_words": len(units), "spoken_runs": len(groups), "text": text, "phonemes": ps})
                elif len(groups) == len(units):
                    for w, g in zip(units, groups):
                        letters = sum(c.isalpha() for c in w)
                        sounds = sum(1 for j in g if kept[j] not in PUNCT and kept[j] not in "ˈˌː")
                        if letters and sounds > 1.8 * letters + 2:
                            long_words[core_of(w)] += 1
                flagged = flags.phonemize([text])[0]
                if re.search(r"\([a-z-]{2,6}\)", flagged):
                    for w in units:
                        core = core_of(w).lower()
                        if core and core not in tried:
                            tried[core] = bool(re.search(r"\((?!%s)[a-z-]{2,6}\)" % home, flags.phonemize([core])[0]))
                        if core and tried[core] and core not in phonemes:
                            switched[core] += 1
    res = {"edition": cfg["id"], "voice": variant(cfg), "verses": n, "words": n_words,
           "how_words_were_paired": dict(hows), "verses_over_%d_phonemes" % LIMIT: too_long, "longest_verse_phonemes": longest,
           "characters_the_model_drops": dict(dropped.most_common()),
           "words_spoken_much_longer_than_spelt_total": sum(long_words.values()),
           "words_spoken_much_longer_than_spelt": dict(long_words.most_common(100)),
           "words_run_together_total": sum(merges.values()),
           "words_run_together_by_the_phonemiser": dict(merges.most_common(60)),
           "words_read_as_another_language_total": sum(switched.values()),
           "words_read_as_another_language_distinct": len(switched),
           "words_read_as_another_language": dict(switched.most_common()),
           "not_one_to_one_examples": examples}
    out = os.path.join(reports_dir(cfg["id"]), "voice-check.json")
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(res, fh, ensure_ascii=False, indent=1)
    print(f"{n} verses, {n_words} words; pairing {dict(hows)}; over {LIMIT} phonemes {too_long} (split at punctuation when spoken); "
          f"spelt-out suspects {sum(long_words.values())}; read as another language {sum(switched.values())} "
          f"({len(switched)} distinct words); {time.time() - started:.0f}s. Details: {os.path.relpath(out, ROOT)}")


# ------------------------------------------------------------------ speak

def speak(cfg, args):
    import warnings
    warnings.filterwarnings("ignore")
    check(os.environ.get("HF_HOME"), "set HF_HOME=$PWD/.build/tts/hf (and HF_HUB_OFFLINE=1) so the model is read from this repo's cache")
    import numpy as np
    import soundfile as sf
    import torch
    from kokoro import KPipeline
    from misaki import espeak
    import speak as speak_mod              # tools/lang_pilot/speak.py: the grouping and pairing code

    v = cfg["voice"]
    rules = cfg["spoken"]
    phonemes = rules.get("phonemes", {})
    speed = float(v.get("speed", 1.0))
    out = os.path.join(work_dir(cfg), "raw")
    os.makedirs(out, exist_ok=True)
    voc = speak_mod.vocab()
    pipe = KPipeline(lang_code=v["langCode"], repo_id="hexgrad/Kokoro-82M", device=args.device, model=True)
    pipe.g2p = espeak.EspeakG2P(language=v["sounds"])       # stated, never the pipeline's own default
    pack = pipe.load_voice(v["voice"]).to(pipe.model.device)

    todo = []
    for b in index(cfg):
        if args.books and b["id"] not in args.books:
            continue
        chapters = book_text(cfg, b["id"])
        for ch in chapters:
            if args.chapters and ch["n"] not in args.chapters:
                continue
            todo.append((b, ch, len(chapters)))
    if args.reverse:
        todo.reverse()
    started, spoken_s, done, bad, skipped = time.time(), 0.0, 0, 0, 0
    for b, ch, n_ch in todo:
        name = track_name(b["id"], ch["n"])
        head = heading(cfg, b, ch["n"], n_ch, ch.get("t"))
        verses = [(vs["n"], spoken_units(vs["o"], rules)) for vs in ch["verses"]]
        used = sorted({core_of(p).lower() for _, units in verses for u in units for p in u.split(" ")} & set(phonemes))
        basis = [head, verses, v["voice"], v["sounds"], speed, [[w, phonemes[w]] for w in used]]
        digest = hashlib.sha256(json.dumps(basis, ensure_ascii=False).encode()).hexdigest()[:16]
        base = os.path.join(out, name)
        if not args.force and os.path.exists(base + ".json") and os.path.exists(base + ".flac"):
            try:
                if json.load(open(base + ".json"))["hash"] == digest:
                    skipped += 1
                    continue
            except Exception:
                pass
        wait_for_memory(args.min_free_gb)
        parts, segments = [], []
        samples, _, _, _ = speak_units(pipe, pack, voc, head.split(" "), speed, phonemes, speak_mod)
        parts.append(samples)
        segments.append({"v": 0, "samples": len(samples), "words": []})
        for verse_n, units in verses:
            samples, timed, ok, _ = speak_units(pipe, pack, voc, units, speed, phonemes, speak_mod)
            if not ok:
                bad += 1
            parts.append(samples)
            segments.append({"v": verse_n, "samples": len(samples), "ok": ok,
                             "words": [[round(s * 1000), round(e * 1000)] for s, e in timed]})
        audio = np.concatenate(parts)
        tmp = os.path.join(out, f"{name}.{os.getpid()}.part.flac")
        sf.write(tmp, audio, RATE, subtype="PCM_16")
        os.replace(tmp, base + ".flac")
        with open(base + f".{os.getpid()}.part.json", "w") as fh:
            json.dump({"track": name, "voice": variant(cfg), "hash": digest, "heading": head, "segments": segments}, fh, separators=(",", ":"))
        os.replace(base + f".{os.getpid()}.part.json", base + ".json")
        done += 1
        spoken_s += len(audio) / RATE
        if args.device == "mps" and done % 20 == 0:
            torch.mps.empty_cache()
        if done % 10 == 0 or done == 1:
            el = time.time() - started
            print(f"{name}: {done} chapters, {spoken_s / 3600:.2f} h of audio in {el / 60:.1f} min "
                  f"({spoken_s / el:.1f}x), {bad} verses timed by the fallback", flush=True)
    el = time.time() - started
    print(f"speak finished: {done} chapters spoken ({skipped} already current), {spoken_s / 3600:.2f} h of audio in "
          f"{el / 60:.1f} min, {bad} verses timed by the fallback", flush=True)


# ------------------------------------------------------------------ assemble

def assemble(cfg, args):
    raw = os.path.join(work_dir(cfg), "raw")
    res = bundle_dir(cfg["id"])
    audio_out = args.audio_dir or os.path.join(res, "Audio")
    os.makedirs(audio_out, exist_ok=True)
    total_ms = n_tracks = n_verses = spread = encoded = complete = 0
    partial = []
    for b in index(cfg):
        if args.books and b["id"] not in args.books:
            continue
        text = book_text(cfg, b["id"])
        tracks = []
        for ch in text:
            name = track_name(b["id"], ch["n"])
            if not (os.path.exists(os.path.join(raw, name + ".json")) and os.path.exists(os.path.join(raw, name + ".flac"))):
                continue
            meta = json.load(open(os.path.join(raw, name + ".json")))
            segs = meta["segments"]
            want = [(v["n"], len(v["o"].split(" "))) for v in ch["verses"]]
            got = [(s["v"], len(s["words"])) for s in segs[1:]]
            check(want == got, f"{name}: verses or word counts differ from the text; speak it again")
            cursor, pos, verses = 0, 0.0, []
            for i, s in enumerate(segs):
                dur = s["samples"] / RATE
                if s["v"]:
                    base = round(pos * 1000)
                    words = []
                    for a, e in s["words"]:
                        words += [base + a, base + e]
                    check(not any(y < x for x, y in zip(words, words[1:])), f"{name} verse {s['v']}: word times run backwards")
                    verses.append([ch["n"], s["v"], base, words])
                    spread += 0 if s.get("ok", True) else 1
                cursor += s["samples"]
                pos += dur + round((HEAD_GAP if i == 0 else VERSE_GAP if i < len(segs) - 1 else 0.3) * RATE) / RATE
            ms = round(pos * 1000)
            check(not any(y[2] < x[2] for x, y in zip(verses, verses[1:])), f"{name}: verse starts run backwards")
            tracks.append({"file": name, "ms": ms, "verses": verses})
            total_ms += ms
            n_tracks += 1
            n_verses += len(verses)
            stamp = os.path.join(work_dir(cfg), "assembled", name + ".txt")
            want_stamp = f"{meta['hash']} {VERSE_GAP} {HEAD_GAP} {LOUDNESS}"
            dst = os.path.join(audio_out, name + ".m4a")
            built = os.path.exists(stamp) and open(stamp).read() == want_stamp and os.path.exists(dst)
            if args.audio and not built:
                # Decode to raw samples, put the pauses in as exact runs of silence, encode.
                pcm = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", os.path.join(raw, name + ".flac"),
                                      "-f", "s16le", "-ac", "1", "-ar", str(RATE), "-"], capture_output=True)
                check(pcm.returncode == 0 and len(pcm.stdout) == 2 * cursor,
                      f"{name}: raw audio is {len(pcm.stdout) // 2} samples, expected {cursor}")
                out, at = bytearray(), 0
                for i, s in enumerate(segs):
                    pad = HEAD_GAP if i == 0 else VERSE_GAP if i < len(segs) - 1 else 0.3
                    out += pcm.stdout[2 * at: 2 * (at + s["samples"])]
                    out += bytes(2 * round(pad * RATE))
                    at += s["samples"]
                cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1",
                       "-i", "-", "-af", LOUDNESS, "-ar", "44100", "-ac", "1",
                       "-c:a", "aac_at", "-profile:a", "4", "-b:a", "32k", "-movflags", "+faststart", dst]
                done = subprocess.run(cmd, input=bytes(out), capture_output=True)
                check(done.returncode == 0, f"{name}: ffmpeg failed: {done.stderr.decode()[-400:]}")
                os.makedirs(os.path.dirname(stamp), exist_ok=True)
                with open(stamp, "w") as fh:
                    fh.write(want_stamp)
                encoded += 1
        timing = os.path.join(res, f"timing-{b['id']}.json")
        if len(text) == len(tracks):
            with open(timing, "w") as fh:
                json.dump({"id": b["id"], "voice": f"kokoro-{cfg['voice']['voice']}", "tracks": tracks}, fh, separators=(",", ":"))
            complete += 1
        else:
            if tracks:
                partial.append(f"{b['id']} {len(tracks)}/{len(text)}")
            if os.path.exists(timing) and not args.books:
                os.remove(timing)             # a book that is no longer wholly spoken must not claim a voice
    print(f"assembled {n_verses} verses across {n_tracks} tracks ({total_ms / 3.6e6:.2f} h); {complete} books complete; "
          f"{spread} verses timed by the fallback; {encoded} tracks encoded")
    if partial:
        print("books spoken in part (no timing file written): " + ", ".join(partial))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("edition")
    ap.add_argument("stage", choices=["check", "speak", "assemble"])
    ap.add_argument("--device", default="mps")
    ap.add_argument("--books", nargs="*")
    ap.add_argument("--chapters", nargs="*", type=int)
    ap.add_argument("--reverse", action="store_true", help="speak from the last chapter backwards")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--min-free-gb", type=float, default=12, help="speak: wait while the Mac has less memory free than this")
    ap.add_argument("--audio", action="store_true", help="assemble: also write the .m4a files")
    ap.add_argument("--audio-dir")
    args = ap.parse_args()
    try:
        cfg = load(args.edition)
        {"check": check_stage, "speak": speak, "assemble": assemble}[args.stage](cfg, args)
    except EditionError as exc:
        sys.exit(f"edition_voice: FAILED: {exc}")


if __name__ == "__main__":
    main()
