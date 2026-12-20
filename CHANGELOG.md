# Changelog

All notable changes to Lidlog are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/),
and versions follow [Semantic Versioning](https://semver.org/).

## [1.2.0] - 2026-12-19

### Added

- **Install Command-Line Tool** in Details > Settings. The app now carries the `lidlog` command; the button links it
  into `~/.local/bin` in your home folder (no admin password), shows the PATH line to add if needed, and can remove
  it again. It never replaces a file that is not Lidlog's, only links to a copy in Applications, and clears the
  download flag on that one tool so Terminal does not ask about an app you already approved. The README explains
  both this and the manual way.

### Fixed

- The menu no longer calls an old sleep "Last night". It says "Last night" only for a sleep of two hours or more
  that ran through the small hours and ended in the past 18 hours, and otherwise "Last sleep" with when it ended,
  for example "Last sleep, 3 days ago".
- The menu and Details now pick the same period. The menu showed the latest long sleep while Details opened on the
  newest period of any length, so they could disagree. Details now opens on the period the menu shows.
- When a menu bar manager hides Lidlog's icon, the panel opened at the bottom left, partly off screen. It now opens
  under the icon when the icon is in the menu bar, and otherwise at the top right under the menu bar of the screen
  with the pointer, always fully on screen.
- Accessibility: every button and switch in the menu and in Details has a spoken label, and each row of Every wake
  reads its time, how long it was awake, its reason (with the raw text) and the battery.
- The README no longer names the 1.0.0 zips.

## [1.1.3] - 2026-12-17

### Changed

- Lidlog has its own accent color, the violet of its icon, for buttons, links and the night summary label, instead
  of the system blue.
- The welcome note now says the figures already come from the macOS power log and get more exact after tonight,
  instead of reading like you have to wait a night first.

### Fixed

- Automatic update checks stay silent. "Lidlog is up to date" and "Could not reach GitHub" now only appear after you
  click Check for Updates; a background check only shows something when an update is available.

## [1.1.2] - 2026-12-17

### Added

- Updating from the menu: when a new version is out, the menu shows **Update to x.y.z…** with a confirm step, and
  **Check for Updates** is in the menu too. The menu bar tooltip says when an update is available.

### Fixed

- Details and save panels no longer open on top of a full-screen app. While one is open, Lidlog becomes a normal
  app with a Dock icon, so macOS opens the window on your desktop (like Desk Deck and Finder). The Dock icon goes
  away again when the window closes. The menu itself still drops down wherever you click the menu bar icon.
  Details itself can no longer be made full screen.
- Settings… (Command-comma) in the app menu opens Details > Settings instead of an empty window.

## [1.1.1] - 2026-12-16

### Fixed

- `lidlog --version` printed 1.0.0. The version now lives in one place, and a test and the release workflow check it
  against `VERSION`.

## [1.1.0] - 2026-12-16

### Added

- Updates, like Desk Deck: **Check for updates automatically (once a day)** (on by default, off in Details > About),
  **Check for Updates**, and **Update to x.y.z…**, which downloads the release from GitHub, checks its SHA-256,
  bundle id, version and signature, replaces Lidlog in one step and restarts it. If anything fails, the release
  page opens instead. The menu shows when an update is available.

### Fixed

- The menu bar panel no longer has an empty band above its content, and it now has rounded corners with the system
  material, like other menu bar windows. It sits directly under the menu bar and sizes itself to its content.
- Escape and clicking elsewhere close the panel.

### Changed

- The update check is Lidlog's only network request. The privacy notes in the README and the app say so.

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
