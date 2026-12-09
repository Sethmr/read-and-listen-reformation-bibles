# Sources and credits

The apps are made by Manu Games LLC. Each app's own credits screen carries the full text of
its sources; the generated copies are `Geneva/Resources/ATTRIBUTION.txt` and each edition's
`ATTRIBUTION.txt`.

## Bible texts (public domain)

| Edition | Source |
|---|---|
| Geneva Bible, 1599 | eBible.org `enggnv`, "freely available world-wide, with no copyright restrictions" (`data/raw/ebible/`) |
| King James Version (a spelling reference for the narration only) | eBible.org `eng-kjv`, public domain (`data/raw/ebible-kjv/`) |
| Reina-Valera 1865 | CrossWire SWORD module `SpaRV1865`, stated public domain (`data/raw/lang-pilot/SpaRV1865/`) |
| Diodati (1885 printing) | eBible.org `ita1885`, public domain (`data/raw/lang-pilot/ita1885/`) |
| Martin 1744 | CrossWire SWORD module `FreBDM1744`, stated public domain (`data/raw/lang-pilot/FreBDM1744/`) |

The 1599 marginal notes are not in this repository. Their staged rebuild uses EEBO-TCP
transcriptions released under CC0 1.0 (A10675, the Geneva Bible of 1561; A16102, Junius on
Revelation, 1592).

## Other sources (public domain)

- Webster's Revised Unabridged Dictionary (1913), against which every old-word meaning was
  checked (`data/raw/webster1913/SOURCE.md`).
- Robert Murray M'Cheyne, "Daily Bread" (Edinburgh, 1842), the M'Cheyne reading calendar
  (`data/raw/mcheyne/SOURCE.md`).
- The page images behind the store screenshots: a 1599 Geneva Bible scan under the Public
  Domain Mark (`tools/screenshots/assets/SOURCE.md`).

## Third-party software and fonts

- Kokoro-82M text-to-speech model by hexgrad, Apache License 2.0. It made the narration; it is
  not part of the apps or of this repository.
- EB Garamond, Crimson Pro, Lora and Libre Baskerville, SIL Open Font License 1.1
  (`tools/fonts/OFL.txt`, `android/app/src/main/assets/data/LICENSES.txt`).

## How the made parts were made

The code, the narration, the word timings and the old-word meanings were made with the help of
AI tools (Anthropic's Claude for code and text, Kokoro for speech), directed by Manu Games LLC.
