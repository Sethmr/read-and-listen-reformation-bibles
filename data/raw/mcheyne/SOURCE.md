# M'Cheyne's Bible reading calendar: sources

Robert Murray M'Cheyne, *Daily Bread: being a calendar for reading through the Word of God in a
year* (Edinburgh, 1842; preface dated St. Peter's, Dundee, December 30, 1842). The calendar is in
the public domain. These files are downloaded data: they are parsed by
`tools/mcheyne_check.py`, never run.

| File | What | Fetched | Licence |
|---|---|---|---|
| `edginet-year_classic_a4.pdf` | Ben Edgington's "classic" (unmodified M'Cheyne) one-year calendar, http://www.edginet.org/mcheyne/year_classic_a4.pdf | 2026-12-08 | CC0. His printables page (http://www.edginet.org/mcheyne/printables.html): he "grant[s] a Creative Commons CC0 licence to all M'Cheyne calendar materials on this site". |
| `edginet-year_classic_a4.raw.txt` | The same PDF as `pdftotext -raw` output (poppler), the text the script reads | 2026-12-08 | as above |
| `truthforlife-calendar-rows.txt` | Only the 365 calendar rows from Truth For Life's reprint of "Daily Bread", https://info.truthforlife.org/hubfs/Downloads/BibleReadingCalendar_Download2021.pdf (PDF SHA-256 `1e0f9d21aba54269eb3a27e83d19a34b3c6febad9f63c7afd7d2909d154a6b87`), extracted with `pdftotext -layout`, one row per line with its month | 2026-12-08 | The calendar itself is public domain (1842). The reprint's modernised preface is Truth For Life's and is not kept here; the PDF is not kept. |
| `stepbible-readings_mcheyne.json` | STEP Bible's table of the calendar (three of the four daily columns), https://eu.stepbible.org/html/json/26.12.2/readings_mcheyne.json | 2026-12-08 | The calendar is public domain. Used only as a third witness where the two copies above differ. |

SHA-256 of the files kept here:

```
320ce3f7cd0c3ebbdca1cafe9983e16334ec70af557cb023b07d7468e588473c  edginet-year_classic_a4.pdf
ec4324f76b2f09a16d26f91b33119f958c294eb0772f67a7fbd24d0674550dd1  edginet-year_classic_a4.raw.txt
58c6eb391aa005d7b0c866f5d7797893c5422251d2737a6a6471ec3c3d9fb72c  stepbible-readings_mcheyne.json
e8867de39ea31aea18b2c6a798755197fab8283561b40dc61534b6554cabe0c5  truthforlife-calendar-rows.txt
```

## What the check found (2026-12-08)

The Edgington and Truth For Life copies name the same four readings on all 365 days, with two
exceptions:

- May 11: "Isaiah 9:8-21, 10:1-4" and "Isaiah 9:8-10:4" are the same reading written two ways.
- June 25: Truth For Life prints Psalm 119:74-96. The seven Psalm 119 portions run 1-24, 25-48,
  49-72, 73-96, 97-120, 121-144, 145-176, and STEP Bible reads 73-96, so 74 is a misprint.

Ben Edgington also publishes D. A. Carson's slightly changed version ("For the Love of God"),
which moves five reading boundaries. The app uses the classic calendar, as M'Cheyne made it.
