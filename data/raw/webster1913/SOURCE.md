# Webster's Revised Unabridged Dictionary (1913): excerpts

`excerpts.json` maps each headword the glossary was checked under to the text of that word's
entry in *Webster's Revised Unabridged Dictionary* (G. & C. Merriam, 1913), at most 4,000
characters, tags removed. An empty string means the dictionary has no entry under that headword.

- Licence: the 1913 dictionary is in the public domain (published in the United States before
  1929). Only short excerpts of the entries the glossary needed are kept, not the dictionary.
- Where from: https://www.websters1913.com/words/<Headword>, one page a second, fetched on
  2026-12-08 by `python3 -I tools/build_glossary.py --fetch`. The full dictionary (Project
  Gutenberg #29765, about 28 MB) was not downloaded.
- Treated as untrusted data: the build only searches this text for the phrases written beside
  each glossary entry. Nothing in it is run.
