# Lidlog launch video: YouTube metadata

Video file: `release/video/lidlog-launch-1080p.mp4` (1920x1080, 30 fps, 1 min 25 s, H.264 + AAC)
Thumbnail: `release/youtube/thumbnail.png` (1280x720)

## Title

Lidlog: where did your MacBook battery go overnight? (free, open source)

Shorter option: Lidlog: your Mac's night, in plain English

## Description

Download Lidlog (free): https://github.com/runtuck/lidlog/releases/latest
Source code: https://github.com/runtuck/lidlog

You close the lid at night and open it to a lower battery. Lidlog is a free, open source menu bar app for macOS that tells you, in plain English, what happened while your MacBook slept: how much battery it lost, how many times it woke in the dark, and what woke it.

What it does
- One sentence every morning: "Lost 8% in 8 h 36 min asleep, with 41 dark wakes, mostly Wi-Fi or Bluetooth chip."
- What woke it: each wake reason explained in plain English, with something you can try.
- Every wake on a timeline, under a battery chart for the night.
- Can your Mac sleep right now? The menu bar icon turns into a coffee cup when an app is keeping it awake.
- Settings check: finds settings like Power Nap and Wake for network access that can cost you battery, and opens the right pane in System Settings.
- Your whole week at a glance, with average drain per hour.
- Copy or save any night, or the week, as Markdown for a forum post or a support ticket.
- A command line tool too: `lidlog report`, `lidlog week`, `lidlog live`, `lidlog settings`.

Private by design
- No accounts, no analytics. The only network request is a daily update check to GitHub (since 1.1.0), which you can turn off.
- No admin password and no helper tools.
- Reads only. It never changes a setting and never quits an app.
- Everything stays on your Mac, in ~/Library/Application Support/Lidlog.

Install
1. Download Lidlog-1.0.0.zip from the link above and unzip it.
2. Drag Lidlog.app to your Applications folder.
3. Open it. macOS will say it cannot check the app, because Lidlog is free and not notarized by Apple. Click Done (or OK).
4. Open System Settings > Privacy & Security, scroll down, and click Open Anyway next to Lidlog. Confirm once.
   Or in Terminal: xattr -dr com.apple.quarantine /Applications/Lidlog.app
5. Lidlog appears in your menu bar as a small moon. Requires macOS 14 Sonoma or later.

Chapters
0:00 Where did your battery go?
0:10 Last night, in one sentence
0:25 What woke it, on a timeline
0:42 Can your Mac sleep right now? Plus a settings check
0:57 Your week, and Markdown export
1:09 Private by design, and where to get it

Lidlog is an independent project and is not affiliated with, endorsed by or sponsored by Apple Inc. Mac, MacBook and macOS are trademarks of Apple Inc. The video shows demo data.

Music: original soundtrack made for this video. No voiceover.

./ tuck: Useful apps. Free and open source.

## Tags

lidlog, macbook battery drain, macbook battery drain while sleeping, mac sleep battery, battery drain overnight, macos sleep, dark wake, darkwake, pmset, power nap, wake for network access, macbook battery life, mac menu bar app, free mac app, open source mac app, macos sonoma, macos utility, battery monitor mac, why is my macbook battery draining, mac won't sleep

## Pinned comment

Lidlog is free and open source: https://github.com/runtuck/lidlog/releases/latest

A few tips from building it:
- The first night after you install it gives the most accurate numbers, because Lidlog starts recording its own battery readings at sleep and wake. Before that it can only read the macOS power log, which on some Macs stops updating the charge during sleep.
- If you see dozens of "Wi-Fi or Bluetooth chip" wakes, try turning off Wake for network access in System Settings > Battery > Options.
- Found a wake reason Lidlog does not explain yet? Open an issue on GitHub with the line from `lidlog report` and I will add it.

## About 90 second outline (as cut)

| Time | Scene | On screen |
|---|---|---|
| 0:00 | Intro | "You closed the lid" kinetic text, night sky |
| 0:06 | Question | "So what happened overnight?" |
| 0:10 | Hero | App icon, "Lidlog. Your Mac's night, in plain English.", menu bar popover drops in |
| 0:18 | One sentence | Headline sentence and the four stat tiles, tiles pulse |
| 0:25 | What woke it | Details window scrolls through reasons and the wake table |
| 0:34 | Timeline | Battery chart with wake lanes, a sweep line moves across the night |
| 0:42 | Live | Menu bar icon turns into a coffee cup, live list of apps keeping the Mac awake |
| 0:50 | Settings | Settings check with risky settings highlighted |
| 0:57 | Week | Weekly bar chart and top reasons |
| 1:04 | Export | Markdown report types itself out |
| 1:09 | Private by design | Three privacy promises |
| 1:16 | End card | Icon, "Free and open source for macOS", github.com/runtuck/lidlog, "./ tuck", "Useful apps. Free and open source." |
