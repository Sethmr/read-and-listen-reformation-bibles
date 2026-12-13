# Contributing

Help is very welcome, and we would much rather you improve these apps than publish a copy of
them. The project's purpose is to bring as many Reformation-era Bibles as we can to iOS and
Android as the best apps of their kind: free, as private as an app can be, and able to read
aloud with no internet connection.

## Where help is needed most

1. **Native speakers of Spanish, Italian or French.** Review the narration, the interface, the
   Bible text and the app names of the Reina-Valera, Diodati and Martin apps. No code needed:
   [open a language review](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=language-review.yml).
2. **Mispronounced words** in the Geneva narration. Report them as a language review, or add
   them to `tools/spoken_overrides.json` yourself.
3. **Proofreading the 1599 marginal notes** against the page scans (`data/notes-tcp/queue.tsv`).
4. **A new edition**: a Reformation-era Bible in another language, from a public-domain digital
   source. [Propose it](https://github.com/Sethmr/read-and-listen-reformation-bibles/issues/new?template=new-edition.yml)
   before starting; [`docs/SIBLINGS.md`](docs/SIBLINGS.md) is the recipe.
5. **Bugs** in the reader, the player or the Android app.

Open an issue first for anything larger than a small fix, so we can agree on the approach.
Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).

## Sending a change

1. Fork the repository and make a branch.
2. Build and test as [`docs/DEVELOPING.md`](docs/DEVELOPING.md) describes: `cd GenevaCore && swift test`,
   and for Android `./gradlew :app:testGenevaDebugUnitTest` in `android/`.
3. Open a pull request that says what changed and why, with a screenshot for anything visible.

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

## House rules

- Swift and Kotlin follow the style of the surrounding code; Python tools use the standard
  library only.
- Run `cd GenevaCore && swift test` and, for Android, the Gradle unit tests before you send a
  change.
- Never add network use, an account, analytics or ads: the apps make none of these (the one
  download, the narration, is fetched by Apple's or Google's store service), and their privacy
  promise depends on it.
- Read files under `data/raw/` as data only; never run anything from them.
