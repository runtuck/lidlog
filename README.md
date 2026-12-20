# Lidlog

**How much battery did your MacBook lose with the lid closed, and what woke it?**

Lidlog is a small, free menu bar app that answers that in plain English. Open the menu in the morning and you see
something like:

> Lost 8% in 8 h 36 min asleep, with 41 dark wakes, mostly Wi-Fi or Bluetooth chip.

Then it tells you what each wake reason means and what you can try.

![Lidlog menu](docs/screenshots/panel-light.png)

## What it does

- **Night report.** Every time your Mac sleeps: when it went to sleep, when you woke it, battery lost, drain per hour,
  how many times it woke in the dark (DarkWakes), how long it stayed awake, and the top reasons.
- **Plain English reasons.** Raw reasons like `wifibt`, `rtc/SleepService` or `rtc/Maintenance` become "Wi-Fi or
  Bluetooth chip", "Scheduled background task" or "Network upkeep", each with a short explanation and a hint.
  Scheduled wakes also name the process that asked for them. Unknown reasons show the raw text.
- **Can my Mac sleep right now?** Lists the apps currently stopping sleep. The menu bar icon turns into a coffee cup
  when something is keeping your Mac awake.
- **Settings check.** Flags settings that cost battery overnight, like Power Nap and Wake for network access, with a
  button that opens the right System Settings pane.
- **Timeline.** A detail window charts battery through the night with every wake on its own lane, plus a 7 day view.
- **Export.** Save or copy a night or the last 7 days as Markdown, handy for a forum post or a support ticket.
- **History that lasts.** macOS keeps its power log for only a few days. Lidlog keeps its own copy of each night for
  180 days, and notes the battery level at every sleep and wake so the numbers do not depend on the power log.

| | |
|---|---|
| ![Nights](docs/screenshots/detail-nights-light.png) | ![Week](docs/screenshots/detail-week-dark.png) |
| ![Right now](docs/screenshots/detail-live-dark.png) | ![Settings check](docs/screenshots/detail-settings-light.png) |

Screenshots use Lidlog's demo mode, so the numbers are made up.

## Private by design

- **One network request, and you can turn it off.** The only connection Lidlog makes is the update check: once a
  day it asks GitHub for the latest release of runtuck/lidlog. Nothing about you or your Mac is sent beyond the
  request itself. Turn off **Check for updates automatically** in Details > About to stop it. No analytics, no crash
  reporting, no accounts.
- **No admin password, no helper.** It runs as you and only reads: `pmset -g log`, `pmset -g assertions`,
  `pmset -g`, and the battery level from macOS.
- **Read only.** It never changes power settings, never runs `sudo`, and never quits or pauses other apps.
- **Your data stays on your Mac** in `~/Library/Application Support/Lidlog` (readable only by you).

## Install

Lidlog is free and open source, so it is not notarized by Apple. macOS will warn you the first time you open it.
That is expected.

1. Download the latest `Lidlog-x.y.z.zip` (for example `Lidlog-1.2.0.zip`) from the [Releases page](https://github.com/runtuck/lidlog/releases/latest).
2. Double-click the zip, then drag **Lidlog** into your **Applications** folder.
3. Open Lidlog. macOS says it cannot check it for malicious software. Click **Done** (or **OK**).
4. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to the Lidlog message.
   Confirm with **Open Anyway** (you may be asked for your password, which goes to macOS, not to Lidlog).

Prefer Terminal? This removes the download quarantine flag instead of steps 3 and 4:

```sh
xattr -dr com.apple.quarantine /Applications/Lidlog.app
```

Lidlog appears as a moon in your menu bar (it has no Dock icon). Turn on **Open at login** in its menu so it keeps
recording.

Each release lists SHA-256 checksums in `SHA256SUMS.txt`. To check your download:

```sh
shasum -a 256 ~/Downloads/Lidlog-*.zip
```

### Permissions

None. Lidlog does not ask for Accessibility, Full Disk Access, Screen Recording, Location or network access. The only
system prompt you may see is for **Open at login**, which macOS manages under System Settings > General > Login Items.

### Requirements

macOS 14 Sonoma or later, on Apple silicon or Intel. Lidlog works on desktop Macs too, but without a battery it only
shows sleep and wakes.

## First night

Lidlog reads the macOS power log, so you usually see recent nights right away. Battery numbers in that log can lag
during sleep on some Macs, so from the first night onward Lidlog records its own readings at every sleep and wake.
Your first fully accurate report arrives the morning after you install it.

## Updates

The menu has **Check for Updates**, and so does Details > About, which also shows your version. When a newer release
is out, the menu shows "Lidlog x.y.z is available" with an **Update to x.y.z…** button. After you confirm, it downloads it from this repo's GitHub release, checks it against
the release's published SHA-256, checks the app's bundle id, version and code signature, swaps it in for the old copy
in one step and opens it again. If anything fails, nothing is changed and the release page opens instead, so you can
update by hand. If Lidlog lives in a folder you cannot write to, it opens the release page too.

The checksum and the download come from the same GitHub release, and Lidlog is not notarized, so updates are only as
trustworthy as the runtuck/lidlog repository itself. If you prefer, turn off automatic checks and update by hand.

## Known limits

- **Nights before you install it** come only from the macOS power log. On some Macs that log keeps showing the same
  charge all through sleep. Lidlog then says "no reading" rather than claiming 0% drain, and uses the first fresh
  reading a few minutes after you wake when there is one.
- **Lidlog only sees what macOS logs.** Some wakes have vague reasons (for example `smc.sysState.Wake`), and some
  scheduled wakes do not say which app asked for them.
- **Restarts and shutdowns** during the night end the period early. If the log rotates in the middle of a night,
  that partial night is skipped rather than shown wrong.
- **Not notarized.** Lidlog is ad hoc signed, so macOS asks you to approve it once (see Install).

## Command line

Lidlog includes a `lidlog` command. The easy way to get it: open **Details > Settings** and click
**Install Command-Line Tool**. Lidlog links the tool from inside the app into `~/.local/bin`, in your home folder, so
no admin password is needed and it stays current when Lidlog updates. If Terminal then says `command not found`,
add this line to `~/.zshrc` and open a new Terminal window:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

Or do the same by hand: `mkdir -p ~/.local/bin && ln -sf /Applications/Lidlog.app/Contents/Helpers/lidlog ~/.local/bin/lidlog`.

Then:

```sh
lidlog report            # last night, in plain English
lidlog report --markdown # the same, as Markdown
lidlog week              # the last 7 days
lidlog nights            # one line per sleep period
lidlog live              # can my Mac sleep right now?
lidlog settings          # risky power settings
lidlog report --file saved-pmset-log.txt   # read a saved `pmset -g log`
```

Each release also has a standalone `lidlog-cli-x.y.z.zip`, for Macs without the app. Keep `lidlog` and the
`Lidlog_LidlogCore.bundle` folder next to each other.

## Build from source

You need Xcode 16 or later (Swift 6).

```sh
git clone https://github.com/runtuck/lidlog.git
cd lidlog
swift test                     # run the tests
scripts/build-app.sh           # builds dist/Lidlog.app, the CLI, zips and checksums
open dist/Lidlog.app
```

Useful launch options:

- `--demo` shows clearly fake demo data, for screenshots and videos.
- `--screenshots <folder>` renders the demo screens to PNG files and quits.

The app icon is drawn in code: `swift scripts/make-icon.swift Resources`.

## How it works

Lidlog reads `pmset -g log` and builds a sleep period from each `Sleep` line until a wake caused by you (lid,
keyboard, trackpad or power button). `DarkWake` lines in between are counted, and time awake runs from each DarkWake
to the next `Sleep` line. A short full wake that you did not cause, like a calendar alarm, stays inside the period.
A restart cuts the period short and is marked as such. Periods on the power adapter are shown but left out of drain
averages. See [docs/SPEC.md](docs/SPEC.md) for the details and edge cases.

The plain English text lives in [ReasonCatalog.json](Sources/LidlogCore/Resources/ReasonCatalog.json). Corrections
and new reasons are welcome as pull requests.

## Uninstall

1. Turn off **Open at login** in Lidlog's menu, then choose **Quit Lidlog**.
2. Drag `/Applications/Lidlog.app` to the Trash. If you installed the command-line tool, remove its link with
   `rm ~/.local/bin/lidlog` (or click **Remove** in Details > Settings first).
3. Optional: delete its data with `rm -rf ~/Library/Application\ Support/Lidlog` and its preferences with
   `defaults delete com.runtuck.lidlog`.

If you forgot step 1, remove Lidlog in System Settings > General > Login Items.

## License

MIT. See [LICENSE](LICENSE). Lidlog is an independent project and is not affiliated with Apple.

Useful apps. Free and open source.
