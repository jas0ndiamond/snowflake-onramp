# snowflake-onramp

Help people in countries that censor the internet reach the Tor network,
using your browser and a little of your bandwidth. This runs Tor's
[Snowflake](https://snowflake.torproject.org/) proxy on Linux, macOS or
Windows.

## Start

1. Download this folder and unpack it. On Windows: right-click the zip,
   choose **Extract All...**, and use the extracted folder.
2. Double-click the file for your computer:

   | Windows | macOS | Linux |
   |---|---|---|
   | `start-windows.cmd` | `start-macos.command`¹ | `start-linux.sh`² |

3. Your browser opens the Snowflake page. Click the **Enabled** switch.
   (A browser you haven't used before may first show its own welcome
   screen; finish or close that, then click **Enabled**.) A bug in Tor's
   page makes it forget this whenever the page loads, so click it again
   after each reload (see Daily refresh below).
4. Keep that tab open, in its own window. Closing it stops your Snowflake.
5. **Keep the computer awake.** Sleep, hibernation or shutting down stops
   your Snowflake, and it doesn't start again by itself. To keep helping, set
   the computer not to sleep while it's plugged in, and start Snowflake again
   after a restart.

¹ The first time, macOS may refuse to open it: right-click it, choose
**Open**, then **Open** again.
² If your file manager asks, choose **Run** (or **Run in Terminal**).

That's all. Nothing is installed, and nothing else on your computer is
changed.

## What to expect

- **Bandwidth:** at most about 2 Mbit/s (256 KiB/s, upload and download
  together). That's a ceiling of about 23 GB a day, or 680 GB in 30 days, if
  it were busy all the time; it is usually much less. On a metered
  connection, use a lower cap (`--ratelimit 128k`).
- **One person at a time** is helped through your connection.
- **Daily refresh:** the page reloads itself every 24 hours to get updates
  from the Tor Project, and because of that bug it comes back **off**. In
  your own browser, check the switch daily and turn it on again. With
  `--firefox` (below), the launcher notices and restarts its Firefox to
  turn it back on. Anyone connected at that moment pauses for about
  20 seconds and carries on through another Snowflake. Closing the tab has
  the same effect.
- **What's shared:** your internet connection, not your files or browsing.
  The people you help, and a censor looking for Snowflakes, can see your IP
  address; at worst it gets blocked inside the censoring country. See
  [doc/MANUAL.md → Risks](doc/MANUAL.md#risks).

## More options

Run `bin/snowflake.sh --help` (Linux/macOS) or `start-windows.cmd --help`
(Windows) for all of them. The main ones:

| Option | What it does |
|---|---|
| `--browser chrome` | Use a specific browser (`--list-browsers` shows what was found). |
| `--ratelimit 128k` | A lower bandwidth cap. |
| `--firefox` | Run in a separate, locked-down Firefox that this downloads (after asking; `-q` skips the question) and verifies, starts without a click, and keeps redacted logs. It opens a notes tab with the bandwidth figures and keeps the Snowflake tab from being slowed in the background. Good for leaving it running on a spare machine (64-bit Intel/AMD or ARM, such as a Raspberry Pi with a 64-bit system). |
| `--firefox --info-page` | Same, with a page explaining Snowflake around the switch. |
| `--extension` | A separate Firefox with Tor's Snowflake **extension** (latest version). The extension can't be bandwidth-capped. |
| `--generate-site DIR` | Write a web page you can put on your own website so visitors can run a Snowflake. |

The separate Firefox modes need a few common programs on Linux. If any are
missing, the launcher lists them and the packages that provide them, for you
to install your usual way; it never installs anything.

**Not for work or school computers.** Don't run this on a computer or
network someone else manages without their permission.

## Documentation

[QUICKSTART.md](QUICKSTART.md) has the commands for each way to run
Snowflake. All other documentation is in [`doc/`](doc/):

- [doc/MANUAL.md](doc/MANUAL.md): every mode and option, per-system
  requirements, where files are kept, how Firefox is verified, logs, the
  static site, assessments (LAN proxy, extensions, coexistence, risks),
  troubleshooting, and the macOS checklist.
- [doc/FINDINGS.md](doc/FINDINGS.md): factual discoveries and
  [gotchas](doc/FINDINGS.md#gotchas), each with status, date and evidence.
  Read the gotchas before changing the code. Add to this file whenever
  something new is found.

## Status

| System | Tested |
|---|---|
| Linux (Debian 13) | Automated tests; real runs of every mode. |
| Windows 10 (PowerShell 5.1 and 7) | Automated tests; real runs of `--firefox`, `--info-page`, `--extension` (headless, over SSH); browser detection. A visible-window run by a person is still to do. |
| macOS | **Not yet run on a Mac.** See the [macOS checklist](doc/MANUAL.md#macos-checklist). |

## For developers

```bash
bash tests/run.sh                                   # Linux, offline
shellcheck -x bin/*.sh lib/*.sh platform/*.sh tests/run.sh start-linux.sh start-macos.command
```
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1   # Windows
```

| Path | Purpose |
|---|---|
| `start-windows.cmd`, `start-macos.command`, `start-linux.sh` | What volunteers double-click; each runs `bin/snowflake.ps1` or `bin/snowflake.sh` and keeps its window open |
| `bin/snowflake.sh`, `bin/snowflake.ps1` | Entry points: detect the system, load the shared and platform code |
| `bin/snowflake-browser.sh` | Compatibility: `bin/snowflake.sh --firefox` |
| `lib/common.sh`, `lib/common.ps1` | Shared core: constants, messages, helpers, entry; loads the other `lib/` files |
| `lib/options`, `page`, `browser`, `firefox`, `cache`, `extension`, `profile`, `launch` (`.sh` and `.ps1`) | Shared logic by topic: options and help; page templates and `--generate-site`; default-browser mode; Firefox download and install; `--cache`; `--extension`; profile; logging, launch and cleanup |
| `platform/linux.sh`, `platform/macos.sh`, `platform/windows.ps1` | Browser detection, Firefox download/verification, launch |
| `lib/policies.json`, `lib/user.js` | Firefox lockdown and profile prefs |
| `lib/redact.rules` | Log redaction rules, shared by perl and .NET |
| `page/index.html.in`, `page/notes.html.in` | Info page and static-site template; notes-tab template |
| `tools/create_site_dist.sh`, `tools/apache-vhost.conf.in` | Build the deployable site (a directory, `.tar.gz` or `.zip`): the page, a QR code of its URL, and optionally an Apache vhost |
| `.github/workflows/pages.yml` | Test, build and publish the site to GitHub Pages |
| `tools/search-engines.sh` | After a Firefox update: check the search-engine policy still hides every engine except DuckDuckGo |
| `keys/mozilla-release-KEY.asc` | Pinned Mozilla release signing key (Linux) |
| `tests/run.sh`, `tests/run.ps1`, `tests/golden/` | Test suites; both check the same site-page and notes-page golden files |
| `doc/MANUAL.md`, `doc/FINDINGS.md` | Manual; findings and gotchas |
