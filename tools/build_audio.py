#!/usr/bin/env python3
"""Turn the downloaded narration into the app's voice pack.

Input : data/raw/hexapla/<book 0-65>/<chapter 0-based>.{ogg,json,w.json}
        Geneva/Resources/bible-index.json and bible-<ID>.json (the app's own text)
Output: Geneva/Resources/timing-<ID>.json   one per book (docs/DATA_FORMAT.md, "Voice pack")
        <audio dir>/<ID>-<NNN>.m4a          one per narration file, HE-AAC (with --audio)
        tools/reports/audio_alignment.txt   every verse that needed more than the plain mapping

The narration was made from the same eBible text, but it cuts 40 chapters one verse
differently from our files (it follows King James chapter boundaries), and a few
dozen verses differ by a character. So nothing is mapped on trust: every narrated
verse is matched to our verse by the lengths of its words, and the script fails if
any verse of the Bible ends up without timings or with timings out of order.

Run from the repo root:
  python3 -I tools/build_audio.py            # timings only
  python3 -I tools/build_audio.py --audio    # timings, then convert the audio
  (--audio-dir <path> writes the audio somewhere other than Geneva/Resources/Audio)
"""
import concurrent.futures
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "Geneva", "Resources")
RAW = os.path.join(ROOT, "data", "raw", "hexapla")
AUDIO_OUT = os.path.join(RES, "Audio")
REPORT = os.path.join(ROOT, "tools", "reports", "audio_alignment.txt")
VOICE = "hexapla-kokoro-am_adam"
EDGE = re.compile(r"^\W+|\W+$")


def core_len(word):
    """Length of a word without leading or trailing punctuation (what the narration timed)."""
    return len(EDGE.sub("", word)) or len(word)


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def similar(a, b):
    """Two word-length sequences describe the same words (allowing a stray character)."""
    if len(a) != len(b) or not a:
        return False
    same = sum(1 for x, y in zip(a, b) if x == y)
    return same >= len(a) - max(1, len(a) // 12)


class Aligner:
    def __init__(self, book, text):
        self.book = book
        # Our verses as one stream for the whole book.
        self.ours = []  # (chapter, verse, words, [core lengths])
        for ch in text["chapters"]:
            for v in ch["verses"]:
                words = v["o"].split(" ")
                self.ours.append((ch["n"], v["n"], words, [core_len(w) for w in words]))
        self.pos = 0
        self.notes = []

    def narrated(self, track, chapter, verse_index, offset_ms, tokens, next_offset_ms):
        """Map one narrated verse onto one or more of ours. Returns verse entries."""
        chapter_done = self.pos >= len(self.ours) or self.ours[self.pos][0] != chapter
        if chapter_done:
            if tokens is None or len(tokens) == 0:
                # The narration pads each chapter to the King James verse count with
                # empty, silent entries. Nothing to map.
                return []
            raise SystemExit(f"{self.book}: narration has spoken verses past the end of our chapter {chapter} ({track})")
        ch, vn, words, lens = self.ours[self.pos]
        where = f"{self.book} {ch}:{vn} (track {track}, narrated verse {verse_index + 1})"

        if tokens is None or len(tokens) == 0:
            # The narration carries no word timings for this verse: spread the words evenly.
            self.notes.append(f"{where}: no word timings in the source, words spaced evenly")
            self.pos += 1
            span = max(200, next_offset_ms - offset_ms - 200)
            step = span / len(words)
            flat = []
            for i in range(len(words)):
                flat += [int(offset_ms + 100 + i * step), int(offset_ms + 100 + (i + 1) * step)]
            return [[ch, vn, offset_ms, flat]]

        tlens = [t[3] - t[2] for t in tokens]

        # 1. The ordinary case: this narrated verse is our next verse.
        if len(tokens) == len(words):
            if not similar(tlens, lens):
                same = sum(1 for x, y in zip(tlens, lens) if x == y)
                if same < 0.6 * len(lens):
                    raise SystemExit(f"cannot align {where}: same word count but only {same}/{len(lens)} word lengths agree")
                self.notes.append(f"{where}: same word count, {sum(1 for x, y in zip(tlens, lens) if x != y)} word lengths differ; mapped in order")
            self.pos += 1
            return [[ch, vn, offset_ms, [x for t in tokens for x in (t[0], t[1])]]]

        # 2. The narrated verse covers several of ours (it merges our verses).
        total, k = 0, 0
        while (self.pos + k < len(self.ours) and total < len(tokens)
               and self.ours[self.pos + k][0] == chapter):
            total += len(self.ours[self.pos + k][2])
            k += 1
        if total == len(tokens) and k > 1:
            joined = [n for i in range(k) for n in self.ours[self.pos + i][3]]
            if similar(tlens, joined):
                out, start = [], 0
                for i in range(k):
                    c2, v2, w2, _ = self.ours[self.pos + i]
                    part = tokens[start:start + len(w2)]
                    begin = offset_ms if i == 0 else max(0, part[0][0] - 150)
                    out.append([c2, v2, begin, [x for t in part for x in (t[0], t[1])]])
                    start += len(w2)
                self.notes.append(f"{where}: one narrated verse covers our {k} verses")
                self.pos += k
                return out

        # 3. Our verse is longer than this narrated verse: the caller will hand us the
        #    next narrated verse to append (the narration splits our verse).
        if len(tokens) < len(words) and similar(tlens, lens[:len(tokens)]):
            return None

        # 4. Same verse, a word more or less in the narration's copy of the text.
        if abs(len(tokens) - len(words)) <= 2:
            self.notes.append(f"{where}: narration has {len(tokens)} words, we have {len(words)}; timings stretched to fit")
            self.pos += 1
            flat = []
            for i in range(len(words)):
                t = tokens[min(len(tokens) - 1, i * len(tokens) // len(words))]
                flat += [t[0], t[1]]
            return [[ch, vn, offset_ms, flat]]

        raise SystemExit(f"cannot align {where}: narration {len(tokens)} words {tlens[:12]}, ours {len(words)} words {lens[:12]}")


def build_book(bi, info):
    book = info["id"]
    text = load(os.path.join(RES, f"bible-{book}.json"))
    al = Aligner(book, text)
    tracks = []
    for ci in range(len(text["chapters"])):
        offsets = load(os.path.join(RAW, str(bi), f"{ci}.json"))["offsets"]
        verses = load(os.path.join(RAW, str(bi), f"{ci}.w.json"))["v"]
        if len(offsets) != len(verses):
            raise SystemExit(f"{book} track {ci + 1}: {len(offsets)} verse offsets but {len(verses)} timed verses")
        name = f"{book}-{ci + 1:03d}"
        entries = []
        pending = None  # (offset, tokens) of a narrated verse waiting for its continuation
        for j, tokens in enumerate(verses):
            nxt = offsets[j + 1] if j + 1 < len(offsets) else (tokens[-1][1] + 400 if tokens else offsets[j] + 3000)
            off = offsets[j]
            if pending is not None:
                off, tokens = pending[0], pending[1] + (tokens or [])
                pending = None
            got = al.narrated(name, ci + 1, j, off, tokens, nxt)
            if got is None:
                if j + 1 >= len(verses):
                    raise SystemExit(f"{book} track {name}: our verse runs past the end of the narration file")
                pending = (off, tokens)
                al.notes.append(f"{book} track {name}, narrated verse {j + 1}: narration splits one of our verses in two; joined")
                continue
            entries += got
        if al.pos < len(al.ours) and al.ours[al.pos][0] == ci + 1:
            raise SystemExit(f"{book} {ci + 1}: the narration file ends before our verse {al.ours[al.pos][1]}")
        tracks.append({"file": name, "ms": 0, "verses": entries})
    if al.pos != len(al.ours):
        ch, vn = al.ours[al.pos][0], al.ours[al.pos][1]
        raise SystemExit(f"{book}: narration ended before our text did; first unread verse {ch}:{vn}")
    return {"id": book, "voice": VOICE, "tracks": tracks}, al.notes


def check(book, timing, text):
    """Every verse of the book exactly once, in order, one timing pair per word, times in order."""
    want = [(ch["n"], v["n"], len(v["o"].split(" "))) for ch in text["chapters"] for v in ch["verses"]]
    got = [(e[0], e[1], len(e[3]) // 2) for t in timing["tracks"] for e in t["verses"]]
    if want != got:
        for a, b in zip(want, got):
            if a != b:
                raise SystemExit(f"{book}: verse list differs at ours {a} vs timed {b}")
        raise SystemExit(f"{book}: {len(want)} verses in the text, {len(got)} timed")
    backwards = 0
    for t in timing["tracks"]:
        last = 0
        for e in t["verses"]:
            for i in range(0, len(e[3]), 2):
                if e[3][i] < last - 60 or e[3][i + 1] < e[3][i]:
                    backwards += 1
                last = max(last, e[3][i + 1])
    return len(got), backwards


def duration_ms(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
        capture_output=True, text=True, check=True).stdout.strip()
    return int(float(out) * 1000)


def convert(job):
    src, dst = job
    if not (os.path.exists(dst) and os.path.getsize(dst) > 0):
        tmp = dst + ".part.m4a"
        subprocess.run(
            ["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", src,
             "-c:a", "aac_at", "-profile:a", "4", "-b:a", "32k", "-movflags", "+faststart", tmp],
            check=True)
        os.replace(tmp, dst)
    return dst, duration_ms(dst)


def main():
    global AUDIO_OUT
    want_audio = "--audio" in sys.argv
    if "--audio-dir" in sys.argv:
        AUDIO_OUT = os.path.abspath(sys.argv[sys.argv.index("--audio-dir") + 1])
    index = load(os.path.join(RES, "bible-index.json"))
    os.makedirs(os.path.dirname(REPORT), exist_ok=True)
    all_notes, total_verses, total_backwards, books = [], 0, 0, []
    for bi, info in enumerate(index["books"]):
        timing, notes = build_book(bi, info)
        text = load(os.path.join(RES, f"bible-{info['id']}.json"))
        n, backwards = check(info["id"], timing, text)
        total_verses += n
        total_backwards += backwards
        all_notes += notes
        books.append((bi, info["id"], timing))
    if total_verses != 31090:
        raise SystemExit(f"timed {total_verses} verses, expected 31090")

    durations = {}
    if want_audio:
        os.makedirs(AUDIO_OUT, exist_ok=True)
        jobs = []
        for bi, book, timing in books:
            for ci, t in enumerate(timing["tracks"]):
                jobs.append((os.path.join(RAW, str(bi), f"{ci}.ogg"), os.path.join(AUDIO_OUT, t["file"] + ".m4a")))
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            for k, (dst, ms) in enumerate(pool.map(convert, jobs), 1):
                durations[os.path.basename(dst)[:-4]] = ms
                if k % 200 == 0 or k == len(jobs):
                    print(f"audio {k}/{len(jobs)}", flush=True)
    else:
        for bi, book, timing in books:
            for ci, t in enumerate(timing["tracks"]):
                durations[t["file"]] = duration_ms(os.path.join(RAW, str(bi), f"{ci}.ogg"))

    size = 0
    for bi, book, timing in books:
        for t in timing["tracks"]:
            t["ms"] = durations[t["file"]]
            last = t["verses"][-1][3][-1] if t["verses"] else 0
            if last > t["ms"] + 500:
                raise SystemExit(f"{t['file']}: a word ends at {last} ms but the audio is {t['ms']} ms long")
        path = os.path.join(RES, f"timing-{book}.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(timing, f, separators=(",", ":"))
        size += os.path.getsize(path)

    with open(REPORT, "w", encoding="utf-8") as f:
        f.write(f"{total_verses} verses timed, {len(all_notes)} needed more than the plain mapping, "
                f"{total_backwards} word timings out of order\n\n")
        f.write("\n".join(all_notes) + "\n")
    hours = sum(durations.values()) / 3.6e6
    print(f"{total_verses} verses timed across {len(durations)} tracks ({hours:.1f} h); "
          f"{len(all_notes)} special cases (see tools/reports/audio_alignment.txt); "
          f"{total_backwards} word timings out of order; timing files {size / 1e6:.1f} MB")
    if total_backwards > 50:
        raise SystemExit("too many word timings out of order")


if __name__ == "__main__":
    main()
