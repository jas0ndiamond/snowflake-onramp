# Manual

How to use snowflake-onramp on Linux, macOS and Windows, what each
mode does, and the assessments behind it. The evidence (source references,
test dates) is in [doc/FINDINGS.md](FINDINGS.md); this manual links there
rather than repeating it.

## Starting it

| System | Double-click | From a terminal |
|---|---|---|
| Windows 10/11 | `start-windows.cmd` (extract the zip first) | `powershell -ExecutionPolicy Bypass -File bin\snowflake.ps1 [options]` |
| macOS | `start-macos.command` (first time: right-click → Open) | `bin/snowflake.sh [options]` |
| Linux | `start-linux.sh` (choose "Run" if asked) | `bin/snowflake.sh [options]` |

The double-click files run the same entry script and keep their window
open at the end so messages can be read. With no options (a double-click)
they run `--firefox`: Snowflake starts by itself, and the launcher turns it
back on after the page's daily reload (see [The badge page](#the-badge-page)),
which the default-browser mode can't do. Options given to them are passed
on unchanged, so `start-windows.cmd --ratelimit 128k` is the default-browser
mode; add `--firefox` to keep the separate Firefox. On Linux the
double-click therefore needs `--firefox`'s programs
([Requirements](#requirements)). `bin/snowflake-browser.sh`
still works and means `bin/snowflake.sh --firefox`.

On Windows, double-clicking `start-windows.cmd` inside the zip, without
extracting it first, makes Explorer copy only that one file to a temporary
folder. The `.cmd` checks for `bin\snowflake.ps1`, `lib\common.ps1` and
`platform\windows.ps1` in its folder, and if they're missing it explains how to
use **Extract All** instead of failing with a PowerShell error.

**Whatever the mode, Snowflake runs only while the computer is awake.**
Sleep, hibernation, shutdown or a closed laptop lid stops it, and nothing
starts it again. The launcher says so when it starts, and so do the info page
and the notes tab. To help around the clock, set the computer not to sleep
while it's plugged in, and start Snowflake again after a restart.

## Modes

| Option | What happens | Cap | Consent | Logs | Needs |
|---|---|---|---|---|---|
| *(none)* | Opens the Snowflake page in your default browser. If that browser isn't used for Snowflake (Tor Browser and Internet Explorer can't run it; Microsoft Edge isn't used, by project decision) or can't be identified, uses the first installed of Firefox, Chrome, Brave, Safari, Vivaldi, Opera, Chromium, DuckDuckGo. Edge is never opened, and `--browser edge` is refused. | yes (`ratelimit`) | one click on **Enabled** | none (browser console only) | nothing |
| `--browser NAME` | Same, in a browser you name. `--list-browsers` shows what was found. | yes | one click | none | nothing |
| `--firefox` | A separate, locked-down Firefox, downloaded and verified by the launcher, in a fresh profile. | yes | pre-set, no click | redacted, kept 7 days | see [Requirements](#requirements) |
| `--firefox --info-page` | Same, but the window shows a page explaining Snowflake around the switch. | yes | pre-set | redacted | same |
| `--extension` | A separate Firefox with the **latest Snowflake extension** from addons.mozilla.org, Tor's recommended way to run Snowflake in a browser. | **no** (the extension can't be capped) | pre-set | redacted | same |
| `--generate-site DIR` | Writes `DIR/index.html` for a web server. Opens nothing. See [Static site](#static-site). | yes | each visitor clicks | none | nothing |

Running in your own browser is the simplest and needs no downloads, but the
tab must stay open, the browser may slow it when hidden, and nothing is
logged. The separate Firefox modes are for a dedicated, unattended setup.
Started without a terminal (at login, from a service), add `-q`: otherwise
the launcher can't ask before downloading, so it never fetches Firefox
updates and keeps running the cached version.

## Options

| Option | Default | Effect |
|---|---|---|
| `--ratelimit N[k\|m]` | `256k` | Bandwidth cap in bytes/s, **upload + download combined** (k = KiB, m = MiB). Minimum `10k`. `256k` ≈ 2.1 Mbit/s. Not used by `--extension`. |
| `--ratelimit off --allow-uncapped` | | No cap. Both flags are required. |
| `--debug` / `--no-debug` | **on** | The page's `debug=1`: SDP and broker detail in its console (and so in the log, redacted). |
| `--silent` / `--no-silent` | off | `silent=1` stops the "leave page?" question when closing while a user is connected. |
| `-q` / `--quiet` | off | Download Firefox without asking (answers yes to the download question). Separate Firefox modes only. Doesn't change other output. |
| `--keep` | off | Keep the profile (separate Firefox modes). Each run still creates a new one. |
| `--offline` | off | Use the newest cached Firefox (and extension); don't check for updates. |
| `--proxy URL` | none | `http://HOST:PORT` or `socks5://HOST:PORT`. See [LAN proxy](#lan-proxy). |
| `--proxy-only-webrtc` | off | Testing only. Forces WebRTC through the proxy, which stops Snowflake serving clients. Needs `--proxy`. |
| `--log-dir DIR` | see [Platforms](#platforms) | Where logs go. |
| `--log-keep-days N` | `7` | Logs older than N days are deleted at startup. |
| `--unsafe-logging` | off | Keep client IP addresses and SDP in logs. |
| `--force` | off | With `--generate-site`: replace an existing, different `index.html`. |
| `--verbose` | off (on for separate-Firefox modes) | Print each setting as it is applied. |
| `--dry-run` | off | Do everything except start a browser; print the choice, profile and URL. With `--cache --rm`/`--clear`: say what would be removed, remove nothing. |

**The Firefox cache** (`--cache`): the downloaded Firefox versions that
`--firefox` and `--extension` reuse. The extension itself isn't managed
here; it is always the latest.

| Command | Effect |
|---|---|
| `--cache` or `--cache --ls` (also `-ls`) | List the cached versions, newest first, with sizes. The newest is the one `--offline` uses. |
| `--cache --rm VERSION` | Remove that version, e.g. `--rm 160.0`. Fails, listing what is cached, if it isn't there. |
| `--cache --clear` | Remove every cached version, and any unfinished download. |

A removed version is downloaded again (after asking) when next needed. If
Snowflake is running from a version, Windows can't remove it; close
Snowflake and try again.

Options that only make sense for the separate Firefox (`--keep`, `--proxy`,
logging options) are rejected in the other modes, with a message saying so.
There are no environment-variable settings; `SFB_*` variables seen in the
code are test hooks (folders, a terminal or desktop stand-in). The values
that verification depends on (Mozilla's signing key and fingerprint on
Linux, Mozilla's Team ID on macOS, the Authenticode signer on Windows) have
no hook at all, so nothing in the environment can weaken verification.

**Exit status:** 0 on success; Firefox's own exit status for the separate
Firefox modes; 1 for a launcher error. On Linux/macOS, SIGINT or SIGTERM stops
Firefox, cleans up, and exits by that signal; on Windows, Ctrl+C does the
same.

## Platforms

### Requirements

The default mode, `--browser`, `--list-browsers` and `--generate-site` need
nothing beyond the operating system. The separate Firefox modes need:

| System | Tools | If missing |
|---|---|---|
| Linux, 64-bit x86 or ARM | `curl jq gpg sha512sum tar xz sqlite3 perl setsid` (plus `sha256sum` for `--extension`) and the GTK/X11 libraries Firefox uses | The launcher lists the missing programs and the packages that provide them on this distribution (apt, dnf, pacman, zypper or apk names, e.g. `gnupg sqlite3 xz-utils`). It doesn't install anything or suggest a `sudo` command; you install them however you normally do. |
| macOS (Intel or Apple silicon) | Only built-in tools (`curl hdiutil codesign ditto sqlite3 perl shasum plutil`) and bash 3.2 | It lists the missing programs; they normally come with macOS or Apple's Command Line Tools. |
| Windows 10/11, 64-bit x86 or ARM | Only built-in tools (Windows PowerShell 5.1 or PowerShell 7, `curl.exe`, `winsqlite3.dll`) | Windows 8.1 and older, and 32-bit Windows, are refused. Without `winsqlite3.dll` you click **Enabled** once. |

**Architecture.** The separate Firefox is Mozilla's build for this machine.
On Linux that is `linux-x86_64` or `linux-aarch64`, chosen from `uname -m`.
`getconf LONG_BIT` is checked too, because a 32-bit system on a 64-bit ARM
kernel (for example 32-bit Raspberry Pi OS) reports `aarch64` but can't run
a 64-bit Firefox. On Windows it is `win64` or `win64-aarch64`, chosen from the
hardware's `PROCESSOR_ARCHITECTURE` in the registry: the process's own value
can be an emulated x64 one on an ARM PC. macOS downloads are universal.
Anything else (32-bit, other CPUs) is refused, with a pointer to the
own-browser mode.

### Where things are kept

| | Linux | macOS | Windows |
|---|---|---|---|
| Firefox and extension cache | `~/.cache/snowflake-onramp/` | `~/Library/Caches/snowflake-onramp/` | `%LOCALAPPDATA%\snowflake-onramp\cache\` |
| Kept profiles (`--keep`) | `~/.local/share/snowflake-onramp/profiles/` | `~/Library/Application Support/snowflake-onramp/profiles/` | `%LOCALAPPDATA%\snowflake-onramp\data\profiles\` |
| Logs | `~/.local/state/snowflake-onramp/logs/` | `~/Library/Logs/snowflake-onramp/` | `%LOCALAPPDATA%\snowflake-onramp\logs\` |
| Temporary profiles | `$XDG_RUNTIME_DIR` | `$TMPDIR` | `%TEMP%` |

These folders used to be named `snowflake-browser`. The first `--firefox`,
`--extension` or `--cache` run moves an old folder to the new name, unless
the new one already exists; if the move fails, it says so and the old
folder can be deleted.

### How Firefox is verified

| System | Download | Verification |
|---|---|---|
| Linux | `linux-x86_64` or `linux-aarch64` `firefox-<v>.tar.xz` | `SHA512SUMS` signed by Mozilla's pinned release key `14F26682D0916CDD81E37B6D61B7B526D98F0353` (gpg, temporary keyring), then the tarball's SHA512. The key comes from `keys/`, merged with the release's own `KEY` so a newer signing subkey works; only the pinned key is taken from it. |
| macOS | `Firefox <v>.dmg` | SHA512 from `SHA512SUMS` (HTTPS only), then Apple code signature: `codesign --verify --deep --strict` and Team ID `43AQ936H96` (Mozilla). |
| Windows | `win64` or `win64-aarch64` `Firefox Setup <v>.exe` | SHA512 from `SHA512SUMS` (HTTPS only), then Authenticode: status Valid and signer `CN=Mozilla Corporation, O=Mozilla Corporation` for both the installer and the extracted `firefox.exe`. Extracted with the installer's `/ExtractDir`; nothing is installed. |

The extension (`--extension`) is checked against the SHA-256 that
addons.mozilla.org publishes, and Firefox itself checks Mozilla's signature
on it when loading it.

**macOS status:** the macOS code has not yet been run on a Mac. Use the
[macOS checklist](#macos-checklist) the first time.

## What a separate-Firefox run does

1. **Preflight.**
   - Checks the required tools (see [Requirements](#requirements)) and the
     arguments.
   - Checks for system-wide Firefox policies that would override the
     launcher's:
     - Linux: refuses if `/etc/firefox/policies/policies.json` exists (Firefox
       uses it *instead of* the launcher's file).
     - Windows and macOS: Firefox merges Group Policy / managed preferences
       with the launcher's file, so it refuses only if they set one of the
       same policies.
2. **Firefox.**
   - Asks `product-details.mozilla.org` for the latest release version.
   - If that version isn't cached, **asks first** (`[y/n]`; `-q` answers
     yes), then downloads and verifies it (see
     [How Firefox is verified](#how-firefox-is-verified)), adds
     `lib/policies.json`, and moves it into the cache.
     - First download: `n` quits, saying nothing was downloaded and how to
       go ahead (answer `y`, or run without `--firefox`/`--extension`).
     - Newer version than the cached one: `n` runs the cached version.
     - Anything other than y/yes/n/no asks again; end of input counts as no.
     - With no terminal to ask in (input redirected), it doesn't ask: it
       runs the cached version if there is one, otherwise quits and points
       to `-q`.
   - Up to 6 versions are kept. After a download succeeds and there are
     more than 6, the oldest (by version number) are removed, with a
     message. Nothing is removed when no download happens, or when it is
     declined or fails. If the version check or download fails, the newest
     cached version is used with a warning.
   - Edits to `lib/policies.json` are copied into the cached install on the
     next run.
3. **Extension** (`--extension` only). Asks addons.mozilla.org for the latest
   Snowflake version, downloads it if not cached, and checks its SHA-256.
4. **Profile.**
   - A new directory: temporary, or kept with `--keep`. Mode 700 on
     Linux/macOS.
   - `lib/user.js`, plus proxy prefs, plus mode-specific prefs (below).
   - Consent:
     - page modes: a `cookies.sqlite` holding the page's consent cookie
       (written with `sqlite3`, or Windows' built-in `winsqlite3.dll`);
     - `--extension`: the extension file in `extensions/`, and
       `{"snowflake-consented":true}` in its storage file.
   - `--info-page`: the generated page in `sfb-page/index.html`.
   - The operating-notes page in `sfb-page/notes.html` (see
     [Notes tab](#notes-tab)).
5. **Launch.**
   - Firefox opens two tabs: the notes tab, which is the one shown, and
     `https://embed-snowflake.torproject.org/?ratelimit=<N>&silent=<0|1>&debug=<0|1>`
     or the local info page. With `--extension` only the notes tab is opened
     by the launcher; the extension adds its own "Thank you for installing"
     tab.
   - `MOZ_CRASHREPORTER_DISABLE=1` is set. Without it, Firefox's crash
     helper writes into the shared `~/.mozilla/firefox/Crash Reports` (also
     used by your regular Firefox) and tries to send crash pings.
   - `MOZ_LOG=timestamp,console:4` captures the page's console. Linux/macOS
     read it from Firefox's output. On Windows, Firefox writes it to files in
     the profile (`MOZ_LOG_FILE`, with `sync` so lines appear immediately).
     The launcher reads those files, and deletes them at exit even with
     `--keep`.
   - Everything goes through the redaction rules (`lib/redact.rules`) into
     `snowflake-<time>-<pid>.log`. Snowflake lines are also shown in the
     terminal as `HH:MM:SS message`.
6. **Watchdog.** If `Snowflake: Starting snowflake` hasn't appeared within
   60 s, or the page reports `Currently not active`, the launcher warns.
7. **Exit.** When the window closes, or on Ctrl+C (or SIGTERM):
   - every Firefox process the launcher started is stopped. On Linux this is
     Firefox's process group; on macOS, its job-control group; on Windows,
     the process tree recorded while it ran.
   - the temporary profile is deleted (a kept one stays).

Each step prints what it applied (`policies: ...`, `profile: ...`,
`prefs: ...`, `consent: ...`) on the terminal.

### Notes tab

Every separate-Firefox run opens a local page with the run's operating
figures, generated from `page/notes.html.in`:

- **Bandwidth ceilings** at the cap: per hour, per day and per 30 days. At
  the default `256k` that's 944 MB, 22.6 GB and 679 GB, all decimal units.
  They're ceilings at a saturated cap; real use is usually far lower.
  `--ratelimit off` and `--extension` say there is no cap instead.
- **Keeping it running:** keep the window open, and keep the computer awake
  (sleep and hibernation stop it, and it doesn't restart by itself). The
  page modes also explain the 24-hour reload, and that the launcher
  restarts Firefox after it (see [The badge page](#the-badge-page)).
- What is shared, the Firefox version, and where the redacted log is.

The notes tab, the info page and the static site page give the same
general information, in the same order, worded for each mode: the
network-consent warning; what Snowflake is, what it shares and who sees
your IP address; keeping it running (switching it on, keeping it open,
keeping the computer awake, the daily refresh, what stopping it does);
other ways to run snowflake-onramp; NAT types; good to know; bandwidth.
`tests/run.sh` checks that every page has each item, the same section
order, and identical shared text. Pages shown in the separate Firefox give
web addresses as plain text, since that Firefox opens nothing else.

It has no scripts and loads nothing remote. The policy's WebsiteFilter
allows it as `file:///*/sfb-page/notes.html`. Closing the tab changes
nothing.

### Background tabs

The Snowflake page sits behind the notes tab, and often in a covered or
minimised window. Firefox normally holds back pages in that position, so
`lib/user.js` turns that off:

| Pref | Firefox default | Set to | Why |
|---|---|---|---|
| `browser.tabs.unloadOnLowMemory` | `true` on Windows and macOS (`false` on Linux) | `false` | Under memory pressure Firefox unloads background tabs. It spares only a tab with an *active* WebRTC connection, so an idle Snowflake waiting for a client could be unloaded. |
| `dom.min_background_timeout_value`, `..._without_budget_throttling` | 1000 ms | 4 ms (the foreground minimum) | Background timers are clamped to once a second. |
| `dom.timeout.enable_budget_timer_throttling` | `true` (not measured separately) | `false` | Background timers can be delayed further once a page has used its time budget. |

Measured on Linux: a background `http:` tab's 100 ms timer ran at about
1000 ms by default, and at 100 ms with these prefs. This was measured with
Firefox ESR 153, because the launcher's Firefox blocks test pages; the
prefs exist in Firefox 160. A real `--firefox` run served a client with the
Snowflake page in the background tab. See
[FINDINGS → Background tabs](FINDINGS.md#background-tabs).

These prefs can't stop the **operating system** from sleeping, and they
don't apply to your own browser in the default mode. Chrome has its own
tab-saving feature (Memory Saver) that the launcher doesn't change.

### Rollback

Each cached Firefox version is self-contained:
- **Stay on the cached version:** run with `--offline`. It uses the newest
  version still in the cache.
- **Go back to the previous version:** `--cache` lists the versions;
  `--cache --rm <newest>` removes the newest, then run with `--offline` so
  it isn't downloaded again. Without `--offline`, the next run offers the
  newest again (answer `n` to keep the older one).

## Info page

`--firefox --info-page` shows `page/index.html.in` (the "local" variant)
with the Snowflake switch in an iframe and plain-language notes: what is
shared, the cap, keeping the window open, the daily reload and the brief
drop it causes, one user at a time, and that the user's IP addresses are
removed from logs.

Two settings make this work:
- **WebsiteFilter exception:** `file:///*/sfb-page/index.html` is allowed.
  Any other local file stays blocked (tested: `other.html` in the same
  folder did not load).
- **`network.cookie.cookieBehavior` = 4** in that profile only. Under the
  default Total Cookie Protection (5) the framed page's storage is
  partitioned and the pre-set consent isn't seen ("Currently not active").
  With 4, only known trackers' third-party storage is blocked. See
  [FINDINGS → Info page](FINDINGS.md#info-page).

## Static site

`--generate-site DIR` writes one self-contained file, `DIR/index.html` (the
"site" variant of the template), for any web server:
- no JavaScript; inline CSS only;
- a `<meta>` Content-Security-Policy allowing only the Snowflake iframe,
  and `data:` images for the favicon (Tor's Snowflake icon, embedded in the
  page from `page/favicon.png`, so it needs no request);
- `no-referrer`;
- the Snowflake frame is sandboxed to what Tor's page needs: it can't
  navigate the page away ([FINDINGS](FINDINGS.md#frame-sandbox));
- the `--ratelimit`, `--debug` and `--silent` values written into the
  iframe address. A public page would usually use `--no-debug`; debug only
  adds detail to each visitor's browser console.

An existing, different `index.html` is not replaced without `--force`.
Regenerating with the same settings is a no-op.

**Recommended server headers** (the page can't set these itself):

```nginx
# nginx
add_header Content-Security-Policy "default-src 'none'; img-src data:; frame-src https://embed-snowflake.torproject.org; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'" always;
add_header X-Content-Type-Options nosniff always;
add_header Referrer-Policy no-referrer always;
```

```apache
# Apache (mod_headers)
Header always set Content-Security-Policy "default-src 'none'; img-src data:; frame-src https://embed-snowflake.torproject.org; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
Header always set X-Content-Type-Options nosniff
Header always set Referrer-Policy no-referrer
```

```caddy
# Caddy
header {
    Content-Security-Policy "default-src 'none'; img-src data:; frame-src https://embed-snowflake.torproject.org; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
    X-Content-Type-Options nosniff
    Referrer-Policy no-referrer
}
```

**Visitors:** each visitor switches Snowflake on with one click, as Tor
intends for its embed. Browsers that isolate or clear third-party storage
(Brave, Safari, private windows) may forget this between visits; the page
says so. Serve the page over HTTPS.

### Site bundle with a QR code

`tools/create_site_dist.sh --url URL [--out DIR | --archive FILE] [page options]`
builds what gets deployed: `index.html` (rendered by `--generate-site`, so the page has
one source), plus `qr.svg` and `qr.png`, a QR code of `URL` for posters and
handouts.
- `URL` must be `https://`; a trailing `/` is added so the code needs no
  redirect. Default `DIR` is `dist/` in the repository.
- Debug is **off** unless `--debug` is given (a public page shouldn't fill
  visitors' consoles). `--ratelimit`, `--allow-uncapped` and `--silent`
  work as in `snowflake.sh`.
- The page gets a "Share this page" link under the Snowflake switch that
  downloads `qr.png` (as `snowflake-qr.png`). The template has a marker line
  there that this script replaces, so a page from plain `--generate-site`,
  which writes no QR code, has no link.
- Rebuilding replaces those three files and leaves anything else in `DIR`.
- `--archive FILE` writes the three files into one archive instead of a
  directory, to copy to a server or hand to someone. The name picks the
  format:
  - `.tar.gz` or `.tgz`: files owned by root (0:0), unpacked with
    `tar -xzf FILE -C DOCROOT`;
  - `.zip`: needs `zip`; unpacked with `unzip -o FILE -d DOCROOT`.

  The files sit at the archive's top level, not in a subdirectory. `FILE` is
  replaced, and nothing else is written apart from an `--apache-vhost` file,
  which is never put in the archive.
- Needs `qrencode`; if it is missing, the script says so and stops.

### GitHub Pages

`.github/workflows/pages.yml` publishes the bundle when you run it by hand
(**Actions → Pages → Run workflow**, or `gh workflow run Pages`). Pushes
don't trigger it; to deploy on every push to `main`, add a `push:` trigger
(see the comment at the top of the file). Each run:
1. installs the test tools and `qrencode` on the runner;
2. runs `tests/run.sh`, so a failing test publishes nothing;
3. builds the bundle with the site address from `actions/configure-pages`;
4. deploys it with `actions/deploy-pages`.

One-time setup: repository **Settings → Pages → Source: GitHub Actions**.
The page is then at `https://USER.github.io/REPO/`, the QR code at
`.../qr.svg` and `.../qr.png`. Actions are pinned to commit SHAs; update the
SHA and the tag comment together.

GitHub Pages can't send the recommended headers above (see
[FINDINGS → GitHub Pages](FINDINGS.md#github-pages)). The page's own
`<meta>` policy still blocks scripts and every frame except the Snowflake
one; what's lost is `frame-ancestors` (another site could frame the page)
and `nosniff`. Use another host if those matter to you.

### Your own Apache server behind Cloudflare

For a host such as `sor.example.org` on a domain you own, proxied by
Cloudflare. Your server can send the headers GitHub Pages can't.

**1. Build** (on any Linux or macOS machine with `qrencode`):
```bash
tools/create_site_dist.sh --url https://sor.example.org/ --out dist \
    --apache-vhost sor.example.org.conf
```
This writes `dist/index.html`, `dist/qr.svg`, `dist/qr.png` and the vhost
file. The vhost must be written outside `dist/`, and the script refuses
otherwise. Defaults on the server: docroot `/var/www/HOST`, certificate
`/etc/ssl/cloudflare/HOST.pem` and key `.key`. Change them with `--docroot`,
`--cert` and `--key`.

**2. Certificate:** in Cloudflare, **SSL/TLS → Origin Server → Create
certificate** for the host. Save it as the `.pem` and the private key as the
`.key` (owner root, mode 600). Cloudflare trusts it; browsers don't, which
is fine because visitors only reach Cloudflare.

**3. Install** (Debian/Ubuntu layout; other systems use `httpd` paths):
```bash
sudo install -d -m 755 /var/www/sor.example.org
sudo install -m 644 dist/index.html dist/qr.svg dist/qr.png /var/www/sor.example.org/
sudo install -m 644 sor.example.org.conf /etc/apache2/sites-available/
sudo a2enmod ssl headers
sudo a2ensite sor.example.org
sudo apache2ctl configtest && sudo systemctl reload apache2
```
To redeploy after a page change, rebuild and repeat the first two lines.

**4. Cloudflare settings** for the host:
- **DNS:** a proxied (orange cloud) `A`/`AAAA` record for `sor` pointing at
  the server.
- **SSL/TLS mode: Full (strict).** "Flexible" sends the page over plain
  HTTP between Cloudflare and your server.
- **Always Use HTTPS:** on.
- **Off for this host:** Web Analytics automatic setup, Rocket Loader,
  Email Address Obfuscation and Zaraz. They add scripts, which the page's
  policy blocks, so visitors would only get console errors.
- **Bot Fight Mode / Security Level:** low. Volunteers often use VPNs and
  would otherwise get a check page first.
- **Server-wide headers:** if the server already sets a Content-Security-Policy for every site, the vhost's `Header always set` replaces it for this host (a vhost setting overrides a server-level one). A server-wide policy without `frame-src` would otherwise block the Snowflake switch. Check that only one `Content-Security-Policy` header comes back.
- **TLS mode:** the template is for Full (strict). If your origin serves plain HTTP behind Cloudflare's Flexible mode, use only the headers, `DocumentRoot` and `<Directory>` parts in a `*:80` vhost; Flexible leaves the Cloudflare-to-server hop unencrypted.
- **Headers:** set them only in the vhost. Cloudflare passes them through;
  a second Content-Security-Policy from a Transform Rule would also be
  enforced.
- **HSTS:** the vhost sends it for this host only. Don't turn on
  domain-wide HSTS with "include subdomains" or preload for this.
- **Caching:** the vhost sends `max-age=300`. If you add a cache rule for
  HTML, purge after a redeploy.

**What it logs:** the vhost has no access log, so visitors' addresses
aren't kept on your server (a `GlobalLog` in the main config would still
apply). Apache's error log, and Cloudflare's own logs, are not affected.

**Optional:** accept only Cloudflare's connections with Authenticated
Origin Pulls; the vhost has the lines, commented out.

**Check after deploying:**
```bash
curl -sI https://sor.example.org/ | grep -iE '^(HTTP|content-security|x-content|referrer|strict)'
curl -sI http://sor.example.org/ | grep -i '^location'   # https://sor.example.org/
```

## Extension mode

`--extension` runs Tor's Snowflake extension (the same code Tor recommends
installing in your own browser), latest version from addons.mozilla.org:
- installed into the new profile's `extensions` folder, with
  `extensions.autoDisableScopes` = 0 so it is enabled;
- consent pre-set through `extensions.webextensions.ExtensionStorageIDB.enabled`
  = false and a `storage.js` file;
- the policy blocks every other add-on (`"*": blocked`, only the Snowflake
  ID allowed).

The extension's button is pinned to the toolbar (policy `default_area`),
so its popup with the **Enabled** switch and counters is one click away.

The extension opens its own "Thank you for installing" page on first run;
Snowflake is already on, and the launcher says so. You can still click the
page's consent button: it stores the same two settings the launcher
pre-set (`snowflake-consented` and `snowflake-enabled`), so it changes
nothing and does no harm. The page also has a "remove" button, which
uninstalls the extension from this profile only. **There is no bandwidth
cap**: the extension's limiter can't be configured (FINDINGS). The
`--ratelimit`, `--debug` and `--silent` options are ignored, with a warning.

## Bandwidth cap

Firefox has no setting or policy that caps WebRTC or WebSocket throughput,
and the Snowflake extension's built-in limiter can't be switched on. Tor's
web badge (the Snowflake page) enables the same limiter from `?ratelimit=`,
so every mode except `--extension` uses the page. The cap is applied by the
page itself, so it works in any browser, including your own. Details:
[FINDINGS → Bandwidth cap](FINDINGS.md#bandwidth-cap).

- **The limit counts both directions together.** `256k` allows about
  128 KiB/s each way when traffic is symmetric. Relayed traffic is roughly
  symmetric, because each byte in is a byte out.
- **One shared limiter** covers all clients. The badge serves one client at
  a time anyway.
- **Timer throttling is turned off by policy** in the separate Firefox, so a
  background window keeps pacing correctly. Measuring this is still open
  (FINDINGS, Open measurements). In your own browser it isn't: Chrome checks
  a hidden tab's timers once a second while a user is connected (WebRTC in
  use) and once a minute when idle, so keep the tab in its own window.
- **Measured results:** so far, real client sessions have been far below
  the cap, so the limiter has been verified by reading the code Tor serves,
  not by watching it act. See
  [FINDINGS → Measured effect of the limit](FINDINGS.md#measured-effect-of-the-limit).
- **Burst behaviour:** the limiter is a leaky bucket holding 5 seconds of
  traffic. Short bursts of up to 5 s × the limit pass at full speed; the
  long-run average stays at or below the limit.
- **Monthly volume:** a saturated 256k cap moves at most about 680 GB a
  month (262144 B/s × 86400 s × 30 days). Real usage is usually far lower:
  the measured sessions averaged a few KiB/s. (An earlier version of this
  manual said 85 GB, which was wrong.)

## The badge page

- **Enabled switch:** the consent flag. In your own browser you switch it on
  once (the browser remembers it); in the separate Firefox it is pre-set.
  Switching it off stops the proxy and drops the connected user.
- **"Keep running when the browser is closed":** an extension-only setting.
  The badge page never shows it and it does nothing here.
- **Retry:** appears only after "Could not connect to the bridge".
- **Counters:** users connected now (0 or 1) and users helped in the last
  24 hours. They reset on every load. The log's per-session `Connection
  closed. Traffic (up|down)` lines (logged when debug is on, the default)
  are the better record; "up" is actually received and "down" sent.
- **Daily reload:** the page reloads itself every 24 h. That drops the
  connected user, who stalls for about 20 s and then carries on through
  another proxy. This is left on so the page picks up Tor's fixes.
  See [FINDINGS → Page reload](FINDINGS.md#page-reload).
- **Every load turns it off** (a bug in Tor's page since 2025-01: its
  storage self-test deletes the stored consent; see
  [FINDINGS](FINDINGS.md#the-badge-forgets-consent-on-every-load)):
  - **Your own browser and the static site:** visitors click **Enabled** on
    every visit, and again after the daily reload. The pages and the
    launcher's messages say so.
  - **`--firefox`** (and `--info-page`): the launcher watches the log. When
    the page reloads and comes back off after having started (the reload
    logs `== snowflake proxy ==` and then `Currently not active.`), it
    stops Firefox, seeds consent again into the profile's own cookie
    database (adding the row only, so Firefox's schema is left alone) and
    starts Firefox again, with a message in the terminal. The window closes
    and reopens about once a day.
  - Switching it off yourself is left alone: that logs `Currently not
    active.` without the reload banner.
  - At most one restart per 10 minutes. If it turns itself off again sooner,
    the launcher only warns, so something that keeps reloading the page
    can't restart Firefox over and over.
  - **`--extension`** isn't affected: the extension keeps its consent.
- **Closing with a user connected:** the URL has `silent=0`, so Firefox may
  ask "leave page?". It only asks if you have clicked inside the page.
  Answering **Leave** closes it.

## Security settings

The enterprise policies (`lib/policies.json`) are locked; the user can't
change them in the browser.

| Policy | Why |
|---|---|
| `ExtensionSettings: {"*": blocked}`, Snowflake's ID `allowed` with `default_area: navbar` | No add-ons except the Snowflake extension, which only `--extension` puts in the profile (see [Extensions](#extensions)). Its button is pinned to the toolbar, not hidden in the extensions menu. |
| `SearchEngines`: `Default` and `DefaultPrivate` DuckDuckGo, `PreventInstalls`, `Remove` every other built-in engine (141 in Firefox 160) | DuckDuckGo is the only search engine. Firefox can't delete built-in engines; removed ones are hidden. Re-check the list after a Firefox update with `tools/search-engines.sh`. |
| `WebsiteFilter` block `<all_urls>`, except `https://embed-snowflake.torproject.org/*` and `file:///*/sfb-page/index.html` | The browser can load only the Snowflake page and the info page. This blocks page loads only, not the page's own network traffic. |
| `DontCheckDefaultBrowser`, `DisableDefaultBrowserAgent` | No "make Firefox your default browser" check or prompt; on Windows, no default-browser agent. |
| `DisableAppUpdate` | The launcher handles updates, with signature checks. |
| `SkipTermsOfUse` | No "Welcome to Firefox / Terms of Use / diagnostic data" dialog on each new profile. Telemetry upload stays locked off by `DisableTelemetry`. |
| `DisableTelemetry`, `DisableFirefoxStudies`, `DisablePocket`, `DisableFeedbackCommands`, `DisableFirefoxAccounts`, `DisableProfileImport`, `UserMessaging` (all off, locked) | No telemetry, experiments or prompts. |
| `PasswordManagerEnabled: false`, `OfferToSaveLogins: false`, `DisableFormHistory`, `SearchSuggestEnabled: false`, `NetworkPrediction: false`, `CaptivePortal: false` | No stored data and no background connections. |
| `media.peerconnection.enabled` locked `true` | Snowflake *is* WebRTC. |
| `media.peerconnection.ice.proxy_only_if_behind_proxy` locked `false` | With `--proxy`, it would otherwise be able to stop all client traffic. |
| `dom.min_background_timeout_value*` = 4, `dom.timeout.enable_budget_timer_throttling` = false | Keeps the rate limiter's timers running at full speed in a background window. |

**Not set on purpose:** `DisableDeveloperTools`. The console stays
available, so you can check the logs live (Ctrl+Shift+K on the badge tab).

**Profile prefs (`lib/user.js`)** follow arkenfox where it makes sense:
- telemetry and crash-report upload off;
- no default-browser check on the first run
  (`browser.shell.skipDefaultBrowserCheckOnFirstRun`);
- no region lookup at `location.services.mozilla.com`
  (`browser.region.network.url` empty, `browser.region.update.enabled` off);
- first-run dialogs off (`termsofuse.bypassNotification`,
  `browser.preonboarding.enabled`,
  `datareporting.policy.dataSubmissionPolicyBypassNotification`,
  `browser.aboutwelcome.enabled`);
- captive-portal and connectivity checks off;
- prefetch and speculative connections off;
- HTTPS-only mode on, punycode shown for IDNs;
- Total Cookie Protection on;
- Safe Browsing on.

**Deliberate deviations from arkenfox**, each commented in the file:
- WebRTC stays fully on.
- `privacy.resistFingerprinting` stays off. Nothing is browsed, and it
  clamps timers.
- No clear-on-shutdown. Temporary profiles are deleted anyway.

## Logs

Only the separate Firefox modes keep logs. In your own browser, the page's
messages are in its developer console (F12) and are not saved.

- **Location:** `snowflake-<time>-<pid>.log` in the log folder for your
  system (see [Where things are kept](#where-things-are-kept)); mode 600 on
  Linux/macOS. Files older than 7 days are pruned at startup.
- **Contents:** timestamped Firefox `console` lines and other Firefox
  stderr. The useful lines:

  ```
  Snowflake: Starting snowflake          consent picked up, proxy running
  Snowflake: Currently not active.       consent missing (see Troubleshooting)
  Setting NAT type: restricted           NAT probe result
  Snowflake: WebRTC DataChannel opened!  a client connected
  Snowflake: websocket-relay connected!  relay to the Snowflake bridge up
  Snowflake: Connection closed. Traffic (up|down): A MB|B MB   one per session, debug only; "up" is received, "down" sent
  ```

- **Redaction:** the badge logs every client's connection offer (SDP), which
  contains the **censored user's IP address**. By default:
  - each SDP message is replaced with `[SDP redacted]`;
  - any remaining IPv4/IPv6 address becomes `<ip4>` or `<ip6>`.

  `--unsafe-logging` turns redaction off. Only use it briefly, and delete
  the log afterwards. Logs holding client IPs are the one artefact here that
  could harm someone if seized or subpoenaed.

**Useful queries:**
```bash
L=~/.local/state/snowflake-onramp/logs
grep -h 'DataChannel opened' $L/*.log | wc -l          # clients served
grep -h 'NAT type' $L/*.log | tail -n 3                  # NAT probe results
grep -h 'Traffic (up|down)' $L/*.log                     # per-session volume (debug on, the default)
grep -hE 'polled too soon|INCOMING_BUFFER_LIMIT|Could not connect' $L/*.log
```

**Live view:** the terminal shows the Snowflake lines as they happen; or
`tail -f` the newest log (Windows: `Get-Content -Wait`), or press
Ctrl+Shift+K in the Snowflake tab.

## Assessments

### LAN proxy

`--proxy` sends the badge's **HTTP(S) and WebSocket** traffic through a LAN
proxy: the broker polls, the NAT probe and the relay connection to the
Snowflake bridge. **WebRTC traffic to censored clients never goes through
it**, because Firefox doesn't send ICE over UDP via HTTP or SOCKS proxies.

| Effect | Detail |
|---|---|
| Your IP as seen by clients | Unchanged. Clients still connect directly to your public IP, so the proxy hides nothing. |
| Proxy load | All relayed client traffic crosses the proxy (the relay WebSocket), up to the rate limit. |
| Reliability | Proxy idle timeouts can cut long-lived WebSockets. A TLS-intercepting proxy breaks the relay. The proxy becomes a single point of failure. |
| Logs | The proxy records connections to Tor Project hosts (metadata). |
| Broker rate limit | The broker sees the proxy's egress IP. For a proxy on the same network, that's the same public IP, so nothing changes. |
| `--proxy-only-webrtc` | Firefox rejects UDP for ICE. Snowflake has no TURN server, so no client can connect. It exists only to demonstrate this. |

**Recommendation:** don't use a LAN proxy unless the network requires one
for HTTPS. It adds load and failure points and gives no privacy for the
WebRTC side. Live verification is still open (FINDINGS, Open measurements).

### Extensions

No other add-ons are installed, and policy blocks installing any. The
browser loads only the Snowflake page, so ad, script or tracker blockers
would protect nothing, while adding code, update traffic and attack surface.

The **Snowflake extension** is available as `--extension`. It isn't the
default because its rate limiter can't be turned on (FINDINGS). The page
Tor serves (badge 0.9.6) is also older than the extension (0.10.2); see
[FINDINGS → Deployed badge lags the extension](FINDINGS.md#deployed-badge-lags-the-extension).

### Coexistence with other proxies or bridges on the same IP

If the same public IP already runs a standalone Snowflake proxy, a Tor
bridge, or other browser Snowflakes:

| Aspect | Assessment |
|---|---|
| Allowed? | Yes. The Tor Project says several Snowflakes behind one IP is fine. |
| Broker polling | Limited per IP and per NAT pool. Proxies in different pools (e.g. a browser that probes `restricted` and a standalone proxy that probes `open`) don't share a poll slot, on a reading of the broker code. Two in the same pool can see `polled too soon`. |
| Capacity added | Small: one client at a time (two if it probes `unrestricted`), at most the cap. A `restricted` browser Snowflake is matched only with clients whose NAT is open; restricted clients need an `open` proxy. See [FINDINGS → NAT types](FINDINGS.md#nat-types-a-browser-snowflake-reports-and-whom-it-can-serve). |
| Bandwidth | Each proxy has its own cap. Add them up against your connection and any data cap. |
| Censorship coupling | Tor advises against mixing bridge types on one IP: if a censor blocks the IP, every proxy and bridge on it is blocked there. |
| Port forwards | A browser Snowflake needs none. Don't move a UDP forward meant for a standalone proxy to the browser's machine: the standalone proxy would lose its `open` NAT type. |

**Measuring the effect on a standalone proxy:**
1. Run with the browser Snowflake off for about 2 h. Record the standalone
   proxy's client connections over that time.
2. Run with it on for about 2 h and record the same.
3. Compare, and grep both logs for `polled too soon`.

If the standalone proxy's matches drop, stop running the browser Snowflake
on that IP.

### Risks

This isn't legal advice. It's based on the sources in
[FINDINGS → Risks](FINDINGS.md#risks-of-running-it), covering the US,
Canada and the EU/UK.

- **What you're running.** The proxy relays encrypted Tor traffic between a
  censored user and a Snowflake bridge.
  - You never see content, and nothing exits to the open internet from your
    IP.
  - Clients and the Tor broker learn your IP; that's how it works.
- **Abuse or DMCA complaints: low.** These are triggered by exit traffic,
  which this isn't.
- **Legal action: low.**
  - Every raid or seizure found in North America and Europe involved exit
    relays or operator organisations. None involved bridges or Snowflake
    proxies.
  - The US has the DMCA §512(a) conduit safe harbour; the EU has the DSA
    Art. 4 "mere conduit" rule. Whether either covers a private volunteer
    hasn't been tested in court.
  - Canada has no specific law or case.
- **ISP terms: low likelihood, medium impact.**
  - Telus' AUP prohibits "maintaining a relay service open to the general
    public". Other residential ISPs have "no servers" clauses.
  - Enforcement follows complaints, and this produces essentially none. A
    Tor bridge on the same connection would fit the wording more clearly
    than Snowflake does.
- **Blocking: medium likelihood, no effect on you.**
  - Censors can find proxy IPs by posing as clients and block them inside
    their own country.
  - No evidence was found of Snowflake IPs landing on commercial
    blocklists. Exits are the ones that get blocklisted.
- **Travel: low.** No documented case of a volunteer being targeted. As a
  precaution, don't carry these configs or logs into censoring countries.
- **Browser attack surface: low if patched, high impact.**
  - Strangers open WebRTC sessions with this browser. Firefox's WebRTC and
    SCTP code has had critical bugs, e.g. CVE-2020-6831.
  - Mitigations: the newest release on every run, a throwaway profile,
    nothing else browsed, policy lockdown.
  - It still runs as your user. Running it as a dedicated unprivileged user
    would reduce this further.
- **Your own browser (default mode): low, but different.** Strangers' WebRTC
  sessions then reach the browser you use every day, with your logins and
  history in it. Keep it updated. The separate Firefox modes isolate this in
  a throwaway, locked-down profile; prefer them on a machine you care about
  if you are comfortable with the extra download.
- **Logs: low.** Redacted by default and pruned after 7 days.
- **Data caps: medium.** Up to about 680 GB a month if the cap is saturated
  (use a lower `--ratelimit` on a metered connection).

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `a separate Firefox needs some programs that aren't installed` | Install the packages it lists, however you normally install software, then try again. Or run without `--firefox`/`--extension` to use your own browser, which needs none of them. |
| `a separate Firefox needs a 64-bit Intel/AMD or ARM system` | Mozilla has no Firefox build for this machine (32-bit system, or another CPU). Run without `--firefox`/`--extension` to use a browser you have. |
| Windows: `the rest of the Snowflake folder isn't next to this file` | `start-windows.cmd` was opened from inside the zip. Right-click the zip → **Extract All...**, then double-click `start-windows.cmd` in the extracted folder. |
| Windows: "Windows protected your PC" or "Open File - Security Warning" | Windows warns about files downloaded from the internet. Choose **More info → Run anyway** or **Run**, or before extracting: right-click the zip → Properties → **Unblock**. (Not yet checked on a desktop session.) |
| It stopped overnight | The computer slept or hibernated. Set it not to sleep while plugged in and start Snowflake again; nothing restarts it by itself. |
| `no browser that can run Snowflake was found` | Install Firefox or Chrome, or use `--firefox`. `--list-browsers` shows what was detected. |
| Wrong browser opened | Use `--browser NAME`; `--list-browsers` shows the names. On Linux the default comes from `xdg-settings`; on Windows from the https "UserChoice" setting; on macOS from LaunchServices. |
| Double-clicking `start-macos.command` (macOS): "can't be opened because it is from an unidentified developer" | Right-click (Control-click) it, choose **Open**, then **Open** again. Needed once. |
| Double-clicking `start-linux.sh` (Linux) opens a text editor | Your file manager runs scripts only when asked: right-click → Run, or enable "executable text files: ask" (GNOME Files: Preferences). Or run `bin/snowflake.sh --firefox` in a terminal. |
| Windows: "running scripts is disabled on this system" | Start it with `start-windows.cmd`, which passes `-ExecutionPolicy Bypass` for this run only. |
| Windows, `--firefox`/`--extension`: "Windows Defender Firewall has blocked some features of Firefox" | Windows asks about the downloaded Firefox, probably again for each new version. **Cancel** is fine: in testing, Snowflake connected to a user while this was still unanswered (blocked). **Allow access** needs an administrator and isn't required. |
| Windows, `--firefox`/`--extension`: "Would you like to pin Firefox to your taskbar?" | Firefox asks Windows this itself. Choose **No, thanks**; it changes nothing for Snowflake. |
| `... would override this launcher's Firefox settings; refusing to run` (Linux) | Something created `/etc/firefox/policies/policies.json`. Firefox would ignore this launcher's lockdown. Remove it, or use your own browser instead. |
| `Group Policy for Firefox overrides this launcher's` (Windows) / `managed Firefox policies override` (macOS) | An administrator's Firefox policy sets one of the same policies. Use your own browser instead, or ask the administrator. |
| `verification FAILED` | Bad download, or a signature not made by Mozilla's pinned key. The download is discarded. Retry later. Don't bypass this. |
| Watchdog: `Currently not active` | Consent wasn't picked up: Tor changed the page, or Firefox changed its cookie storage. Click the **Enabled** switch on the page for this run. Record it in FINDINGS (Consent). |
| `The Snowflake page reloaded and turned itself off ... Restarting Firefox` | Expected about once a day with `--firefox`: Tor's page forgets its consent at its daily reload, and the launcher restarts Firefox to turn it back on. See [The badge page](#the-badge-page). |
| `Snowflake turned itself off again less than 10 minutes after the last restart` | Something reloaded the page soon after a restart (you, or Tor's page). Click **Enabled**, or close Firefox and start Snowflake again. |
| Watchdog: no `Starting snowflake` | Look in the log for `Could not connect to bridge` (relay unreachable, or a proxy problem) or a blocked page (WebsiteFilter, if Tor moved the badge URL). |
| `exceeded INCOMING_BUFFER_LIMIT` | Only possible once Tor deploys badge 0.10.2 or later (the page is 0.9.6 as of 2026-11-11). The rate limit is so low that buffered data passed 10 MiB, and the badge closed that client. Raise `--ratelimit`. |
| `polled too soon` | The broker's per-IP limit. Another proxy on this IP, in the same NAT pool, is polling. See [Coexistence](#coexistence-with-other-proxies-or-bridges-on-the-same-ip). |
| "This page is asking you to confirm that you want to leave" on close | A user is connected and you clicked in the page earlier (`silent=0`). Choose **Leave**; the user's client moves to another proxy. |
| "Welcome to Firefox" / Terms of Use dialog | The cached install has old policies, or a Firefox update renamed the prefs. Check the terminal shows `policies: ... SkipTermsOfUse`, and `about:policies` shows it Active. Clicking **Continue** is harmless: telemetry upload stays locked off. See FINDINGS (First-run dialogs). |
| Firefox doesn't start (missing libraries) | Install the `firefox-esr` package to pull in the GTK and X11 libraries, or run `ldd` on `~/.cache/snowflake-onramp/firefox/<ver>/firefox/libxul.so` to find what's missing. |

## macOS checklist

The macOS code (`platform/macos.sh`, `start-macos.command`) has not yet
been run on a Mac. The first time, check and note the results in
doc/FINDINGS.md:

1. `bin/snowflake.sh --list-browsers` lists the installed browsers and marks
   the default.
2. `bin/snowflake.sh --dry-run` picks the expected browser; `bin/snowflake.sh`
   opens the page in it.
3. `bin/snowflake.sh --firefox` asks to download Firefox (answer `y`),
   downloads `Firefox <v>.dmg`, prints
   `verified Firefox ... team 43AQ936H96`, and starts. Confirm the team ID
   with `codesign -dv <cache>/firefox/<v>/Firefox.app` if it fails.
4. The Firefox window shows the Snowflake page, **Enabled** on, no dialogs;
   `about:policies` lists the policies as Active (adding `policies.json`
   changes the app bundle; check Firefox still starts).
5. The terminal shows `Starting snowflake`; the log in
   `~/Library/Logs/snowflake-onramp/` has no IP addresses.
6. Closing the window ends the script and removes the temporary profile
   from `$TMPDIR`; Ctrl+C does the same.
7. `--firefox --info-page` and `--extension` start the same way.
8. Double-clicking `start-macos.command` in Finder opens Terminal and
   runs `--firefox` (after right-click → Open the first time): it asks
   before downloading, and the separate Firefox starts Snowflake by itself.
