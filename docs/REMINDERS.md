# Reminders: the study reminder and the plans' reminders

Seth, 2026-12-10: "optional notifications to remind the user to study the bible at the same time
on chosen days of the week or every day if desired". Built on iOS for all four apps in 1.2
(branch `ios-siblings-parity`). Android has the plans' reminder only; the study reminder there is
for the Android lane.

## What the reader sees

**Reading settings → Study reminder.** The row shows when it comes ("Every day, 7:00",
"Mon, Wed, Fri, 7:00") and nothing while it is off. The page:

| Row | What |
|---|---|
| Remind me to read | The switch. Off by default. Turning it on is the only moment the app asks for permission to notify; refused, the switch goes back off with "Reminders are off in Settings." and Open Settings. |
| Time | Default 7:00. |
| Repeat | Every day, or Chosen days (starting from Monday to Friday). |
| Days | With Chosen days: a switch for each weekday, from the phone's first day of the week, named in the app's language. The last day cannot be turned off. |

The notice: title "Time to read"; the text names today's reading of the plan being followed
("M'Cheyne's calendar, December 10: Genesis 11; Matthew 10; Ezra 10; Acts 10"), or with no plan
"Carry on from John 3:16." A tap opens the reader at that reading, or at the reader's place.

**A plan's daily reminder** (docs/READING_PLANS.md) is unchanged: per plan, from the plan's menu.

## How they combine (decided here; the rule is in `ReminderSchedule`, GenevaCore)

The reader is never reminded twice in a day:

1. On a day the study reminder covers (on, and that weekday chosen), it is that day's only notice.
   The plans' reminders are not scheduled that day; the study reminder names today's plan
   reading instead, so nothing is lost.
2. On the other days each plan with a reminder gets its own, as before.
3. No notice for a time already past, and none today once the reader has finished a plan reading
   today (the study reminder: any plan; a plan's reminder: that plan).
4. A paused, finished or dropped plan has no reminder.

Why this way: the study reminder is the reader's general "time to read", and when a plan is being
followed today's reading is what to read, so one notice carries both. The page says so: "On the
days it comes, it takes the place of a plan's daily reminder."

## How it works

- **Storage.** `ReaderSettings.studyReminder` (`StudyReminder`: `isOn`, `minutes` after midnight,
  `weekdays` 1 = Sunday … 7 = Saturday) in `settings.json` in Application Support, with the other
  reading settings. That file is not synced to iCloud (only the library and the plans are, see
  `ICloudLibrary`); it is in the device backup like the rest of Application Support. An older
  file without the key loads with the reminder off.
- **Scheduling.** `PlanReminders` (Geneva/App) schedules one-off `UNCalendarNotificationTrigger`
  requests for the next seven days from `ReminderSchedule.make`, ids `geneva-study-<n>` and
  `geneva-plan-<plan>-<n>`, and replaces them whenever the plans change, the setting changes, and
  the app comes to the front or goes to the background (so the text names the latest place). Not
  repeating triggers: the text changes as the reader reads. A reader who never opens the app for
  a week gets the week's notices and then none until the app is opened again, as with the plans.
- **Times** are set by hour and minute on each day, so a day the clocks change still rings at the
  clock time chosen (tested on 2027-03-14 in New York).
- **No network, no server, no push.** Local notifications only; nothing leaves the device. The
  App Privacy answers stay "Data Not Collected".
- **Debug.** `-genevaStudyReminder "21:30|2,4,6"` turns it on (DebugLaunch.swift); each reschedule
  logs the pending notices (subsystem `com.manugames.geneva`, category `reminders`).

Tests: `GenevaCore/Tests/GenevaCoreTests/StudyReminderTests.swift`.

## Strings

The page's phrases, the notice's, and the row's are in `Editions/phrases-notes.json` and each
sibling's `phrases.json` (translated by Opus, `"reviewed": false`). Weekday names come from the
system in the app's language.

# Scripture notifications

Seth, 2026-12-10: "a daily scripture notification where it selects a random scripture or one from
a curated list and sends it every * hours/minutes/days based on preference." Built on iOS for all
four apps (branch `ios-siblings-parity`), beside the study reminder in Reading settings.

## What the reader sees

**Reading settings → Verse notifications** (the row shows nothing while off, else "Every day,
8:00", "Mon, Fri, 8:00" or "Every 3 hours"). The page:

| Row | What |
|---|---|
| Send me a verse | The switch. Off by default; permission asked only here, as for the reminders. |
| Verses | From a chosen list (default) or Anywhere in the Bible. |
| How often | Every day / Chosen days (at a Time), or Through the day: an Interval (every 30 minutes, every hour, every 2, 3, 4, 6, 8 or 12 hours; nothing shorter than 30 minutes), From (default 8:00) and Until (default 21:00). |

The notice: the reference as its title ("Jean 3:16") and the verse in the reader's own Bible and
spelling. A tap opens the reader at that verse.

They are separate from the reminders: they neither count towards nor stop the one-reminder rule
above (agreed with the Android lane in the shared notes).

## How it works (GenevaCore, platform-neutral; `ScriptureNotice.swift`, tests `ScriptureNoticeTests`)

- **`ScriptureNotice`**: the choice, in `ReaderSettings.scriptureNotice` (`settings.json`, on the
  device, not in iCloud), with the shuffle's state: `seed`, `position` (the sequence number of the
  next verse) and `positionDate`.
- **`ScriptureSchedule.plan(&notice, now:, budget:, calendar:)`**: the rolling window. iOS keeps at
  most 64 pending local notifications per app, so the app schedules the reminders first and gives
  the verses what is left, less a reserve of 4 (`ScriptureSchedule.budget(others:)`). Every time
  that has passed since the last call counts as a verse sent, so the window starts after them and
  none is sent twice; calling it again without time passing gives the same verses. Every 30 minutes
  from 8:00 to 21:00 is 27 a day, so a full window lasts about two days: it is topped up whenever
  the app opens or goes to the background, and by a background app refresh
  (`<bundle id>.scripture`, `BGAppRefreshTask`, no sooner than six hours, at the system's
  discretion; `UIBackgroundModes` gains `fetch`).
- **`ScripturePicker.verse(for:_:store:)`**: from the list, `CuratedVerses` in a seeded
  Fisher-Yates order (written out, not the standard library's shuffle, so every platform and every
  later build gives the same order): every verse once per round, each round in a new order, never
  starting with the verse the last ended on. From anywhere: a seeded random verse that **stands
  alone**: 6 to 45 words, its first letter a capital (it does not continue a sentence), ending with
  . ! or ? before any closing quotation mark (it does not run on), and not opening with a psalm's
  title or an acrostic's Hebrew letter (`ScripturePicker.opensWithHeading`, the same check as the
  curated list, applied to each edition's own text: Geneva's and Martin's Psalm 23:1 carry "A
  Psalme of David." / "Psaume de David." and are never chosen; Reina-Valera's and Diodati's are
  clean and can be). A narrative verse can still pass ("Then he came to his disciples ..."); the
  list is the default for that reason.
- **`CuratedVerses.all`**: 437 well-known verses, references only (one list for every edition, the
  text from each app's own Bible). A reference is kept only if, in all four editions' data, it
  exists, its chapter has the same number of verses (the Geneva and Martin psalters count some
  psalm titles as verse 1, the others do not), and the verse is about the same share of its
  chapter (no more than 1.8 times apart), so a shifted numbering cannot slip in. 554 candidates
  were written; 107 failed those checks or did not end a sentence in most editions.
  `everyCuratedVerseIsTheSameVerseInAllFourEditions` runs the checks on every build of the tests.
  Ten more were dropped on 2026-12-10 because in Geneva or Martin the verse opens with the psalm's
  title inside verse 1 ("A Psalme of David. The Lord is my shepheard ...": Psalms 23:1, 24:1,
  27:1, 100:1, 103:1, 121:1, 127:1) or with an acrostic's Hebrew letter ("BETH.", "NUN.", "He.
  Vau.": Psalms 119:9, 119:105, 25:5). The Android lane found the first five; a scan of all four
  editions found the rest. `noCuratedVerseOpensWithAPsalmTitleOrAnAcrosticLetter` keeps them out.
  Android ships the same list as `Editions/scripture-verses.json`: change both together.
  From anywhere the same check applies (above), so both sources skip them.
- **Debug.** `-genevaScripture "interval|60|anywhere"` (or `"daily|08:30|curated"`,
  `"weekdays|08:30|curated"`) turns them on; `-genevaSheet settings -genevaScripturePage 1` opens
  the page; the `reminders` log lists every notice with its time and words.

Seen on the simulator (Martin, every hour, curated): 53 distinct verses scheduled beside the 7
study reminders (60 of 64), in French, hourly from 8:00. Not seen: a notice delivered and tapped
(the simulator's permission prompt needs a tap), the background refresh firing.
