# Helpers for reading the notes against the 1599 scan

Used by pass 1 (see `data/notes-tcp/pass1/README.md`) and by the person who checks the sample.
They read the scan `data/raw/notes-source/ia-1599-scan/English-1599-Geneva-Bible.pdf` (not
tracked; see `docs/notes-source/REPORT.md`) and write only under
`data/raw/notes-source/pages/` (not tracked), except `pagemap.py`, which writes the page map
`data/notes-tcp/pass1/pages.tsv`. They need `pdftoppm` (poppler) and, for the OCR, `tesseract`.
Run them from the repository root.

| Script | What it does |
|---|---|
| `ocr_page.sh N` | OCRs page N into `pages/ocr/p-NNN.txt`. The OCR only places pages; it is never used as text. All 975 pages: `seq 1 975 \| xargs -P 10 -n 1 zsh tools/notes_scan/ocr_page.sh` (about 7 minutes). |
| `python3 -I tools/notes_scan/pagemap.py` | Matches each page's OCR words, three at a time, against the app's 1599 Bible text, and writes the first and last verse of each page to `data/notes-tcp/pass1/pages.tsv`. |
| `python3 -I tools/notes_scan/packets.py FIRST LAST` | For each page, lists the staging notes whose verses can fall on it, in `pages/packets/NNN.tsv`. A page that could not be placed (a title, a map, a torn page) gets everything between its neighbours. |
| `zsh tools/notes_scan/tiles.sh N` | Renders page N for reading: the outer 26% of each side in three bands at 500 ppi (`NNN-L1` to `NNN-R3`), and the whole page small (`NNN-page`). |
| `zsh tools/notes_scan/crop.sh N X0 Y0 X1 Y1` | Crops any part of page N at 500 ppi, in fractions of the page: for notes that run across a column, and for book arguments. |
| `zsh tools/notes_scan/crop_img.sh IMAGE X0 Y0 X1 Y1 [OUT]` | Crops any page image (such as the 1594 printing's leaves in `ia-1594-pages/`) in fractions of the image, at full size. |
| `python3 -I tools/notes_scan/check_page.py N [N ...]` | Checks finished page files in `data/notes-tcp/pass1/` (N, or w1594-NNN for a 1594 leaf) (columns, fields, no "…", each note in staging) without running the build. |

The Old Testament is on pages 7 to 637 and Revelation on pages 851 to 871. Pages 380 to 383
(the start of the Psalms) and 634 to 636 (after Malachi) could not be placed by the OCR.
