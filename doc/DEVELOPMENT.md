# Development

How to test snowflake-onramp, what has been tested where, and what each
file does. Read the [gotchas](FINDINGS.md#gotchas) before changing the code.

## Tests

From the repository root:

```bash
bash tests/run.sh                                   # Linux, offline
shellcheck -x bin/*.sh lib/*.sh platform/*.sh tests/run.sh start-linux.sh start-macos.command
```
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1   # Windows
```

Run `tests\run.ps1` under both Windows PowerShell 5.1 (`powershell`) and
PowerShell 7 (`pwsh`). Both suites check the same golden files in
`tests/golden/`, so the site page and notes tab must come out byte-identical
on every system. After changing a template in `page/`, regenerate the golden
files and review their diff.

## Status

| System | Tested |
|---|---|
| Linux (Debian 13) | Automated tests; real runs of every mode. |
| Windows 10 (PowerShell 5.1 and 7) | Automated tests; real runs of `--firefox`, `--info-page` and `--extension` (headless, over SSH); browser detection. Desktop runs in a logged-in session of `start-windows.cmd --firefox` and `--firefox --info-page`, checked by screenshot (2026-11-29). A double-click by a person is still to do. |
| macOS | **Not yet run on a Mac.** See the [macOS checklist](MANUAL.md#macos-checklist). |

Not yet observed end to end on any system: `--firefox` restarting Firefox
after the page's real 24-hour reload. It is tested with a stub Firefox
([FINDINGS](FINDINGS.md#the-badge-forgets-consent-on-every-load)).

## Files

| Path | Purpose |
|---|---|
| `start-windows.cmd`, `start-macos.command`, `start-linux.sh` | What volunteers double-click; each runs `bin/snowflake.ps1` or `bin/snowflake.sh` (with `--firefox` when given no options) and keeps its window open. `start-windows.cmd` must keep CRLF line endings (`.gitattributes`) |
| `bin/snowflake.sh`, `bin/snowflake.ps1` | Entry points: detect the system, load the shared and platform code |
| `bin/snowflake-browser.sh` | Compatibility: `bin/snowflake.sh --firefox` |
| `lib/common.sh`, `lib/common.ps1` | Shared core: constants, messages, helpers, entry; loads the other `lib/` files |
| `lib/options`, `page`, `browser`, `firefox`, `cache`, `extension`, `profile`, `launch` (`.sh` and `.ps1`) | Shared logic by topic: options and help; page templates and `--generate-site`; default-browser mode; Firefox download and install; `--cache`; `--extension`; profile; logging, launch, restart and cleanup |
| `platform/linux.sh`, `platform/macos.sh`, `platform/windows.ps1` | Browser detection, Firefox download/verification, launch |
| `lib/policies.json`, `lib/user.js` | Firefox lockdown and profile prefs |
| `lib/redact.rules` | Log redaction rules, shared by perl and .NET |
| `page/index.html.in`, `page/notes.html.in` | Info page and static-site template; notes-tab template |
| `page/favicon.png` | The pages' favicon, embedded in both templates as a `data:` URI (a test checks they match) |
| `tools/create_site_dist.sh`, `tools/apache-vhost.conf.in` | Build the deployable site (a directory, `.tar.gz` or `.zip`): the page, a QR code of its URL, and optionally an Apache vhost |
| `.github/workflows/pages.yml` | Test, build and publish the site to GitHub Pages (started by hand) |
| `tools/search-engines.sh` | After a Firefox update: check the search-engine policy still hides every engine except DuckDuckGo |
| `keys/mozilla-release-KEY.asc` | Pinned Mozilla release signing key (Linux) |
| `tests/run.sh`, `tests/run.ps1`, `tests/golden/` | Test suites; both check the same site-page and notes-page golden files |
| `doc/MANUAL.md`, `doc/FINDINGS.md`, `doc/DEVELOPMENT.md` | Manual; findings and gotchas; this file |
