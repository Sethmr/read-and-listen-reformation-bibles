# Reading plans

Seth approved reading plans for 1.1 on 2026-12-08 ("makek them"), with the standing condition
that no addition may lower the quality of an existing feature. This file is the design: the
plans and their data, the progress rules, how progress is saved and how it would later join the
reader's backup, and the screens and reminder. Built on the branch `geneva-1.1-plans-glossary`
(2026-12-09): the data, the logic, the screens on iOS and Android, and the reminder on iOS; what
differs from the first design is marked "As built". Version 1.2 (branch `plans-12`) adds listening
to a whole day and the plans in the reader's iCloud: see "In the reader's iCloud" and "Listening
to a day".

## The plans

| id | Plan | Days | How the days are made |
|---|---|---|---|
| `year` | The whole Bible in a year | 365 | Genesis to Revelation in order, whole chapters, about the same number of words each day |
| `nt90` | The New Testament in 90 days | 90 | Matthew to Revelation, the same way |
| `psalms-proverbs` | Psalms and Proverbs in a month | 31 | The Psalms spread over 31 days by words, beside one chapter of Proverbs a day |
| `gospels30` | The four Gospels in 30 days | 30 | Matthew, Mark, Luke and John, the same way |
| `mcheyne` | M'Cheyne's calendar | 365 | Robert Murray M'Cheyne's "Daily Bread" (Edinburgh, 1842): four readings a day, the Old Testament once and the New Testament and Psalms twice |

Days are balanced by words rather than chapters because words are what take time to read or to
hear: Psalm 117 and Psalm 119 are both one chapter. A day is always whole chapters, so a long
chapter makes a long day (Psalm 119 is a day of its own in `psalms-proverbs`). Only M'Cheyne
splits chapters, where he did (Psalm 119 in seven portions, Exodus 11:1-12:21).

### M'Cheyne's calendar: where it comes from

The calendar is public domain. Two independent copies were compared reading by reading
(`tools/mcheyne_check.py`): Ben Edgington's "classic" calendar (edginet.org, CC0) and Truth For
Life's 2021 reprint of "Daily Bread". They agree on all 365 days except one misprint in the
reprint (June 25, Psalm 119:74 for 119:73), settled by a third copy, STEP Bible's. The sources,
their licences and hashes are in `data/raw/mcheyne/SOURCE.md`. The checked calendar is
`data/plans/mcheyne-1842.tsv`, in King James verse numbers, which the 1599 text shares.

The app uses M'Cheyne's own boundaries, not D. A. Carson's revision. Day 1 is January 1 and
day 365 is December 31; February 29 shows February 28's readings (`ReadingPlan.calendarDay`).

### The data file and the generator

`python3 -I tools/build_plans.py <edition>` reads the edition's `bible-index.json` and
`bible-<ID>.json` and writes `reading-plans.json` beside them (`Geneva/Resources/` for the
English app, `Editions/<id>/Bundle/` for a sibling), where the app bundles it. A sibling Bible with
other chapter or verse counts gets plans that fit it: the four even plans are cut from its own
chapters and words, and every verse M'Cheyne names must exist in it or the build lists what is
missing and stops. The build checks that each even plan reads every chapter of its books exactly
once and that M'Cheyne reads every verse of the Old Testament once and of the New Testament and
Psalms twice. Running it twice gives the same bytes. Both editions build today:

| Edition | year | nt90 | psalms-proverbs | gospels30 | mcheyne | File |
|---|---|---|---|---|---|---|
| `geneva` | 365 days, 1189 parts | 90, 260 | 31, 181 | 30, 89 | 365, 1623 | 35.5 KB |
| `reinavalera` | 365, 1189 | 90, 260 | 31, 181 | 30, 89 | 365, 1623 | 35.5 KB |

The file is minified JSON:

```json
{
  "schemaVersion": 1,
  "edition": "Geneva Bible, 1599",
  "plans": [
    { "id": "mcheyne", "revision": "1bce25da1bc4",
      "days": [ [ ["GEN 1"], ["MAT 1"], ["EZR 1"], ["ACT 1"] ],
                [ ["EXO 11", "EXO 12:1-21"], ["LUK 14"], ["JOB 29"], ["1CO 15"] ] ] }
  ]
}
```

- A plan is a list of days; a day is a list of readings; a reading is a list of **parts** of one
  book read together. A part is a whole chapter (`GEN 1`) or verses of one chapter
  (`PSA 119:1-24`), named by its key. The app writes a reading out by joining the parts that
  touch: "Exodus 11:1–12:21", "Jeremiah 36, 45", "Psalm 119:1–24" (`PlanReading.format`).
- `revision` is the first 12 hex digits of the SHA-256 of the plan's `days`. It changes only
  when the days change.
- A plan with a part this version cannot read is left out; a file of a newer schema gives no
  plans. Either way the rest of the app is untouched.

Bundling: a file in `Geneva/Resources/` joins the English target and one in
`Editions/<id>/Bundle/` its sibling's; Android copies `reading-plans.json` (and `glossary.json`,
which only the English data has) through the asset sync list in `app/build.gradle.kts`. All four
editions carry plans: English, Spanish, Italian and French.

## Progress that is kind to the reader

The rules (`PlanProgress` and `PlanStatus` in GenevaCore, `PlanProgress.kt` on Android):

- **Progress is readings finished, never the calendar.** The screen counts what is done
  ("212 of 1,460 readings"). Nothing counts days missed; there is no streak to break.
- **"Today" is the reader's day, not the date** (`PlanStatus.currentDay`): the first day with
  something left, at or after the furthest day the reader has ticked anything in. A reader who
  stops for a month comes back to the day they stopped at. A reading left open behind does not
  hold the marker back; such days are listed quietly as open (`openDaysBehind`), never as
  missed or late.
- **The calendar is a hint that only speaks well.** `calendarDay(now:)` is the day the calendar
  has reached since the start, with paused time taken out, and `daysAhead(now:)` is how far the
  reader is ahead of it, never how far behind. The screen may say "2 days ahead"; it never says
  "behind".
- **Reading and listening count the same.** The app reports a chapter finished by reading or by
  listening with one call, `chapterFinished(_:throughVerse:plans:at:)`; the core does not know
  which it was. It ticks the matching parts in every plan being followed and not paused: first in
  the reader's day and the 7 days from it (`lookAhead`), so reading a little ahead counts; else in
  a day left open behind, so catching up counts. A chapter far ahead does not tick a day months
  away. In M'Cheyne's calendar, which reads each psalm twice, the psalm of this week is ticked,
  not the same psalm six months on. A part of a chapter (Psalm 119:25-48) is ticked when the
  chapter is finished or the reader has read through its last verse.
- **Ticks by hand** (`setReading`, `setDay`) work on any day, paused or not, both ways. A paper
  Bible counts.
- **Pause, restart, drop.** Paused: no automatic ticks, and the calendar stands still (resuming
  moves its start later by the time paused). Restart: a new run with nothing ticked. Drop: the plan
  and its progress are gone. Several plans may run at once.
- **Joining a calendar plan part way.** `start(plan, firstDay:)` begins at any day; the run goes
  from there to the end and round from day 1. "Start with today's readings" for M'Cheyne is
  `firstDay = plan.calendarDay(for: today)`.

Progress is kept by part and by which time the part comes in the plan (`PlanSlot`: part key and
`n`), not by day number, so a rebuilt plan file with the days cut differently keeps every
chapter the reader finished.

## Saving it

- Its own file, `plan-progress.json`, in the same folder as the other saved files (Application
  Support on iOS, `files/save/` on Android). No existing file changes: not `library.json`, not
  `reading-state.json`, not `settings.json`, and no bundled data format.
- Versioned: `schemaVersion` 1. A newer or unreadable file is set aside, not overwritten (on iOS
  through the same `JSONFile` the library uses, renamed `plan-progress.unreadable-<date>.json`;
  on Android copied to `.unreadable`, as `SaveFiles` does).
- Tolerant of older and partly damaged files: a missing field takes its default, an entry that
  cannot be read is skipped without losing the others, duplicate ticks collapse to one.
- Shape: `enrollments` (one per plan followed: `plan`, `revision`, `started`, `firstDay`,
  `scheduleFrom`, `pausedAt`, `stateChanged`, `marks`, `cleared`) and `drops`. A mark is
  `{part, n, date}`. Dates are each platform's own (seconds since 2001 on iOS as `JSONEncoder`
  writes them, milliseconds since 1970 on Android), as the existing files already differ.
- Size: a whole M'Cheyne year ticked is about 1,600 marks, about 90 KB.

## In the reader's iCloud (iOS, version 1.2)

Built on the branch `plans-12` (2026-12-09), on Seth's "make it". Plan progress travels through the
same iCloud key-value store as the library, so a new or second iPhone or iPad gets its place back.

- **Its own key.** `PlanCloudSync` (GenevaCore) keeps `PlanProgress` as saved, JSON compressed
  with zlib, under `plans-v1`, beside the library's `library-v1`. `ICloudLibrary` (the app) reads
  both at launch, when the app comes to the front and when iCloud says the store changed, and
  writes after a change, gathered for 2 seconds (`AppModel.onPlanProgressChange`), or at once
  when the app leaves the front. Neither key's format changed.
- **Merged, never taken whole** (`PlanProgress.merge`, written and tested with 1.1): for each plan
  the later run wins (a restart beats the run before it); two copies of one run keep every tick;
  a tick and its taking back are settled by date (`cleared` keeps the takings back, at most 2,000);
  the pause and first day come from the copy changed last; a drop removes any run that began
  before it, and a plan started again after the drop comes back. The result is the same whichever
  copy is merged into which. A merge from iCloud is saved to `plan-progress.json` and reschedules
  the reminders (`onPlansChange`), but is not written back unless this device held something
  iCloud lacked.
- **Never over what it cannot read.** A device that has never followed a plan writes nothing (a
  fresh install must read before it writes). A copy in iCloud that this version cannot read (a
  newer schema, or damage) is left alone, even by a device with plans.
- **Budget.** The store holds 1 MB (1,048,576 bytes) for the whole app. The library may use up to
  900,000 bytes (`LibraryCloudSync.byteLimit`) and the plans up to 100,000
  (`PlanCloudSync.byteLimit`). The worst a reader can do, all five plans followed with every
  reading ticked and the year plan's takings back full, is 163,543 bytes of JSON and 22,137
  compressed (`PlanCloudSyncTests.everyPlanFullyTickedFitsItsShareOfTheStore`). Past the limit the
  copy for iCloud keeps only the 100 newest takings back of each plan; past that too, it stays on
  the device (`PlanCloudSync.Status.tooLarge`), whole there and in the device's backup.
- **Android** needs nothing: `files/save/` is already in `backup_rules.xml` and
  `data_extraction_rules.xml`, so `plan-progress.json` goes with Auto Backup and device transfer.
- **Published text.** The privacy policy (`docs/store/PRIVACY.md`) said plan progress is stored on
  the device and named only bookmarks, highlights and notes as kept in iCloud; the About screen
  and the load-error screen said the same. Those two in-app sentences now name reading plans (in
  all four languages); the policy's new wording waits on Seth's approval and the legal gate
  (`docs/store/RELEASE-1.2-plans.md`).

## Listening to a day (version 1.2)

"Listen to these readings" under the reader's day plays the narration of every reading of that day
one after another: M'Cheyne's four, or a day of the year plan's chapters. Built on `plans-12`.

- **The queue** (`ListeningQueue`, GenevaCore) is the day's parts in order, one entry per part (a
  chapter, or verses of one chapter), each with its first and last verse in this edition and a
  title for the lock screen ("Psalm 119:1–24"). `AppModel.listen(to:day:title:)` builds it and
  `ListeningModel.start(queue:from:)` plays it. A part whose book has no recording is passed over.
- **Where it starts.** At the first part not yet done (the first part when all are done), or,
  when listening to this same day last stopped inside a part still to finish, at that word. The
  queue is saved with the listening place in `reading-state.json`, so the lock screen's play after
  a relaunch carries on through the same day. A file from 1.1 has no queue and reads as before; a
  queue that does not read costs only the queue.
- **Ticking.** A part is heard when the narration plays on past its last verse: for a part that
  ends mid-chapter, when the next verse's lead-in begins (so the reader does not hear a verse that
  is not the day's); for a part that ends with its track, when the track ends. It is ticked
  precisely in that plan and day (`PlanProgress.partHeard`, nothing while the plan is paused), and
  counted in the other plans followed by their usual rule (`chapterFinished`). A skip, a seek, or
  the lock screen's next is not hearing. While a queue plays, the ordinary "chapter heard" and
  voice-following page turns tick nothing in plans (they still count for the rating prompt), so
  nothing is ticked twice.
- **Moving.** After a part, the narration goes to the start of the next part (with its spoken
  heading when it starts a chapter). Lock Screen, Control Centre, headphone and CarPlay Now
  Playing next and previous move between the day's parts (next is greyed after the last; previous
  restarts the part, or goes to the one before when within 3 seconds of its start). The player
  bar's verse skips stay inside the day. Now Playing names the part and, as its album, the day
  ("M'Cheyne's calendar, December 9"), with the part's place in the day.
- **Leaving it.** "Listen from here", a chapter chosen in CarPlay, or a seek out of the day's
  parts turns the session into ordinary listening. Closing the bar keeps the place and the day for
  the next play. The end-of-chapter sleep timer stops between parts.
- **The end of the day** pauses at the verse after the last part, with the bar still open; play
  goes on from there as ordinary listening.
- **The button** shows only where listening works and the voice reads a book of the day (no
  timing file is read to decide). While that day is playing it reads "Pause" or "Resume". If the
  audio cannot start (with 1.2's downloadable narration, a book not yet downloaded), the reason
  shows under it.

## Screens (wiring phase)

**Where it lives.** As built: a "Reading plans" row at the top of Books (the sheet the chapter
title opens), which names the reader's day while a plan is followed ("M'Cheyne's calendar:
December 9"). Books is where a reader chooses what to read, and the top bar keeps its buttons.
Nothing about plans appears on the page itself unless the reader follows one: the reading
screen stays as it is.

**The list.** Plans being followed first: name, the reader's day ("Day 42", or the date for
M'Cheyne: "December 8"), a thin progress bar and "212 of 1,460 readings". A paused plan says
"Paused". Below, the plans not started, each with its one-line summary (`ReadingPlan.summary`).

**A plan.** The reader's day at the top as a card: each reading written out
("Exodus 11:1–12:21") with a tick circle; tapping the reading opens the reader at
`PlanReading.start`; tapping the circle ticks or unticks it by hand. A two-chapter reading shows
half a circle when one chapter is done (`isDone(day:reading:part:)`). Under the card: "2 days
ahead" when it is true, and nothing at all otherwise. Then "Open readings" (only if
`openDaysBehind` is not empty), then the days ahead, then the days done, folded. A menu holds
Pause or Resume, Start again (asks first), Stop following (asks first; says the progress goes),
and the reminder.

**Starting.** Tapping a plan not started shows its first days and a Start button. M'Cheyne
offers two: "Start with today's readings (December 8)" and "Start at January 1". Nothing asks for
a commitment, a goal or a time.

**When a day is finished.** The card turns to "Day 42 done" with the next day's readings below
it, quietly: no confetti, no streak count. Finishing the whole plan shows the date it was
finished and an offer to start it again.

**Where the reader reports chapters.** The same two moments the rating prompt counts
(docs/SPEC.md, "Asking for a rating"): a page turned by hand from a chapter into the next after
at least 10 seconds in it, and the narration running on into the next chapter. Both call
`chapterFinished(chapter, plans:, at:)`. For a reading that is part of a chapter, a page turn by
hand that brings the portion's last verse onto the page calls it with `throughVerse`. A jump
from the controls, a skip or a seek reports nothing. Save `plan-progress.json` after each change
that returns a plan id.

**Accessibility.** Each reading is one VoiceOver element: "Exodus 11:1 to 12:21, done" with a
"Mark as not done" action; the progress bar reads as "212 of 1,460 readings". Dynamic Type
throughout; the tick circle is at least 44 pt.

**Strings.** The plan names and summaries already go through `phrase(_:)` on iOS; add them, and
every new screen phrase, to `Editions/phrases-notes.json` and each sibling's `phrases.json`, and
to `strings.xml` on Android (the Kotlin port holds them in English until then).

## The optional daily reminder

As built on iOS (`Geneva/App/PlanReminders.swift`): the next seven reminders are scheduled as
one-off notifications naming the reader's current day, and scheduled again whenever the plans
change or the app comes to the front; the time is kept on the device (UserDefaults), not in
`plan-progress.json`.

As built on Android (`android/.../PlanReminders.kt`, rules in `core/PlanReminderSchedule.kt`,
tests `PlanReminderScheduleTests`): "Daily reminder" in the plan's menu opens a page with the
switch and the time. Turning it on is the only moment the app asks for POST_NOTIFICATIONS
(Android 13 and later); refused, or with notifications turned off for the app, the switch goes
back off with "Reminders are off in Settings." and Open Settings (the app's notification page).
One inexact alarm per plan (`AlarmManager.setAndAllowWhileIdle`, no exact-alarm permission), for
the next reminder only (the system may deliver it late: API 37 gave it a window of up to an hour,
though on the emulator it came within a minute); when it goes off the receiver reads the plan as it is then, shows the
reminder unless the plan was read that day, is paused, finished or dropped, or the app is in
front, and sets the next. The alarms are set again when the plans change, when the app starts,
after a restart (`RECEIVE_BOOT_COMPLETED`), after an update, and on a clock or time-zone change.
The time is in the app's own preferences (`plan_reminders`), not in `plan-progress.json`. Channel
"Reading plan". Since 1.2 a plan's reminder and the study reminder (docs/STUDY_REMINDER.md) share one rule:
the app shows at most one reminder a day, whichever comes first. The legal gate of 2026-12-09 passed it in principle; it is to be re-read now it is
built, and it ships in a later Android update, not with iOS 1.1.

- Off by default and per plan. The plan's menu has "Daily reminder" with a time (default 7:00).
- Permission is asked only when the reader turns a reminder on, never at launch or when starting
  a plan. If the reader declines, the switch goes back off with one line: "Reminders are off in
  Settings." with a button to open the app's settings page.
- A local notification on the device: `UNCalendarNotificationTrigger` repeating at that hour on
  iOS; on Android a notification channel "Reading plan" and an exact-or-inexact alarm through
  `AlarmManager` (or WorkManager) that survives a reboot. No server, no push, nothing leaves the
  phone; the store privacy answers stay "Data not collected".
- The text is gentle and current: "Today in M'Cheyne's calendar: Genesis 1; Matthew 1; Ezra 1;
  Acts 1". Not "You missed…", never a count of days missed. If the reader's day is already done,
  that day's reminder is not shown (reschedule after each tick; on iOS, replace the pending
  request with tomorrow's).
- A paused, finished or dropped plan has no reminder. Tapping the notification opens that plan's
  day.

## What exists now

| What | Where |
|---|---|
| Calendar check | `tools/mcheyne_check.py`, `data/raw/mcheyne/`, `data/plans/mcheyne-1842.tsv` |
| Generator and plan files | `tools/build_plans.py`, `Geneva/Resources/reading-plans.json`, `Editions/<id>/Bundle/reading-plans.json` |
| Model hooks | `AppModel` (both platforms): `startPlan`, `setPlanReading`, the chapter-finished moments; tests `AppModelPlanTests` |
| Listening to a day (iOS) | `GenevaCore/Sources/GenevaCore/ListeningQueue.swift`, `ListeningModel` (queue section), `AppModel.listen(to:day:title:)`; the row in `ReadingPlansView.swift`; tests `ListeningQueueTests` |
| Plans in iCloud (iOS) | `GenevaCore/Sources/GenevaCore/PlanCloudSync.swift`, `Geneva/App/ICloudLibrary.swift`; tests `PlanCloudSyncTests` |
| Screens, iOS | `Geneva/Chrome/ReadingPlansView.swift`, `Geneva/App/PlanReminders.swift`, the row in `LibraryView.swift` |
| Screens, Android | `android/.../ui/Plans.kt`, the row in `LibrarySheet` |
| Core, iOS | `GenevaCore/Sources/GenevaCore/ReadingPlans.swift`, `PlanProgress.swift`; tests `ReadingPlanTests.swift` |
| Core, Android | `android/app/src/main/kotlin/com/manugames/geneva/core/ReadingPlans.kt`, `PlanProgress.kt`; tests `ReadingPlanTests.kt` |
