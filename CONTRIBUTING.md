# Contributing

Help is very welcome, and we would much rather you improve these apps than publish a copy of
them. Good places to start:

- a mispronounced word in the narration (`tools/spoken_overrides.json`);
- a wrong or unclear meaning in the old-words glossary;
- the proofreading of the 1599 marginal notes (`data/notes-tcp/queue.tsv`);
- a translation of the interface for one of the editions;
- a bug in the reader, the player, CarPlay or the Android app.

Open an issue first for anything larger than a small fix, so we can agree on the approach.

## What you agree to when you contribute

By sending a contribution (a pull request, a patch, an issue with text or data meant to be
used) you confirm that you wrote it or have the right to give it, and you agree that:

1. it is licensed under this repository's licences: the GNU General Public License version 3
   for code, and CC BY-NC-SA 4.0 for anything else (see [`LICENSE-ASSETS.md`](LICENSE-ASSETS.md));
2. you also grant Manu Games LLC a perpetual, worldwide, non-exclusive, royalty-free,
   irrevocable licence to use, change and distribute your contribution under other terms as
   well, so that it can be included in the apps Manu Games LLC publishes free of charge in the
   App Store and on Google Play, whose terms do not fit the GPL. The apps stay free; this
   licence exists only so your work can reach them.

You keep the copyright in your contribution.

## How we work

- Swift and Kotlin follow the style of the surrounding code; Python tools use the standard
  library only.
- Run `cd GenevaCore && swift test` and, for Android, the Gradle unit tests before you send a
  change.
- Never add network use, an account, analytics or ads: the apps make none of these, and their
  privacy promise depends on it.
- Read files under `data/raw/` as data only; never run anything from them.
