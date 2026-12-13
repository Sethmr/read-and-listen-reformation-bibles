# Scripture notifications

Seth, 2026-12-10 (relayed by the Geneva parent lane): "a daily scripture notification where it
selects a random scripture or one from a curated list and sends it every * hours/minutes/days
based on preference." All four apps, iOS and Android, off by default, local only. This file is the
Android side as built (branch `claude/android-all-four-cd2d59`); the rules are written so the iOS
lane can build the same (shared session notes, `study-reminder-rule.md`).

## What the reader sees

Laid out and worded as iOS's `Geneva/Chrome/ScriptureNoticeView.swift` (docs/REMINDERS.md), with
iOS's phrases, so both platforms share one set of translations.

- **Reading settings > Verse notifications**, under Study reminder. The row says when they come
  ("Every day, 8:00", "Mon, Fri, 8:00", "Every 3 hours"), and nothing while off.
- **The page:** **Send me a verse** (the switch); **Verses**: From a chosen list | Anywhere in the
  Bible; **How often**: Every day | Chosen days | Through the day. Every day and Chosen days:
  **Time** (8:00 at first), and for Chosen days **Days** with the weekday toggles (the study
  reminder's). Through the day, every day: **Interval** (every 30 minutes, every hour, every 2, 3,
  4, 6, 8 or 12 hours; 3 at first), **From** (8:00) and **Until** (21:00), the last verse coming at
  or before Until. Help line: "A verse on this device: from a list of well-known verses, none
  repeated until all have come, or from anywhere in the Bible. Tap it to open the verse."
- **Permission** as the study reminder: asked only when the switch is turned on.
- **The notice** ("Verse notifications" channel): title the reference ("John 3:16", "Psalm
  91:1–2"), text the verse in the edition's own words (modern letters if the reader chose them),
  as BigTextStyle so the whole verse shows when expanded and on a watch. A tap opens the reader at
  the verse (the app's `read` link). Each verse replaces the one before, so they never pile up.
- **Wear OS:** no watch app. A phone that bridges its notifications to a paired watch shows this
  one there through the system; the BigTextStyle text is what the watch shows.

## The verses

- **From a chosen list:** `Editions/scripture-verses.json`, one list for every edition and both
  platforms: references only (`BOOK.CHAPTER.VERSE`, or up to three verses of one chapter as
  `BOOK.CHAPTER.FIRST-LAST`), so each edition shows its own text and nothing is translated. The
  references are exactly those of iOS's `GenevaCore/.../CuratedVerses.swift` (437 well-known single
  verses, Genesis to Revelation, in canonical order); change both together. Rules, checked by
  `ScriptureTests.theListHoldsInEveryEdition` here and `ScriptureNoticeTests` on iOS, against all four
  editions: the verse exists, its chapter has the same number of verses everywhere (the French numbers
  some psalm titles as their own verse; Diodati and Martin divide some chapters differently), and no
  verse opens with a psalm's title or an acrostic letter ("A Psalme of David.", "BETH.", "He. Vau."),
  which the English and French print inside some verses without numbering them.
  Android bundles it as `data/scripture-verses.json` in every flavour; `tools/check_bundle.py`
  fails a bundle without it.
- **Order:** the list is shuffled with a seed kept on the device; each verse comes once before any
  comes again, and a new round never opens with the verse that closed the last
  (`ScriptureOrder`). A list that grows simply reshuffles.
- **Anywhere in the Bible:** a book drawn at random in proportion to its verses, then one of that book's
  verses that read on their own (`ScriptureRandom.standsAlone`), so only one book is read per
  verse; the choosing and posting run off the main thread (the receiver's `goAsync`). A verse reads
  on its own when it starts with a capital letter and ends
  a sentence (. ! ?), has 6 to 45 words, does not open with a word that leans on the verse before
  (And, But, For, Then, Therefore ... and their Spanish, Italian and French equivalents), and does
  not open with a psalm's title or an acrostic letter in that edition's own text (the curated list's
  rule, `ScriptureRandom.opensWithHeading`, the same pattern as iOS): Psalm 23:1 is skipped in Geneva
  and Martin, where the title is inside it, and kept in Reina-Valera and Diodati. The last 200 are not
  repeated.

## When

`ScriptureSchedule`: the next slot still ahead on a day it comes (every day, or the chosen days;
Every day and Chosen days: one slot at Time; Through the day: From, From + interval, ... up to
Until). An alarm that goes off more than an hour past its slot,
or after the next slot has begun, shows nothing (set before a change of clock or zone, or held back
too long); the next is set. One inexact alarm (`setAndAllowWhileIdle`), no exact-alarm permission;
Android may hold one back a few minutes, and allows such an alarm at most about every 9 minutes
while the phone dozes, well inside the 30-minute shortest gap. Set again at launch, after a
restart or update, and on a clock or time-zone change, with the reminders
(`Reminders.rescheduleAll`). Not shown while the app is in front.

A verse is not a reminder to read: the study reminder's rule (one reminder a day) does not count it
and is not changed by it.

## Privacy

The settings, the shuffle seed and position, and the recent random verses are in the app's own
preferences (`scripture`) on this device, in its Auto Backup like the other files; nothing is sent
anywhere and no permission is added. The store lane's policy sentence ("Notifications, if you turn
them on, are scheduled on your device, and nothing is sent from a server. If your phone shows its
notifications on a paired watch, they appear there too ...") covers it as built.

## Debug launches

`adb shell "am start -n <package>/com.manugames.geneva.MainActivity --es scripture 'curated|daily|08:30'"`,
`'curated|weekdays|08:30|135'` (1 = Monday) or `'anywhere|interval|180|08:00|21:00'` turns it on without the question (grant
POST_NOTIFICATIONS first); `--ez firescripture true` shows the next verse now.

Tests: `ScriptureTests.kt`.
