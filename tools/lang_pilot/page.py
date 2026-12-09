#!/usr/bin/env python3
"""Build docs/lang-pilot/samples/listen.html: every sample with its text, the spoken word marked as it plays.

  python3 -I tools/lang_pilot/page.py

One self-contained file (audio embedded), so it opens anywhere. The word times are the ones
speak.py took from the model's own phoneme durations; this page is the way to judge them by ear and eye.
"""
import base64
import glob
import html
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SAMPLES = os.path.join(ROOT, "docs", "lang-pilot", "samples")
CHECK = os.path.join(ROOT, "docs", "lang-pilot", "timing", "listen-check.json")
ORDER = ["italian", "french", "spanish"]
NAMES = {"italian": "Italian", "french": "French", "spanish": "Spanish"}
TEXTS = {"ita1885": "Diodati (eBible ita1885)", "FreBDM1744": "David Martin 1744 (CrossWire FreBDM1744)",
         "SpaRV1865": "Reina-Valera 1865 (CrossWire SpaRV1865)", "FreGeneve1669": "Bible de Genève 1669, original spelling (CrossWire FreGeneve1669)"}
VOICES = {"if_sara": "Sara (woman)", "im_nicola": "Nicola (man)", "ff_siwis": "Siwis (woman)", "ef_dora": "Dora (woman)",
          "em_alex": "Alex (man)", "em_santa": "Santa (man)"}
PASSAGES = {"john3": "John 3:16-21", "psalm23": "Psalm 23"}

CSS = """
:root{color-scheme:light dark;--bg:#faf8f3;--ink:#221f1a;--dim:#6d665a;--line:#d9d3c5;--mark:#f2d27a;--mark-ink:#221f1a;--card:#fffdf8}
@media (prefers-color-scheme:dark){:root{--bg:#191714;--ink:#ece6da;--dim:#a39b8c;--line:#3a352d;--mark:#c79a2b;--mark-ink:#14120f;--card:#211e1a}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:17px/1.55 Georgia,'Iowan Old Style',serif}
main{max-width:46rem;margin:0 auto;padding:1.5rem 1.1rem 4rem}
h1{font-size:1.5rem;margin:.2rem 0 .4rem}h2{font-size:1.2rem;margin:2.4rem 0 .2rem;border-bottom:1px solid var(--line);padding-bottom:.3rem}
p.lead,p.note,.meta{font:14px/1.45 -apple-system,system-ui,sans-serif;color:var(--dim)}
section.clip{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:.9rem 1rem 1rem;margin:1rem 0}
section.clip h3{font:600 15px/1.3 -apple-system,system-ui,sans-serif;margin:0 0 .15rem}
audio{width:100%;margin:.5rem 0 .6rem}
.v{margin:.25rem 0}.v sup{font:11px -apple-system,system-ui,sans-serif;color:var(--dim);margin-right:.25rem}
.w{border-radius:4px;padding:0 1px;cursor:pointer}.w.on{background:var(--mark);color:var(--mark-ink)}
.heard{font:13px/1.4 -apple-system,system-ui,sans-serif;color:var(--dim);margin:.5rem 0 0}
"""
JS = """
document.querySelectorAll('section.clip').forEach(function(sec){
  var audio=sec.querySelector('audio'),words=[].slice.call(sec.querySelectorAll('.w')),cur=null;
  var t=words.map(function(w){return [+w.dataset.s/1000,+w.dataset.e/1000]});
  function tick(){
    var now=audio.currentTime,hit=null;
    for(var i=0;i<t.length;i++){if(now>=t[i][0]&&now<t[i][1]){hit=i;break}}
    if(hit!==cur){if(cur!==null)words[cur].classList.remove('on');if(hit!==null)words[hit].classList.add('on');cur=hit}
    if(!audio.paused)requestAnimationFrame(tick);
  }
  audio.addEventListener('play',function(){
    document.querySelectorAll('audio').forEach(function(a){if(a!==audio)a.pause()});requestAnimationFrame(tick)});
  audio.addEventListener('seeked',tick);
  words.forEach(function(w,i){w.addEventListener('click',function(){audio.currentTime=t[i][0]+0.001;audio.play()})});
});
"""


def main():
    check = {c["file"]: c for c in json.load(open(CHECK))} if os.path.exists(CHECK) else {}
    body = ["<main>", "<h1>Language pilot: listen and watch the word marking</h1>",
            "<p class='lead'>Each clip is one voice reading one passage. Press play and the word being spoken is marked; "
            "tap any word to jump to it. The marking uses times taken from the voice model itself, not from a separate aligner. "
            "Things to judge by ear: is the voice pleasant for an hour of listening, are any words said wrongly, "
            "and does the mark sit on the word you hear.</p>"]
    for folder in ORDER:
        body.append(f"<h2>{NAMES[folder]}</h2>")
        metas = sorted(glob.glob(os.path.join(SAMPLES, folder, "*.json")),
                       key=lambda p: ("1669" in p or "latin" in p, os.path.basename(p)))
        for mp in metas:
            meta = json.load(open(mp, encoding="utf-8"))
            stem = os.path.basename(mp)[:-5]
            with open(os.path.join(SAMPLES, folder, stem + ".m4a"), "rb") as fh:
                b64 = base64.b64encode(fh.read()).decode()
            body.append("<section class='clip'>")
            variant = {"es-419": " · Latin American sounds", "fr-1669": " · 1669 spelling"}.get(meta["language"], "")
            body.append(f"<h3>{html.escape(VOICES.get(meta['voice'], meta['voice']))} · {PASSAGES[meta['passage']]}{variant}</h3>")
            text_name = TEXTS[meta["text"]] + (", phonemes for Latin America instead of Spain" if meta["language"] == "es-419" else "")
            body.append(f"<div class='meta'>{html.escape(text_name)} · voice id {meta['voice']} · {meta['seconds']:.0f} s</div>")
            body.append(f"<audio controls preload='metadata' src='data:audio/mp4;base64,{b64}'></audio>")
            for v in meta["verses"]:
                spans = " ".join(f"<span class='w' data-s='{s}' data-e='{e}'>{html.escape(w)}</span>" for w, s, e in v["words"])
                body.append(f"<div class='v'><sup>{v['v']}</sup>{spans}</div>")
            c = check.get(f"{folder}/{stem}.m4a")
            if c is not None:
                diffs = "; ".join(f"“{html.escape(d['printed'])}” written down as “{html.escape(d['heard'])}”" for d in c["whisper_heard_differently"])
                body.append("<p class='heard'>A speech recogniser (Whisper, run on this Mac) wrote down every word as printed"
                            + ("." if not diffs else f" except: {diffs}.") + "</p>")
            body.append("</section>")
    body.append("</main>")
    page = ("<!doctype html><html lang='en'><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>"
            "<title>Language pilot: listen</title><style>" + CSS + "</style></head><body>" + "\n".join(body) + "<script>" + JS + "</script></body></html>")
    dst = os.path.join(SAMPLES, "listen.html")
    with open(dst, "w", encoding="utf-8") as fh:
        fh.write(page)
    print(dst, f"{len(page) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
