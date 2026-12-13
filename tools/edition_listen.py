#!/usr/bin/env python3
"""A second listener for an edition's finished narration (docs/SIBLINGS.md, "The full narration run").

  python3 tools/edition_listen.py <id>                    one chapter of every book
  python3 tools/edition_listen.py <id> --per-book 3       three of every book
  python3 tools/edition_listen.py <id> --tracks GEN-001 PSA-119

Needs mlx_whisper and its large-v3-turbo model, both already on this Mac (the python3 that has
them is /Library/Frameworks/Python.framework/Versions/3.11/bin/python3). No network.

Whisper, run locally, writes down what it hears in each chosen chapter of
Editions/<id>/Bundle/Audio with its own word times. Two things come out, in
tools/reports/<id>/listen-check.json (listen-check-tracks.json when --tracks names the chapters):

1. Words it wrote down differently from the printed text. These are candidates for words the voice
   said wrongly, for a native listener to hear. Whisper guesses toward ordinary modern words, so
   it both misses mispronunciations and "hears" a modern word where an old one was said correctly:
   an old spelling or an old name on this list is usually Whisper's doing, not the voice's.
   The most frequent pairs across the sample are listed first.
   Whisper also skips a stretch of a long recording now and then, most often where a phrase is
   repeated (the six woes of Luke 11). So a run of eight or more printed words it did not write
   down is cut out of the file and heard again on its own before it is reported.
2. The gap between its word starts and the app's, on the words both agree on. Whisper's own times
   are rough (tens of milliseconds), so this only catches a chapter whose marking has drifted.

The chapters are picked by a fixed rule from the edition's id, so a second run hears the same ones.
"""
import argparse
import collections
import difflib
import hashlib
import json
import os
import statistics
import subprocess
import sys
import tempfile
import time
import unicodedata

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from edition_common import ROOT, EditionError, bundle_dir, check, load, reports_dir  # noqa: E402

MODEL = "mlx-community/whisper-large-v3-turbo"
DRIFT_MS = 400          # a chapter whose 90th-percentile gap passes this is reported as drifting
AGAIN = 8               # a run of this many printed words heard differently is heard a second time alone


def norm(word):
    word = unicodedata.normalize("NFD", word.lower().replace("ſ", "s"))
    return "".join(ch for ch in word if ch.isalnum())


def pick(ident, book_id, n_chapters, per_book):
    """The same chapters on every run: ordered by a hash of the edition, the book and the number."""
    order = sorted(range(1, n_chapters + 1),
                   key=lambda c: hashlib.sha1(f"{ident}:{book_id}:{c}".encode()).hexdigest())
    return sorted(order[:per_book])


def printed_words(bundle, book_id, track):
    """[(word, start_ms, verse)] for one track, from the Bible file and the timing file."""
    chapters = json.load(open(os.path.join(bundle, f"bible-{book_id}.json"), encoding="utf-8"))["chapters"]
    # Words are split on plain spaces only, as the app and assemble do: French puts a narrow
    # no-break space (U+202F) before ; : ! ? », which str.split() would wrongly treat as a word break.
    text = {(ch["n"], v["n"]): v["o"].split(" ") for ch in chapters for v in ch["verses"]}
    out = []
    for chapter, verse, _start, times in track["verses"]:
        words = text[(chapter, verse)]
        check(len(words) * 2 == len(times), f"{track['file']} verse {verse}: {len(words)} words printed, {len(times) // 2} timed")
        out += [(w, times[2 * i], verse) for i, w in enumerate(words)]
    return out


def listen(mlx_whisper, path, language, lo_ms=None, hi_ms=None):
    """[(word, start_ms)] as Whisper hears the file, or only the part between two moments of it."""
    if lo_ms is None:
        res = mlx_whisper.transcribe(path, path_or_hf_repo=MODEL, language=language, word_timestamps=True,
                                     condition_on_previous_text=False, verbose=None)
        lo_ms = 0
    else:
        with tempfile.TemporaryDirectory() as tmp:
            clip = os.path.join(tmp, "clip.wav")
            subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-ss", f"{lo_ms / 1000:.3f}", "-to", f"{hi_ms / 1000:.3f}",
                            "-i", path, "-ac", "1", "-ar", "16000", clip], check=True)
            res = mlx_whisper.transcribe(clip, path_or_hf_repo=MODEL, language=language, word_timestamps=True,
                                         condition_on_previous_text=False, verbose=None)
    return [(w["word"].strip(), lo_ms + round(w["start"] * 1000)) for seg in res["segments"] for w in seg.get("words", [])]


def compare(printed, heard):
    a = [norm(w[0]) for w in printed]
    b = [norm(w[0]) for w in heard]
    diffs, gaps = [], []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
        if tag == "equal":
            gaps += [printed[i1 + k][1] - heard[j1 + k][1] for k in range(i2 - i1)]
        elif "".join(a[i1:i2]) != "".join(b[j1:j2]):     # "Jesu Cristo" heard as "Jesucristo" is no difference
            diffs.append({"verse": printed[min(i1, len(printed) - 1)][2],
                          "printed": " ".join(w[0] for w in printed[i1:i2]),
                          "heard": " ".join(w[0] for w in heard[j1:j2]),
                          "words": i2 - i1, "at": (i1, i2)})
    return diffs, gaps


def hear_again(mlx_whisper, audio, language, printed, end_ms, diffs, gaps):
    """Long runs heard differently, cut out and heard alone. Returns (diffs, gaps, how many runs)."""
    out, again = [], 0
    for d in diffs:
        i1, i2 = d.pop("at")
        if d["words"] < AGAIN:
            out.append(d)
            continue
        again += 1
        lo = max(0, printed[i1][1] - 300)
        hi = printed[i2][1] - 100 if i2 < len(printed) else end_ms
        sub, sub_gaps = compare(printed[i1:i2], listen(mlx_whisper, audio, language, lo, hi))
        for s in sub:
            s.pop("at")
            s["second_hearing"] = True
        out += sub
        gaps += sub_gaps
    return out, gaps, again


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("edition")
    ap.add_argument("--per-book", type=int, default=1)
    ap.add_argument("--tracks", nargs="*")
    args = ap.parse_args()
    try:
        cfg = load(args.edition)
        bundle = bundle_dir(cfg["id"])
        books = json.load(open(os.path.join(bundle, "bible-index.json"), encoding="utf-8"))["books"]
        try:
            import mlx_whisper
        except ImportError:
            raise EditionError("this python3 has no mlx_whisper; see the top of this file")
        os.environ.setdefault("HF_HUB_OFFLINE", "1")
        started = time.time()
        entries, pairs = [], collections.Counter()
        all_gaps, n_words, n_differ, seconds, n_again = [], 0, 0, 0, 0
        for book in books:
            timing_path = os.path.join(bundle, f"timing-{book['id']}.json")
            check(os.path.exists(timing_path), f"no timing file for {book['id']}: run edition_voice.py assemble first")
            tracks = json.load(open(timing_path, encoding="utf-8"))["tracks"]
            wanted = ({f"{book['id']}-{c:03d}" for c in pick(cfg["id"], book["id"], len(tracks), args.per_book)}
                      if not args.tracks else set(args.tracks))
            for track in tracks:
                if track["file"] not in wanted:
                    continue
                audio = os.path.join(bundle, "Audio", track["file"] + ".m4a")
                check(os.path.exists(audio), f"no audio file {os.path.relpath(audio, ROOT)}")
                printed = printed_words(bundle, book["id"], track)
                first = track["verses"][0][2]
                # The spoken heading (book, chapter, a psalm's title) comes before the first verse and is not marked.
                heard = [h for h in listen(mlx_whisper, audio, cfg["language"]) if h[1] >= first - 500]
                diffs, gaps = compare(printed, heard)
                diffs, gaps, again = hear_again(mlx_whisper, audio, cfg["language"], printed, track["ms"], diffs, gaps)
                n_again += again
                absgaps = sorted(abs(g) for g in gaps) or [0]
                p90 = absgaps[int(len(absgaps) * 0.9)]
                for d in diffs:
                    pairs[(d["printed"], d["heard"])] += 1
                differ = sum(d["words"] for d in diffs)
                n_words += len(printed)
                n_differ += differ
                seconds += track["ms"] / 1000
                all_gaps += gaps
                entries.append({"track": track["file"], "words": len(printed), "words_heard_the_same": len(gaps),
                                "words_heard_differently": differ, "median_gap_ms": round(statistics.median(absgaps)),
                                "p90_gap_ms": p90, "drifting": p90 > DRIFT_MS, "heard_differently": diffs})
                print(f"{track['file']}: {len(gaps)}/{len(printed)} words the same, gap median {round(statistics.median(absgaps))} ms "
                      f"p90 {p90} ms{' DRIFTING' if p90 > DRIFT_MS else ''}", flush=True)
        check(entries, "no chapter was chosen")
        absall = sorted(abs(g) for g in all_gaps) or [0]
        summary = {
            "edition": cfg["id"], "voice": f"{cfg['voice']['voice']}-{cfg['voice']['sounds']}", "listener": MODEL,
            "chapters": len(entries), "hours": round(seconds / 3600, 2), "words": n_words,
            "words_heard_the_same": len(all_gaps), "words_heard_differently": n_differ,
            "share_heard_the_same": round(len(all_gaps) / n_words, 4),
            "gap_ms": {"median": round(statistics.median(absall)), "p90": absall[int(len(absall) * 0.9)],
                       "p99": absall[int(len(absall) * 0.99)], "over_250": sum(1 for g in absall if g > 250)},
            "chapters_drifting": [e["track"] for e in entries if e["drifting"]],
            "long_runs_heard_a_second_time": n_again,
            "most_frequent_differences": [{"printed": p, "heard": h, "times": n} for (p, h), n in pairs.most_common(150)],
            "note": "A pointer for a native listener, not a verdict: Whisper modernises old spellings and names.",
            "tracks": entries,
        }
        out = os.path.join(reports_dir(cfg["id"]), "listen-check-tracks.json" if args.tracks else "listen-check.json")
        with open(out, "w", encoding="utf-8") as fh:
            json.dump(summary, fh, ensure_ascii=False, indent=1)
        print(f"{len(entries)} chapters, {summary['hours']} h, {n_words} words: {len(all_gaps)} heard the same "
              f"({summary['share_heard_the_same']:.1%}), {n_differ} differently; gap median {summary['gap_ms']['median']} ms, "
              f"p90 {summary['gap_ms']['p90']} ms; drifting chapters {summary['chapters_drifting']}; {n_again} long runs heard twice; "
              f"{time.time() - started:.0f}s. Details: {os.path.relpath(out, ROOT)}")
    except EditionError as exc:
        sys.exit(f"edition_listen: FAILED: {exc}")


if __name__ == "__main__":
    main()
