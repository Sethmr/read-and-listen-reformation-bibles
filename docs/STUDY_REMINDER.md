# The study reminder (Android)

Seth, 2026-12-10: "optional notifications to remind the user to study the bible at the same time
on chosen days of the week or every day if desired". All four apps. Built on iOS by the
`bibles-ios` lane (its `docs/REMINDERS.md`, branch `claude/ios-siblings-parity-afda0d`); this
file is the Android side (branch `claude/android-all-four-cd2d59`), which follows the iOS design,
wording and rule. The two lanes compared notes in the shared session notes
(`study-reminder-rule.md`). The phrases and their Spanish, Italian and French translations are
the iOS lane's, taken word for word so both platforms and both branches agree.

## What the reader sees

- **Reading settings > Study reminder.** The row shows when it comes ("Every day, 7:00",
  "Mon, Wed, Fri, 7:00"), and nothing while it is off. Off by default.
- **The page:** **Remind me to read** (the switch), **Time** (7:00 at first), **Repeat**: Every
  day or Chosen days (starting from Monday to Friday), and with Chosen days a toggle for each
  weekday, from the first day of the week of the phone's region, named in the app's language. The
  last day cannot be turned off. Under it: "A notice on this device at this time, naming today's
  reading in your plan, or where you are reading. On the days it comes, it takes the place of a
  plan's daily reminder. None comes on a day you have already finished a plan reading."
- **Permission** (Android 13 and later, POST_NOTIFICATIONS) is asked for only when the switch is
  turned on. Refused, or with notifications off for the app, the switch goes back off with
  "Reminders are off in Settings." and Open Settings (the app's notification page).
- **The notice** ("Study reminder" channel): title **Time to read**; text "M'Cheyne's calendar,
  December 10: Genesis 11; Matthew 10; Ezra 10; Acts 10" while a plan is followed (the first plan
  not paused or finished, with a reading of the day not done), else "Carry on from John 3:16." A
  tap opens the reader at that reading, or at the reader's place, with any sheet closed.

## How it combines with the plans' reminders (the iOS rule, `ReminderDay` in `core/StudyReminderSchedule.kt`)

The reader is never reminded twice in a day:

1. On a day the study reminder covers (on, and that weekday chosen) it is that day's only notice.
   The plans' reminders are not set for that day; the study reminder names today's plan reading
   instead.
2. On the other days each plan with a reminder gets its own, as before.
3. None today once the reader has finished a plan reading today (the study reminder: any plan; a
   plan's reminder: that plan).
4. A paused, finished or dropped plan has no reminder.

Scripture notifications (docs/SCRIPTURE_NOTIFICATIONS.md) are not reminders and are outside this
rule.

## The alarm

One inexact alarm (`AlarmManager.setAndAllowWhileIdle`, RTC_WAKEUP) for the next reminder only.
No SCHEDULE_EXACT_ALARM or USE_EXACT_ALARM: Android 14 and later deny the first by default and
Play allows the second only for alarm-clock and calendar apps; a reminder to read may come a few
minutes late. When it goes off the receiver (`PlanReminderReceiver`, which serves every reminder)
shows it unless a plan reading was finished today, the app is in front, or the alarm is more than
three hours after its time (set before a change of clock or zone, or the phone was off); then it
sets the next. Times are built from the date and the clock time, so summer time keeps the hour and
a new time zone gets the chosen hour there. Every reminder's alarm is set again when the app
starts, when the plans or this setting change, after a restart (`BOOT_COMPLETED`), after an
update (`MY_PACKAGE_REPLACED`), and on `TIME_SET` and `TIMEZONE_CHANGED`.

The time and days are in the app's own preferences (`study_reminder`), on this device only (in
Auto Backup like the app's other files). Nothing leaves the phone: no server, no push, no new
permission (POST_NOTIFICATIONS and RECEIVE_BOOT_COMPLETED were already declared for the plans'
reminders).

Differences from iOS, by platform only: iOS schedules the next seven days of one-off requests and
refreshes them when the app comes and goes; Android sets one alarm and works out the notice when it
goes off, so its text is always current. Android does not show a reminder while the app is in
front (as its plans' reminders never did).

Tests: `StudyReminderTests.kt`.

## Verified (2026-12-10, emulator only)

On a phone emulator, in the French app: the permission question appears only when the
switch is turned on; a real alarm showed the notice and tapping it opened the reader's place; the
alarm was set again after a reboot and after moving the device to Tokyo time. Those runs were of the
first design (study and plan reminders each once a day); the converged rule (a plan reading is the
study day's only notice, a finished reading stops it) is covered by unit tests, and the settings row
and page were checked on the emulator in French and Italian after the change. No real phone.

## Debug launches

`adb shell pm grant <package> android.permission.POST_NOTIFICATIONS`, then
`adb shell "am start -n <package>/com.manugames.geneva.MainActivity --es studyreminder '20:30|67'"`
(days 1 = Monday ... 7 = Sunday; quote the `|` for the device shell) sets it without the question;
`--es firereminder study` shows it now by its rules.
