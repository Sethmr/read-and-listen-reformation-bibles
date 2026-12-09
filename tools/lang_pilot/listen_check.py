#!/usr/bin/env python3
"""Check the samples without a human ear, two ways, and write docs/lang-pilot/timing/listen-check.json.

  python3 tools/lang_pilot/listen_check.py          (system python: needs mlx_whisper, already on this Mac)

1. Silence. The samples put 0.4 s of true silence between verses, so where sound starts and stops
   around each gap is known exactly from the waveform. The first word of every verse should start
   there and the last should end there. This measures the word times against the audio itself.
2. A second listener. Whisper (large-v3-turbo, run locally) transcribes each sample with its own word
   times. Words it writes down differently from the printed text are candidates for words the voice
   got wrong; the gap between its word starts and ours is a second, rougher, check of the timing.
   Whisper guesses toward ordinary modern words, so it can both miss a mispronunciation and "hear"
   a modern word where an old one was said correctly. It is a pointer for a native listener, not a verdict.
"""
import difflib
import glob
import json
import os
import re
import statistics
import subprocess
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SAMPLES = os.path.join(ROOT, "docs", "lang-pilot", "samples")
WAV = os.path.join(ROOT, ".build", "lang-pilot", "wav")
OUT = os.path.join(ROOT, "docs", "lang-pilot", "timing", "listen-check.json")
RATE = 24000
MODEL = "mlx-community/whisper-large-v3-turbo"


def norm(w):
    w = unicodedata.normalize("NFD", w.lower().replace("ſ", "s"))
    return "".join(ch for ch in w if ch.isalnum())


def pcm(path):
    raw = subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-i", path, "-f", "s16le", "-ac", "1", "-ar", str(RATE), "-"],
                         capture_output=True, check=True).stdout
    import array
    a = array.array("h")
    a.frombytes(raw)
    return a


def edges(samples, lo_ms, hi_ms, threshold=200):
    """First and last moment (ms) in [lo, hi) where a 5 ms window's peak passes the threshold."""
    win = RATE // 200
    first = last = None
    for start in range(int(lo_ms * RATE / 1000), min(int(hi_ms * RATE / 1000), len(samples)), win):
        if max(abs(x) for x in samples[start:start + win] or [0]) > threshold:
            if first is None:
                first = start
            last = start + win
    return (first * 1000 / RATE if first is not None else None, last * 1000 / RATE if last is not None else None)


def main():
    import mlx_whisper
    os.environ.setdefault("HF_HUB_OFFLINE", "1")
    out = []
    for meta_path in sorted(glob.glob(os.path.join(SAMPLES, "*", "*.json"))):
        meta = json.load(open(meta_path))
        folder = os.path.basename(os.path.dirname(meta_path))
        stem = os.path.basename(meta_path)[:-5]
        samples = pcm(os.path.join(WAV, f"{folder}-{stem}.wav"))
        # ---- 1. silence edges per verse
        starts, ends = [], []
        verses = meta["verses"]
        for i, v in enumerate(verses):
            lo = v["start_ms"]
            hi = verses[i + 1]["start_ms"] if i + 1 < len(verses) else len(samples) * 1000 / RATE
            first, last = edges(samples, lo, hi)
            starts.append(v["words"][0][1] - first)
            ends.append(v["words"][-1][2] - last)
        # ---- 2. Whisper
        lang = meta["language"][:2]
        res = mlx_whisper.transcribe(os.path.join(SAMPLES, folder, stem + ".m4a"), path_or_hf_repo=MODEL, language=lang,
                                     word_timestamps=True, condition_on_previous_text=False, verbose=None)
        heard = [(w["word"].strip(), round(w["start"] * 1000), round(w["end"] * 1000)) for seg in res["segments"] for w in seg.get("words", [])]
        printed = [(w, s, e, v["v"]) for v in verses for w, s, e in v["words"]]
        a = [norm(w[0]) for w in printed]
        b = [norm(w[0]) for w in heard]
        # Whisper may write "l'Eternel" as one word or two; compare on a letter stream but report by word.
        sm = difflib.SequenceMatcher(None, a, b, autojunk=False)
        diffs, gaps = [], []
        for tag, i1, i2, j1, j2 in sm.get_opcodes():
            if tag == "equal":
                gaps += [printed[i1 + k][1] - heard[j1 + k][1] for k in range(i2 - i1)]
            elif "".join(a[i1:i2]) != "".join(b[j1:j2]):
                diffs.append({"verse": printed[i1][3] if i1 < len(printed) else None,
                              "printed": " ".join(w[0] for w in printed[i1:i2]), "heard": " ".join(w[0] for w in heard[j1:j2])})
        absgaps = sorted(abs(g) for g in gaps)
        entry = {
            "file": f"{folder}/{stem}.m4a", "language": meta["language"], "voice": meta["voice"], "passage": meta["passage"],
            "words": len(printed), "every_word_timed_from_model": meta["every_word_timed_from_model"],
            "verse_first_word_start_minus_sound_start_ms": [round(x) for x in starts],
            "verse_last_word_end_minus_sound_end_ms": [round(x) for x in ends],
            "whisper_words_matched": len(gaps), "whisper_heard_differently": diffs,
            "start_minus_whisper_start_ms": {"median": round(statistics.median(gaps)) if gaps else None,
                                             "median_abs": round(statistics.median(absgaps)) if gaps else None,
                                             "p90_abs": absgaps[int(len(absgaps) * 0.9)] if gaps else None,
                                             "over_250ms": sum(1 for g in absgaps if g > 250)},
            "whisper_text": res["text"].strip(),
        }
        out.append(entry)
        print(f"{entry['file']}: starts {entry['verse_first_word_start_minus_sound_start_ms']} ends {entry['verse_last_word_end_minus_sound_end_ms']}; "
              f"whisper matched {len(gaps)}/{len(printed)}, median |gap| {entry['start_minus_whisper_start_ms']['median_abs']} ms, "
              f"p90 {entry['start_minus_whisper_start_ms']['p90_abs']} ms; heard differently: "
              + "; ".join(f"{d['printed']} -> {d['heard']}" for d in diffs), flush=True)
    with open(OUT, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
