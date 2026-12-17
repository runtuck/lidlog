# Changelog

All notable changes to Lidlog are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/),
and versions follow [Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-16

First release.

### Added

- Night report in the menu bar: battery lost while asleep, drain per hour, dark wake count, time awake in the dark
  and the top reasons, in plain English.
- Reason catalog with 26 explanations and "what you can try" hints. Scheduled wakes name the process that asked.
- "Can my Mac sleep right now?" with the apps holding sleep assertions. The menu bar icon changes when something
  blocks sleep.
- Settings check for Power Nap, Wake for network access, TCP keepalive, standby and sleep settings, with buttons that
  open System Settings.
- Detail window with a battery timeline and a wake timeline (Swift Charts), a 7 day view and every wake listed.
- Markdown export of a night or the last 7 days, to a file or the clipboard.
- Recorder that notes battery at each sleep and wake, and an archive that keeps 180 days of nights after the macOS
  log rotates.
- Open at login, first run note, and a `--demo` mode with clearly fake data.
- `lidlog` command line tool: `report`, `week`, `nights`, `live`, `settings`.
