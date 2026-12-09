#!/usr/bin/env python3
"""Generate a narration of the whole text with the Kokoro speech model, with exact word timings.

Two stages, so pauses and loudness can change without speaking the Bible again:

  speak     For each chapter, speak a heading and every verse (the spoken respelling written by
            tools/spoken_text.py) and store the raw audio plus, for every printed word, when it
            starts and ends. Timings are the model's own durations, not a guess. Resumable: a
            chapter whose spoken text has not changed is skipped.
            Writes data/voice/<voice>/raw/<ID>-<NNN>.flac and .json.

  assemble  Join heading and verses with pauses, write Geneva/Resources/Audio/<ID>-<NNN>.m4a
            and Geneva/Resources/timing-<ID>.json (docs/DATA_FORMAT.md, "Voice pack"), and check
            that every verse appears once, in order, with one timing per printed word.

speak needs the Python environment in .build/tts (kokoro, torch); assemble needs only ffmpeg.

  .build/tts/venv/bin/python tools/build_voice.py speak --voice am_michael
  python3 -I tools/build_voice.py assemble --voice am_michael
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Geneva", "Resources")
SPOKEN = os.path.join(ROOT, "data", "voice", "spoken")
RATE = 24000
VERSE_GAP = 0.40      # seconds of silence added between verses (the model adds about 0.5 more)
HEAD_GAP = 0.70       # after the spoken chapter heading
LOUDNESS = "loudnorm=I=-18:TP=-3:LRA=11"     # the level of the comparison clips the voice was chosen from


def books():
    return json.load(open(os.path.join(RES, "bible-index.json")))["books"]


ORDINALS = {"1": "First", "2": "Second", "3": "Third"}


def heading(book, chapter, chapters):
    first, _, rest = book["name"].partition(" ")
    book = dict(book, name=f"{ORDINALS[first]} {rest}") if first in ORDINALS else book
    if book["id"] == "PSA":
        return f"Psalm {chapter}."
    if chapters == 1:
        return f"{book['name']}."
    return f"{book['name']}, chapter {chapter}."


PHONEMES = os.path.join(ROOT, "tools", "spoken_phonemes.json")
WORD = re.compile(r"^([^A-Za-z]*)([A-Za-z][A-Za-z'\-]*?)(['’]s)?([^A-Za-z]*)$")


def name_rules(pipe, spoken_books):
    """Pronunciations for names the engine would guess at. The hand list wins; for the rest two
    rules cover what an English guesser gets wrong in Hebrew names: "ch" is k, "g" is hard."""
    hand = {k: v for k, v in json.load(open(PHONEMES)).items() if not k.startswith("_")}
    seen, lower = {}, set()
    for chapters in spoken_books:
        for ch in chapters:
            for _, words in ch["verses"]:
                for i, w in enumerate(words):
                    for piece in w.split(" "):
                        m = WORD.match(piece)
                        if not m:
                            continue
                        core = m.group(2)
                        if core[0].isupper() and i > 0:
                            seen[core.lower()] = core
                        elif core[0].islower():
                            lower.add(core)
    pron = dict(hand)
    for low, core in seen.items():
        if low in pron or low in lower:
            continue                      # an ordinary word that is sometimes capitalised
        _, toks = pipe.g2p(core)
        if not toks or len(toks) != 1 or (getattr(toks[0], "rating", 4) or 0) > 2:
            continue                      # the engine knows this word
        ph = toks[0].phonemes or ""
        fixed = ph
        if "ch" in low:
            fixed = fixed.replace("ʧ", "k")
        if "g" in low and "j" not in low and "dg" not in low:
            fixed = fixed.replace("ʤ", "ɡ")
        if fixed != ph:
            pron[low] = fixed
    return pron


def mark(word, pron):
    """One printed word's spoken form with pronunciation marks where the list has one."""
    out, used = [], []
    for piece in word.split(" "):
        m = WORD.match(piece)
        ph = pron.get(m.group(2).lower()) if m and m.group(2)[0].isupper() else None
        if ph:
            pre, core, poss, post = m.group(1), m.group(2), m.group(3), m.group(4)
            tail = ("ᵻz" if ph[-1] in "szʃʒʧʤ" else "s" if ph[-1] in "ptkfθ" else "z") if poss else ""
            out.append(f"{pre}[{core}{poss or ''}](/{ph}{tail}/){post}")
            used.append([core.lower() + (poss or ""), ph + tail])
        else:
            out.append(piece)
    return " ".join(out), used


def raw_dir(voice):
    return os.path.join(ROOT, "data", "voice", voice, "raw")


def track_name(book_id, chapter):
    return f"{book_id}-{chapter:03d}"


# ------------------------------------------------------------------ speak

def group_words(tokens, pieces_per_word, offset):
    """Model tokens -> one (start, end) in seconds per printed word, or None if they do not line
    up. A printed word is one or more space-separated spoken pieces; a piece is one or more
    tokens (the tokenizer splits punctuation and hyphens off)."""
    pieces, cur = [], []
    for tk in tokens:
        cur.append(tk)
        if tk.whitespace:
            pieces.append(cur)
            cur = []
    if cur:
        pieces.append(cur)
    if len(pieces) != sum(pieces_per_word):
        return None
    out, i = [], 0
    for n in pieces_per_word:
        toks = [tk for piece in pieces[i:i + n] for tk in piece]
        i += n
        starts = [tk.start_ts for tk in toks if tk.start_ts is not None and any(ch.isalnum() for ch in tk.text)]
        ends = [tk.end_ts for tk in toks if tk.end_ts is not None and any(ch.isalnum() for ch in tk.text)]
        out.append((offset + min(starts), offset + max(ends)) if starts and ends else None)
    return out


def speak_text(pipe, voice, text, pieces_per_word):
    """Returns (float32 samples, [(start, end) or None per word], lined_up)."""
    import numpy as np
    audio, tokens_all, offset, words, ok = [], [], 0.0, [], True
    chunks = list(pipe(text, voice=voice, speed=1.0, split_pattern=None))
    # The pipeline may split a long verse into several chunks; timings restart in each.
    flat = []
    for r in chunks:
        a = r.audio.detach().cpu().numpy().astype("float32")
        for tk in (r.tokens or []):
            if tk.start_ts is not None:
                tk.start_ts += offset
            if tk.end_ts is not None:
                tk.end_ts += offset
            flat.append(tk)
        audio.append(a)
        offset += len(a) / RATE
    samples = np.concatenate(audio) if audio else np.zeros(0, dtype="float32")
    words = group_words(flat, pieces_per_word, 0.0)
    total = len(samples) / RATE
    if words is None or any(w is None for w in words):
        ok = words is not None
        # Spread missing words evenly between their timed neighbours (or over the whole verse).
        n = len(pieces_per_word)
        words = words or [None] * n
        known = [(-1, 0.0, 0.0)] + [(i, w[0], w[1]) for i, w in enumerate(words) if w] + [(n, total, total)]
        for (i0, _, e0), (i1, s1, _) in zip(known, known[1:]):
            gap = i1 - i0 - 1
            for k in range(gap):
                a = e0 + (s1 - e0) * k / gap
                b = e0 + (s1 - e0) * (k + 1) / gap
                words[i0 + 1 + k] = (a, b)
    # Never backwards, never past the end.
    last = 0.0
    fixed = []
    for s, e in words:
        s = min(max(s, last), total)
        e = min(max(e, s), total)
        fixed.append((s, e))
        last = s
    return samples, fixed, ok


def speak(args):
    import warnings
    warnings.filterwarnings("ignore")
    import soundfile as sf
    from kokoro import KPipeline
    if args.threads:
        import torch
        torch.set_num_threads(args.threads)
    out = args.out or raw_dir(args.voice)
    os.makedirs(out, exist_ok=True)
    pipe = KPipeline(lang_code=args.voice[0], repo_id="hexgrad/Kokoro-82M", device=args.device)
    todo, all_spoken = [], []
    for b in books():
        spoken = json.load(open(os.path.join(SPOKEN, f"{b['id']}.json")))["chapters"]
        all_spoken.append(spoken)
        if args.books and b["id"] not in args.books:
            continue
        for ch in spoken:
            if args.chapters and ch["n"] not in args.chapters:
                continue
            todo.append((b, ch, len(spoken)))
    cache = os.path.join(ROOT, "data", "voice", args.voice, "names.json")
    if args.names == "build" or not os.path.exists(cache):
        pron = name_rules(pipe, all_spoken)
        with open(cache + f".{os.getpid()}", "w") as fh:
            json.dump(pron, fh, ensure_ascii=False, indent=0, sort_keys=True)
        os.replace(cache + f".{os.getpid()}", cache)
        print(f"{len(pron)} names have a set pronunciation", flush=True)
    pron = json.load(open(cache))
    if args.names == "build":
        return
    if args.reverse:
        todo.reverse()
    if args.shard:
        k, n = (int(x) for x in args.shard.split("/"))
        todo = [t for i, t in enumerate(todo) if i % n == k]
    started, spoken_s, done, bad = time.time(), 0.0, 0, 0
    for b, ch, n_ch in todo:
        name = track_name(b["id"], ch["n"])
        head = heading(b, ch["n"], n_ch)
        texts, marks = [], []
        for verse_n, words in ch["verses"]:
            marked = [mark(w, pron) for w in words]
            texts.append(" ".join(t for t, _ in marked))
            marks += [u for _, used in marked for u in used]
        # Chapters with no marked name keep the digest they were first spoken under.
        basis = [head, ch["verses"]] + ([sorted(set(map(tuple, marks)))] if marks else [])
        digest = hashlib.sha256(json.dumps(basis, ensure_ascii=False).encode()).hexdigest()[:16]
        meta_path = os.path.join(out, name + ".json")
        current = [os.path.join(d, name) for d in ([out, raw_dir(args.voice)] if args.out else [out])]
        fresh = False
        for base in current:
            if not args.force and os.path.exists(base + ".json") and os.path.exists(base + ".flac"):
                try:
                    fresh = fresh or json.load(open(base + ".json"))["hash"] == digest
                except Exception:
                    pass
        if fresh:
            continue
        import numpy as np
        parts, segments = [], []
        samples, _, _ = speak_text(pipe, args.voice, head, [len(head.split(" "))])
        parts.append(samples)
        segments.append({"v": 0, "samples": len(samples), "words": []})
        for (verse_n, words), text in zip(ch["verses"], texts):
            pieces = [len(w.split(" ")) for w in words]
            samples, timed, ok = speak_text(pipe, args.voice, text, pieces)
            if not ok:
                bad += 1
                print(f"  not lined up, spread evenly: {name} verse {verse_n}", flush=True)
            parts.append(samples)
            segments.append({"v": verse_n, "samples": len(samples), "ok": ok,
                             "words": [[round(s * 1000), round(e * 1000)] for s, e in timed]})
        audio = np.concatenate(parts)
        tmp = os.path.join(out, f"{name}.{os.getpid()}.part.flac")
        sf.write(tmp, audio, RATE, subtype="PCM_16")
        os.replace(tmp, os.path.join(out, name + ".flac"))
        with open(meta_path, "w") as fh:
            json.dump({"track": name, "voice": args.voice, "hash": digest, "segments": segments}, fh, separators=(",", ":"))
        done += 1
        spoken_s += len(audio) / RATE
        if done % 10 == 0 or done == 1:
            el = time.time() - started
            print(f"{name}: {done} chapters, {spoken_s / 3600:.2f} h of audio in {el / 60:.1f} min "
                  f"({spoken_s / el:.1f}x), {bad} verses not lined up", flush=True)
    print(f"speak finished: {done} chapters spoken, {spoken_s / 3600:.2f} h, {bad} verses not lined up", flush=True)


# ------------------------------------------------------------------ assemble

def assemble(args):
    raw = raw_dir(args.voice)
    audio_out = os.path.join(RES, "Audio") if not args.audio_dir else args.audio_dir
    os.makedirs(audio_out, exist_ok=True)
    total_ms = n_tracks = n_verses = spread = encoded = 0
    for b in books():
        if args.books and b["id"] not in args.books:
            continue
        text = json.load(open(os.path.join(RES, f"bible-{b['id']}.json")))["chapters"]
        tracks = []
        for ch in text:
            if args.chapters and ch["n"] not in args.chapters:
                continue
            name = track_name(b["id"], ch["n"])
            meta = json.load(open(os.path.join(raw, name + ".json")))
            segs = meta["segments"]
            want = [(v["n"], len(v.get("m", v["o"]).split(" "))) for v in ch["verses"]]
            got = [(s["v"], len(s["words"])) for s in segs[1:]]
            if want != got:
                sys.exit(f"{name}: verses or word counts differ from the text")
            # Lay the segments out with pauses; build the ffmpeg filter that inserts them.
            cursor, pos, verses, cuts = 0, 0.0, [], []
            for i, s in enumerate(segs):
                dur = s["samples"] / RATE
                cuts.append((cursor / RATE, dur))
                if s["v"]:
                    base = round(pos * 1000)
                    words = []
                    for a, e in s["words"]:
                        words += [base + a, base + e]
                    if any(y < x for x, y in zip(words, words[1:])):
                        sys.exit(f"{name} verse {s['v']}: word times run backwards")
                    verses.append([ch["n"], s["v"], base, words])
                    spread += 0 if s.get("ok", True) else 1
                cursor += s["samples"]
                pos += dur + round((HEAD_GAP if i == 0 else VERSE_GAP if i < len(segs) - 1 else 0.3) * RATE) / RATE
            ms = round(pos * 1000)
            if any(b2[2] < a2[2] for a2, b2 in zip(verses, verses[1:])):
                sys.exit(f"{name}: verse starts run backwards")
            tracks.append({"file": name, "ms": ms, "verses": verses})
            total_ms += ms
            n_tracks += 1
            n_verses += len(verses)
            stamp = os.path.join(ROOT, "data", "voice", args.voice, "assembled", name + ".txt")
            want_stamp = f"{meta['hash']} {VERSE_GAP} {HEAD_GAP} {LOUDNESS}"
            built = os.path.exists(stamp) and open(stamp).read() == want_stamp \
                and os.path.exists(os.path.join(audio_out, name + ".m4a"))
            if args.audio and not built:
                dst = os.path.join(audio_out, name + ".m4a")
                # Decode to raw samples, put the pauses in as exact runs of silence, encode.
                pcm = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", os.path.join(raw, name + ".flac"),
                                      "-f", "s16le", "-ac", "1", "-ar", str(RATE), "-"], capture_output=True)
                if pcm.returncode != 0 or len(pcm.stdout) != 2 * cursor:
                    sys.exit(f"{name}: raw audio is {len(pcm.stdout) // 2} samples, expected {cursor}")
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
                if done.returncode != 0:
                    sys.exit(f"{name}: ffmpeg failed: {done.stderr.decode()[-400:]}")
                os.makedirs(os.path.dirname(stamp), exist_ok=True)
                with open(stamp, "w") as fh:
                    fh.write(want_stamp)
                encoded += 1
        if len(text) == len(tracks):
            with open(os.path.join(RES, f"timing-{b['id']}.json"), "w") as fh:
                json.dump({"id": b["id"], "voice": f"kokoro-{args.voice}", "tracks": tracks}, fh, separators=(",", ":"))
        print(f"{b['id']}: {len(tracks)} tracks", flush=True)
    print(f"assembled {n_verses} verses across {n_tracks} tracks ({total_ms / 3.6e6:.1f} h); "
          f"{spread} verses with evenly spread word times; {encoded} tracks encoded")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("stage", choices=["speak", "assemble"])
    ap.add_argument("--voice", default="am_michael")
    ap.add_argument("--device", default="mps")
    ap.add_argument("--books", nargs="*")
    ap.add_argument("--chapters", nargs="*", type=int)
    ap.add_argument("--shard", help="k/n: speak only every n-th chapter starting at k (to run n processes)")
    ap.add_argument("--reverse", action="store_true", help="speak from the last chapter backwards")
    ap.add_argument("--out", help="speak: write changed chapters here instead of the raw folder")
    ap.add_argument("--names", choices=["build"], help="speak: only rebuild the name pronunciation cache")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--threads", type=int, default=0, help="speak on cpu: threads for this process")
    ap.add_argument("--audio", action="store_true", help="assemble: also write the .m4a files")
    ap.add_argument("--audio-dir")
    args = ap.parse_args()
    (speak if args.stage == "speak" else assemble)(args)


if __name__ == "__main__":
    main()
