#!/usr/bin/env python3
"""Builds release/review/index.html, a local page for reviewing the Lidlog 1.0.0 release before anything is pushed.

Run from anywhere:  python3 release/review/build.py
Then serve it on this Mac only:  python3 -m http.server 8765 --bind 127.0.0.1 --directory release/review
Needs pandoc for the Markdown previews. Links media and the dist/ zips into release/review (git-ignored).
"""
import html
import os
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def link(name: str, target: Path) -> None:
    dest = HERE / name
    if dest.is_symlink() or dest.exists():
        dest.unlink()
    dest.symlink_to(os.path.relpath(target, HERE))


def md(path: Path, image_prefix_from: str = "", image_prefix_to: str = "") -> str:
    text = path.read_text()
    if image_prefix_from:
        text = text.replace(image_prefix_from, image_prefix_to)
    # pandoc escapes raw HTML in the source, so nothing in these files can script the page.
    out = subprocess.run(["pandoc", "-f", "gfm-raw_html", "-t", "html"], input=text, capture_output=True,
                         text=True, check=True)
    return out.stdout


link("screenshots", ROOT / "docs" / "screenshots")
link("video", ROOT / "release" / "video")
link("youtube", ROOT / "release" / "youtube")
link("files", ROOT / "dist")
link("icon.png", ROOT / "Resources" / "AppIcon-1024.png")

version = (ROOT / "VERSION").read_text().strip()
sums = {}
for line in (ROOT / "dist" / "SHA256SUMS.txt").read_text().splitlines():
    digest, name = line.split()
    sums[name] = digest
report = (ROOT / "release" / "review" / "lidlog-report.txt")
report_text = report.read_text() if report.exists() else ""

shots = [
    ("menu-light.png", "Menu bar popover (light)"), ("menu-dark.png", "Menu bar popover (dark)"),
    ("detail-nights-light.png", "Night detail (light)"), ("detail-nights-dark.png", "Night detail (dark)"),
    ("detail-week-light.png", "Last 7 days (light)"), ("detail-week-dark.png", "Last 7 days (dark)"),
    ("detail-live-light.png", "Can my Mac sleep right now? (light)"), ("detail-live-dark.png", "Live (dark)"),
    ("detail-settings-light.png", "Settings check (light)"), ("detail-settings-dark.png", "Settings check (dark)"),
    ("detail-about-light.png", "About"),
]

downloads = "".join(
    f'<tr><td><a href="files/{html.escape(n)}" download>{html.escape(n)}</a></td>'
    f'<td>{(ROOT / "dist" / n).stat().st_size / 1_000_000:.1f} MB</td><td><code>{d}</code></td></tr>'
    for n, d in sums.items())

REVIEW = """
<h3>Tests</h3>
<ul>
<li><b>55 of 55 XCTest tests pass</b> (<code>swift test</code>): parser, night building, edge cases, reason catalog,
live state, settings check, storage, report text, failure paths, and 16 regression tests for review findings.</li>
<li>Fixtures: a scrubbed real night from this Mac (80 dark wakes, process names neutralized), real
<code>pmset -g assertions</code> and settings output, and a synthetic log with AC all night, a restart, standby and
hibernate, a calendar full wake, garbage lines, a bad date, a +0100 offset, charging during sleep, a missing wake
and Charge:200%.</li>
<li>Real run on this Mac: 31 MB power log, peak memory footprint about 36 MB in the CLI, app idle at 0.0% CPU.
Data folder is 0700 with 0600 files.</li>
<li>Universal binary (arm64 and x86_64), ad hoc signed with hardened runtime, <code>codesign --verify --strict</code>
passes.</li>
</ul>
<h3>Security review: pass, no high findings. All 12 findings fixed</h3>
<ol>
<li>Medium: restart details from the log were not cleaned. Now stripped of control characters, and all CLI output
is filtered too.</li>
<li>Medium: Markdown injection from log text in exports. One escaper now covers every Markdown character and line
breaks, used for headlines, verdicts, table cells and bullets.</li>
<li>Low: <code>--file</code> accepted FIFOs and devices. Now regular files only, read through a handle with a 256 MB
cap.</li>
<li>Low: on a pmset read error the child was waited on without being stopped. It is now terminated first.</li>
<li>Low: memory about 3x the log size. Now parsed straight from bytes with read(2) into one buffer.</li>
<li>Low: assertion duration parse could overflow. Hours are capped.</li>
<li>Low: snapshot file went back to 0644 after compaction, and Show Data Folder could create a 0755 folder. Both fixed.</li>
<li>Low: archive merge read outside its lock. One lock now covers read, merge and write, plus a cross-process
flock so the app and CLI cannot overwrite each other.</li>
<li>Low: a dev flag started a second recorder. The flag is removed.</li>
<li>Low: willSleep ordering. Kept as read, then allow sleep (the reading is one IOKit call and a short append, and
macOS stops waiting after 30 s), so the reading is not lost.</li>
<li>Low: fixtures revealed app names and pids. Neutralized.</li>
<li>Low: actions/checkout was not pinned. Pinned to the v4.2.2 commit SHA.</li>
</ol>
<h3>Code review: 18 findings, all fixed</h3>
<ul>
<li><b>High:</b> stale power log charges showed as 0.0% drain. Now "no reading", left out of averages, and the
first fresh reading after wake is used when there is one.</li>
<li><b>High:</b> log rotation mid-night created a fake partial night and archive duplicates. Back-to-sleep lines no
longer start nights, and the archive drops overlapping nights.</li>
<li><b>Medium:</b> a missing DarkWake line split a night; the app could reload during every dark wake (now only on
full wakes from NSWorkspace); full wakes you did not cause were labelled as yours (new "woke on its own"); the
first-run note never showed; <code>--file</code> logs got this Mac's readings.</li>
<li><b>Low:</b> USB-C charger labelled "USB device"; wrong requester on some maintenance wakes; Open at login toggle
not refreshing; end-of-log wake time lost; week export file name; same-second ordering; duplicate wake row IDs;
unescaped Markdown headline; snapshot permissions; one AC reading wiping a night's drain (now measured up to
plug-in); live list refresh every 30 s while visible.</li>
</ul>
<h3>UX and accessibility (two passes)</h3>
<ul>
<li>Light and dark checked on every screen. Equal tile heights, no number grouping on pids, week bars keep separate
nights apart, Wi-Fi and USB keep their capitals mid-sentence.</li>
<li>VoiceOver labels and values on tiles, reason rows, chart marks and the menu bar icon. Colour is never the only
signal: every coloured mark has a text label or value.</li>
<li>Empty and error states: no battery, no nights yet, pmset failed, all nights on power, power log never moved.</li>
</ul>
<h3>Known limits</h3>
<ul>
<li>Nights before install rely on the macOS power log, which on this Mac does not update the charge during sleep.
Lidlog records its own readings from the first night.</li>
<li>Wake reasons are only as good as what macOS logs.</li>
<li>Not notarized (ad hoc signed): users approve it once in Privacy &amp; Security.</li>
</ul>
"""

youtube_html = md(ROOT / "release" / "youtube.md")
readme_html = md(ROOT / "README.md", "docs/screenshots/", "screenshots/")
changelog_html = md(ROOT / "CHANGELOG.md")
push_html = md(ROOT / "release" / "push-commands.md")
gallery = "".join(f'<figure><a href="screenshots/{n}"><img src="screenshots/{n}" alt="{html.escape(c)}" loading="lazy"></a>'
                  f'<figcaption>{html.escape(c)}</figcaption></figure>' for n, c in shots)

page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Lidlog {version} release review</title>
<style>
:root {{ color-scheme: light dark; --bg:#f5f5f7; --card:#fff; --ink:#1d1d1f; --mute:#6e6e73; --line:#d2d2d7; --accent:#6a5cff; }}
@media (prefers-color-scheme: dark) {{ :root {{ --bg:#121218; --card:#1c1c24; --ink:#f5f5f7; --mute:#a1a1a6; --line:#33333d; --accent:#8b7cff; }} }}
* {{ box-sizing: border-box; }}
body {{ margin:0; font: 16px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif; background:var(--bg); color:var(--ink); }}
header {{ padding:48px 6vw 24px; display:flex; gap:24px; align-items:center; }}
header img {{ width:88px; height:88px; }}
h1 {{ margin:0; font-size:40px; letter-spacing:-.02em; }}
header p {{ margin:4px 0 0; color:var(--mute); }}
nav {{ position:sticky; top:0; z-index:2; background:color-mix(in srgb, var(--bg) 85%, transparent); backdrop-filter: blur(12px);
  padding:10px 6vw; border-bottom:1px solid var(--line); display:flex; gap:18px; flex-wrap:wrap; font-size:14px; }}
nav a {{ color:var(--ink); text-decoration:none; opacity:.8; }} nav a:hover {{ opacity:1; color:var(--accent); }}
main {{ padding:24px 6vw 80px; display:grid; gap:28px; }}
section {{ background:var(--card); border:1px solid var(--line); border-radius:18px; padding:28px 32px; }}
section > h2 {{ margin-top:0; font-size:26px; letter-spacing:-.01em; }}
video, .thumb {{ width:100%; max-width:1100px; border-radius:12px; display:block; background:#000; }}
.gallery {{ display:grid; grid-template-columns:repeat(auto-fill, minmax(300px, 1fr)); gap:18px; }}
figure {{ margin:0; }} figure img {{ width:100%; border-radius:10px; border:1px solid var(--line); }}
figcaption {{ font-size:13px; color:var(--mute); margin-top:6px; }}
table {{ border-collapse:collapse; width:100%; font-size:14px; }} td, th {{ border-bottom:1px solid var(--line); padding:8px 10px; text-align:left; vertical-align:top; }}
code, pre {{ font: 13px/1.5 ui-monospace, "SF Mono", Menlo, monospace; }}
pre {{ background:color-mix(in srgb, var(--ink) 6%, transparent); padding:14px 16px; border-radius:10px; overflow:auto; }}
.md img {{ max-width:100%; border-radius:10px; }}
.md blockquote {{ margin:0; padding-left:16px; border-left:3px solid var(--accent); color:var(--mute); }}
.cmd {{ white-space:pre-wrap; }}
.pill {{ display:inline-block; background:var(--accent); color:#fff; border-radius:999px; padding:2px 12px; font-size:13px; font-weight:600; }}
</style></head><body>
<header><img src="icon.png" alt="">
<div><h1>Lidlog {version} <span class="pill">local review</span></h1>
<p>Everything below is on this Mac only. Nothing has been pushed, uploaded or published.</p></div></header>
<nav><a href="#video">Video</a><a href="#thumbnail">Thumbnail</a><a href="#screenshots">Screenshots</a>
<a href="#youtube">YouTube metadata</a><a href="#review">Tests and reviews</a><a href="#report">lidlog report</a>
<a href="#download">Download</a><a href="#push">Push commands</a><a href="#readme">README</a><a href="#changelog">Changelog</a></nav>
<main>
<section id="video"><h2>Launch video</h2>
<video controls preload="metadata" poster="youtube/thumbnail.png" src="video/lidlog-launch-1080p.mp4"></video>
<p><code>release/video/lidlog-launch-1080p.mp4</code>, 1920x1080, 30 fps, 1 min 25 s. Original synthesized soundtrack, no voiceover, demo data only.</p></section>
<section id="thumbnail"><h2>YouTube thumbnail</h2><img class="thumb" src="youtube/thumbnail.png" alt="Thumbnail: Where did your battery go overnight?">
<p><code>release/youtube/thumbnail.png</code>, 1280x720.</p></section>
<section id="screenshots"><h2>Screenshots (demo mode)</h2><div class="gallery">{gallery}</div></section>
<section id="youtube" class="md"><h2>YouTube metadata</h2>{youtube_html}</section>
<section id="review"><h2>Tests, security review and code review</h2>{REVIEW}</section>
<section id="report"><h2>lidlog report on this Mac</h2><pre>{html.escape(report_text)}</pre></section>
<section id="download"><h2>Download</h2><table><tr><th>File</th><th>Size</th><th>SHA-256</th></tr>{downloads}</table>
<p>Check on the command line: <code>cd dist &amp;&amp; shasum -a 256 -c SHA256SUMS.txt</code></p></section>
<section id="push" class="md"><h2>Push commands</h2>{push_html}</section>
<section id="readme" class="md"><h2>README preview</h2>{readme_html}</section>
<section id="changelog" class="md"><h2>Changelog</h2>{changelog_html}</section>
</main></body></html>
"""
(HERE / "index.html").write_text(page)
print(f"Wrote {HERE / 'index.html'}")
