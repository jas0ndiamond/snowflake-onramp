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

3. The first time, it asks to download its own copy of Firefox from
   Mozilla (about 90 MB): type `y` and press Enter. It checks the download
   is genuine.
4. A separate Firefox window opens and Snowflake starts by itself; there's
   nothing to click. A notes tab explains how it runs. Your own browsers
   aren't touched.
5. Keep that Firefox window open. Closing it stops your Snowflake. About
   once a day it closes and reopens by itself (see Daily refresh below).
6. **Keep the computer awake.** Sleep, hibernation or shutting down stops
   your Snowflake, and it doesn't start again by itself. To keep helping, set
   the computer not to sleep while it's plugged in, and start Snowflake again
   after a restart.

¹ The first time, macOS may refuse to open it: right-click it, choose
**Open**, then **Open** again.
² If your file manager asks, choose **Run** (or **Run in Terminal**). On
Linux it needs a few common programs; if any are missing, it lists the
packages to install and stops.

That's all. Nothing is installed: the downloaded Firefox is kept in a cache
folder ([where](doc/MANUAL.md#where-things-are-kept)), and nothing else on
your computer is changed. To use your own browser instead, see
[More options](#more-options).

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
  The people you help can see your IP address, and so can a censor trying to
  find Snowflake proxies to block; at worst it gets blocked inside the
  censoring country. See
  [doc/MANUAL.md → Risks](doc/MANUAL.md#risks).

## More options

Run `bin/snowflake.sh --help` (Linux/macOS) or `start-windows.cmd --help`
(Windows) for all of them. The main ones:

| Option | What it does |
|---|---|
| *(none)* | From a terminal, `bin/snowflake.sh` with no options opens the Snowflake page in your **own default browser**: nothing to download, but you click **Enabled**, and again after every reload. (The double-click files run `--firefox` instead.) |
| `--browser chrome` | Use a specific browser (`--list-browsers` shows what was found). |
| `--ratelimit 128k` | A lower bandwidth cap. |
| `--firefox` | What the double-click files run. A separate, locked-down Firefox that this downloads (after asking; `-q` skips the question) and verifies, starts without a click, and keeps redacted logs. It opens a notes tab with the bandwidth figures and keeps the Snowflake tab from being slowed in the background. Good for leaving it running on a spare machine (64-bit Intel/AMD or ARM, such as a Raspberry Pi with a 64-bit system). |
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
- [doc/DEVELOPMENT.md](doc/DEVELOPMENT.md): running the tests, what has
  been tested on which system, and what each file does.
