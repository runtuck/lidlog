# Lidlog spec (1.0.0)

## One line

Lidlog tells you, in plain English, how much battery your MacBook lost while the lid was closed, how many times it
woke up in the dark, and what woke it.

## Users and goals

- A MacBook owner who closes the lid at night and finds the battery lower than expected in the morning.
- Wants an answer in five seconds ("lost 6% in 9 hours, 41 dark wakes, mostly Wi-Fi and Bluetooth"), plus a concrete
  thing to try.
- Does not want to read `pmset` output, run Terminal commands, or install anything privileged.

## Features

1. **Night report.** Each sleep period (from going to sleep to the moment you open the lid or press a key) with start,
   end, duration, battery lost, drain per hour, DarkWake count, total time awake in the dark, and top wake reasons.
   Periods on the power adapter are shown but marked and left out of drain averages.
2. **Reason catalog.** A bundled JSON catalog (about 25 entries) turns raw wake reasons like `wifibt` or
   `rtc/SleepService` into a short explanation and a "what you can try" hint. Unknown reasons show their raw text.
   Scheduled wakes also name the process that asked for them (from the `Wake Requests` lines).
3. **Live view.** "Can my Mac sleep right now?" lists the processes currently holding sleep assertions. The menu bar
   icon changes when something blocks idle sleep.
4. **Settings check.** Flags Power Nap, TCP keepalive, Wake for network access, standby off, and sleep disabled. Buttons
   open the matching System Settings pane. Read-only: Lidlog never changes settings or kills processes.
5. **Export.** A night or the last 7 days as Markdown, to a file (save panel) or the clipboard.
6. **Recorder.** While running, Lidlog writes battery percent at will-sleep and did-wake to
   `~/Library/Application Support/Lidlog/snapshots.jsonl`, and archives parsed nights to `nights.json`, so history
   outlives `pmset` log rotation. Recorder readings beat log readings when both exist.
7. **Detail window.** Night list, drain timeline (Swift Charts) with DarkWake markers, reasons with hints, wake list.
8. **Open at login** toggle (SMAppService). First-run note. Hidden `--demo` launch argument with clearly fake data.
9. **CLI.** `lidlog report` (last night), `lidlog week`, `lidlog live`, `lidlog settings`, `--markdown`, `--demo`,
   `--file <path>` to read a saved log.

## Non-goals

- No fixing things: no killing processes, no `pmset` writes, no sudo, no helper tool.
- No telemetry, no accounts. The only network request is the update check (see Updates).
- No Intel-specific tuning, no iOS app, no notifications in 1.0.

## Data sources

- `/usr/bin/pmset -g log`: Sleep, Wake, DarkWake, Wake Requests lines. Assertion lines are skipped quickly.
- `/usr/bin/pmset -g assertions`: live assertions.
- `/usr/bin/pmset -g`: current settings.
- IOKit: `IORegisterForSystemPower` for sleep and wake events, `IOPSCopyPowerSourcesInfo` for battery percent.

All processes are launched by absolute path with an argument array, never through a shell.

## How a sleep period is built

- Starts at the first `Sleep` line after the Mac was fully awake. Back-to-sleep lines ("Maintenance Sleep", "Sleep
  Service Back to Sleep") never start a period: if the log begins mid-night after rotation, that partial night is
  skipped so it cannot duplicate the archived copy.
- `DarkWake` lines inside it are counted; time awake runs from each DarkWake to the next Sleep line.
- Ends at a `Wake` line caused by you (lid, keyboard, trackpad, power button, user activity). A full wake not caused by
  you that goes back to sleep within 10 minutes stays inside the period. One that stays awake ends the period as
  "woke on its own".
- A restart or shutdown line, or a new real Sleep line (Clamshell, Idle, Software) with no wake in between, ends the
  period as "interrupted". A back-to-sleep line with no DarkWake before it keeps the same period going.
- Archive merge drops a period that starts inside an earlier one (the earlier start is the complete copy).
- Periods shorter than 10 minutes are hidden from the report (kept in the data).
- "Last night" is the most recent period of 2 hours or more, or the latest period if none is that long.

## UX

- Menu bar popover, about 360 pt wide: headline sentence, four stat tiles, top 3 reasons, live status row, settings
  warning count, actions (Details, Export, Refresh), Open at login, Quit, footer "Useful apps. Free and open source."
- Detail window with tabs: Nights, Live, Settings check, About.
- Empty states: no battery (desktop Mac), no sleep periods yet, `pmset` failed, all nights on power.
- Light and dark mode, VoiceOver labels on tiles, icons and chart, system text styles so Dynamic Type-ish scaling
  applies where macOS supports it.

## Edge cases

- Whole night on AC: shown, marked "on power", no drain figures.
- Charger plugged in before you wake it: drain measured up to the plug-in.
- Power log charge flat for an hour or more through every dark wake, with no Lidlog readings: "no reading", left out
  of averages, never "0% drain". When the wake line repeats the old charge, the first lower battery reading within
  10 minutes after the wake is used as the end charge.
- `--file` logs never get this Mac's recorded readings laid over them.
- Restart mid-night: marked interrupted, figures up to the last reading.
- Clamshell with external display (no sleep): nothing to report for that time.
- Standby or hibernate: noted as "deep sleep reached".
- Unparseable or truncated lines: skipped and counted, never crash.
- `pmset` missing or returns nothing: clear error state.
- Battery charge going up during sleep (charging): drain clamps at 0.
- Time zone changes: timestamps keep their offsets.

## Updates

- Automatic check at most once a day (retry after an hour on failure), on by default like Desk Deck, off-able in
  Details > About. "Check for Updates" asks right away.
- One HTTPS GET to `https://api.github.com/repos/runtuck/lidlog/releases/latest`, ephemeral session (no cookies,
  cache or credentials), User-Agent `Lidlog-update-check`, TLS 1.2+.
- Release JSON is accepted only for a final release whose tag is a plain version, whose page and assets are under
  `https://github.com/runtuck/lidlog/releases/`. Redirects only to github.com and GitHub's release storage hosts.
- Update: download `SHA256SUMS.txt` and `Lidlog-<version>.zip` (64 MB cap), compare SHA-256, unzip with
  `/usr/bin/ditto`, require exactly `Lidlog.app` with bundle id `com.runtuck.lidlog`, the release's version and a
  valid code signature, stage it next to the installed copy, swap with `replaceItemAt`, relaunch once the old process
  has quit. Any failure leaves the installed app alone and opens the release page. Nothing downloaded is run as a
  script.
- Trust: the checksum comes from the same release, so it protects against corrupted or swapped downloads, not
  against a compromised GitHub account. Ad hoc signing proves integrity, not identity.

## Performance

- Parsing runs off the main thread. A 30 MB log parses in under a second on Apple silicon (Assertion lines are dropped
  by a cheap prefix check).
- Live view refreshes every 30 seconds only while the popover or window is visible, plus once a minute for the icon.
