# Findings

What research and testing established for this launcher, by subject. Each
entry gives its status and evidence:

- **verified:** read in source code or primary docs (path or URL given)
- **tested:** observed on a test machine, with the date
- **unverified:** from secondary sources or memory; treat with care

Test machines: a Linux desktop (Debian 13, kernel 6.12, x86_64) and a
Windows 10 22H2 x64 machine reached over SSH. Unless noted, tests ran on the Linux machine on 2026-11-11 with Firefox 160.0 and snowflake-webext 0.10.2 (commit
`1a00b75`). Firefox source references are to the `release` branch of
`github.com/mozilla-firefox/firefox` (version.txt 160.0.1). Webext references
are to `gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/snowflake-webext`
`main`.

How to maintain this file: add each new discovery under its subject with
its status, date and evidence. If it would surprise the next person
working on this, add a one-line entry to [Gotchas](#gotchas) linking to it.
Correct wrong entries in place with a dated "Correction" note; don't
silently delete them.

## Gotchas

Short list of things that behave differently from what you'd expect. Each
links to the evidence below.

**Snowflake page and extension**
- Firefox has no setting that caps WebRTC/WebSocket bandwidth, and the
  extension's limiter can't be switched on. Only the page's `?ratelimit=`
  works. It counts upload and download together, and `k` means 1024.
  [→](#bandwidth-cap)
- An unparsable `ratelimit` makes the page accept users and then never
  send. Validate before building the URL. [→](#deployed-badge-code-honours-ratelimit)
- The page Tor serves (0.9.6) lags the extension (0.10.2). For example, it
  has no 10 MiB incoming-buffer close. [→](#deployed-badge-lags-the-extension)
- The page reloads itself every 24 h (`meta refresh`), which drops the
  connected user for about 20 s. Its "leave page?" prompt only appears
  after a click in the page. [→](#page-reload)
- The `Traffic (up|down)` log line only appears with `debug=1`, and its
  labels are swapped: "up" is bytes received. [→](#controls)
- The page logs every user's SDP, which contains their IP address. Logs
  must be redacted. [→](#the-logs-contain-censored-users-ip-addresses)
- The badge deletes its own stored consent on every load (Tor bug since
  2025-01), so a reload, including its own 24 h one, turns Snowflake off.
  `--firefox` restarts Firefox when that happens; other modes need a click.
  [→](#the-badge-forgets-consent-on-every-load)
- Consent is a localStorage flag. A legacy cookie `snowflake-allow=1` is
  upgraded into it, which is how it is pre-set. [→](#seeding-the-cookie-gives-consent-without-a-click)
- Framed in a local `file:` page under Total Cookie Protection, the page
  can't see that cookie. The info-page profile needs `cookieBehavior` 4.
  [→](#info-page)
- Browser proxies only report `unknown`/`restricted`/`unrestricted` (not
  open/moderate/strict). Behind a typical home NAT they are `restricted`,
  which means the broker gives them only clients whose NAT is open; an
  `unrestricted` one serves 2 clients, not 1. The NAT probe contacts
  Google's STUN server. [→](#nat-types-a-browser-snowflake-reports-and-whom-it-can-serve)
- The separate Firefox resolves names with the system DNS: any enterprise
  policy switches off Firefox's automatic DoH rollout. DoH wouldn't hide
  the Tor server names (visible in SNI, no ECH records), only the DNS
  queries. Each new profile
  also contacts Mozilla services and downloads media plugins (OpenH264,
  Widevine) it doesn't need. [→](#dns)
- Firefox can't restrict WebRTC's local ports; Chromium browsers can, with
  the enterprise policy `WebRtcUdpPortRange` (e.g. `10000-11999`).
  [→](#setting-the-webrtc-ports)
- NAT class is not just port randomness. Standalone proxies test mapping
  *and* filtering. A browser proxy only checks whether one real connection
  opens, so blocked UDP, CGNAT or a slow network also read as
  `restricted`. [→](#what-decides-the-nat-classification)
- The extension opens its "Thank you for installing" consent tab on first
  install even when consent is already stored. Clicking its consent button
  is harmless (same settings). [→](#extension-mode)

**Firefox**
- Firefox throttles a background tab's timers to about once a second (an
  `http:`/`https:` page, tested); `file:` pages weren't throttled at all, so
  test throttling with an `http:` page. Tab unloading on low memory spares
  only a tab with an *active* WebRTC connection. [→](#background-tabs)
- With several URLs on the command line, the **first** one becomes the
  selected tab. [→](#notes-tab-and-tab-order)
- Mozilla's own Linux builds show a Terms of Use / diagnostic-data dialog
  on every new profile. Use policy `SkipTermsOfUse`. [→](#terms-of-use-dialog-on-every-new-profile)
- Linux: `/etc/firefox/policies/policies.json` *replaces* the bundled
  policies. Windows and macOS *merge* OS policies with them, and the OS
  wins per top-level policy. [→](#windows-windows-10-22h2-powershell-51-and-76)
- `WebsiteFilter` blocks page and frame loads only, not a page's own
  network requests. [→](#enterprise-policies-in-a-tarball-install)
- The crash reporter writes to the shared `~/.mozilla/firefox/Crash Reports`
  and sends crash pings even with `DisableTelemetry`. Set
  `MOZ_CRASHREPORTER_DISABLE=1`. [→](#crash-reporter-writes-outside-the-profile)
- WebRTC UDP never goes through an HTTP/SOCKS proxy.
  `ice.proxy_only` stops Snowflake entirely (no TURN server). [→](#lan-proxy)
- Moving a read-only directory to a new parent fails (EACCES): the move
  must update its `..` entry. [→](#release-tarball-signing)
- Search-engine policy `Remove` works by display name and only hides
  built-in engines. Each Firefox update can add engines; re-run
  `tools/search-engines.sh`. [→](#search-engine-and-default-browser-checks)
- Firefox looks up your region at `location.services.mozilla.com` unless
  `browser.region.*` prefs turn it off. [→](#search-engine-and-default-browser-checks)
- `unzip` on Firefox's `browser/omni.ja` warns and exits non-zero but works.
- Chrome checks a hidden tab's timers once a second while WebRTC is in use,
  and once a minute after 5 min hidden and idle. [→](#default-browser-mode)

**Windows**
- Windows PowerShell 5.1 started with PowerShell 7's `PSModulePath` (from a
  pwsh window via `cmd`, or `Start-Process` from pwsh) can't find
  `Get-FileHash`. [→](#windows-psmodulepath-from-powershell-7)
- Double-clicking a `.cmd` inside a zip in Explorer copies only that file
  to a temporary folder; the rest of the folder isn't there.
  [→](#windows-run-from-inside-the-zip)
- `$env:PROCESSOR_ARCHITECTURE` describes the PowerShell process, which can
  be emulated; read the hardware's value from the registry.
  [→](#architecture-arm-builds)
- `Firefox Setup.exe /ExtractDir=<dir>` fails if `<dir>` is quoted.
  Unquoted works, even with spaces.
- Without `sync` in `MOZ_LOG`, the `MOZ_LOG_FILE` files stay empty until
  Firefox exits.
- `sqlite3_open16` creates a UTF-16 database unless `PRAGMA encoding` is
  set first.
- WMI and `taskkill /T` were denied in an SSH logon. The Toolhelp snapshot
  API works without special rights.
- Under `Set-StrictMode`, reading a missing registry value throws (IE's
  `StartMenuInternet` entry has no default command). Use `GetValue()`.
- Ending an SSH session kills every process it started, so cleanup can't
  be observed that way.
  [→ all Windows items](#windows-windows-10-22h2-powershell-51-and-76)

**Hosting the site**
- Cloudflare's JavaScript detections inject an inline `<script>` into
  every proxied HTML page. The page's CSP blocks it (one console error, no
  other effect); allowing it would need a per-request nonce and dropping
  the page's own `<meta>` CSP. Not allowed: turn the feature off in
  Cloudflare instead. [→](#cloudflare-in-front-of-the-site)

**Shell, tools and arithmetic**
- In a `.desktop` file, `%k` (its own path) expands to nothing under GLib
  2.84, so it can't find its folder. [→](#linux-double-click-launcher)
- bash 5.2's `patsub_replacement` makes `&` in `${var//pat/rep}` mean "the
  match". Turn it off before substituting HTML-escaped text
  (`render_page` in `lib/page.sh`).
- PowerShell `0..-1` counts down (0, -1); it is not an empty range.
  Multi-line here-strings piped to `pwsh -Command -` produce nothing; use
  `-File`.
- `xmllint --html` predates HTML5: it reports `<main>` as invalid and still
  exits 0, so it proves nothing.
- A saturated 256k cap is about 680 GB a month (262144 × 86400 × 30), not
  85 GB. [→](#risks-of-running-it)

## Bandwidth cap

### Firefox has no throughput cap for WebRTC, WebSocket or fetch

Verified. No pref, policy or WebExtension API limits throughput for what
Snowflake uses:

| Mechanism | What it actually does |
|---|---|
| `network.http.throttle.*` (`all.js` ~1393-1411) | Suspends and resumes **HTTP** responses in background tabs. No rate setting. |
| `network.throttle.*` | Does not exist. |
| WebSocket prefs (`all.js` ~1305-1334) | Message size, timeouts and connection counts only. |
| `media.peerconnection.sctp.*` | Stream counts only. |
| `media.peerconnection.video.*_bitrate` | RTP video only, not data channels. |
| DevTools network throttling (`NetworkObserver.sys.mjs`, `nsIThrottledInputChannel`) | HTTP channels only, and only while a toolbox is attached. |

Host-level shaping (cgroup + nftables + tc) is possible, but needs root and
is outside this project ("no containers", and the cap belongs in Firefox).
systemd user units can't do it either: `IPAccounting=yes` in a
`systemd-run --user` scope reports `[no data]` (tested), and systemd has no
network bandwidth property.

### The extension has a limiter but can't be configured; the badge can

Verified.
- `config.js` `rateLimitBytes = undefined` disables the limiter.
  `snowflake.js` creates one shared `BucketRateLimit(rateLimitBytes * 5, 5)`
  for all clients.
- **Extension:** `init-webext.js` constructs `new Config("webext")` and never
  sets the limit. `storage.local` holds only `snowflake-consented`,
  `snowflake-enabled` and `runInBackground`. Changing the code would break
  the AMO signature, which release Firefox requires.
- **Badge:** `init-badge.js:236-237` sets
  `config.rateLimitBytes = Params.getByteCount(query, 'ratelimit', ...)`.
  `util.js` `getByteCount` accepts k/m/g suffixes in units of 1024.
- **The limit counts both directions.** `proxypair.js` `flush()` calls
  `rateLimit.update()` for client→relay and relay→client chunks.
  `--ratelimit 256k` = 262144 B/s up+down combined, about 2.1 Mbit/s.
- **Buffer limit.** Data held back by the limiter queues up. In webext
  `main`, above `INCOMING_BUFFER_LIMIT` (10 MiB, `proxypair.js:195,213`) the
  connection is closed. **Correction 2026-11-11:** that check was added in
  0.10.2 (commit `7f18784`, 2026-10-13) and is **not** in the deployed badge
  (0.9.6, see [Deployed badge lags the extension](#deployed-badge-lags-the-extension)).
  In 0.9.6 the held-back queues (`c2rSchedule`, `r2cSchedule`) have no size
  limit; `MAX_BUFFER` (10 MiB) only caps the sockets' `bufferedAmount`. How
  large the queue gets under load (the client's KCP window should bound it)
  is unverified.

**Decision:** use the badge (`https://embed-snowflake.torproject.org/?ratelimit=…`)
instead of the extension.

### Deployed badge code honours `?ratelimit=`

Verified 2026-11-11 against the badge Tor serves
(`https://embed-snowflake.torproject.org/` → `embed.js`, 45478 bytes), not
only the repo:
- `config.rateLimitBytes = Params.getByteCount(query, 'ratelimit', …)`
  (line ~1601).
- `Parse.byteCount` accepts `^(\d+(?:\.\d*)?)(\w*)$` with units
  ''/k/m/g = 1, 1024, 1024², 1024³. So `256k` = 262144 B/s.
- `new BucketRateLimit(rateLimitBytes * rateLimitHistory, rateLimitHistory)`
  (line ~612) is a leaky bucket:
  - capacity = 5 s of traffic, drained at `rateLimitBytes` per second;
  - `flush()` stops sending while `isLimited()` and resumes after `when()`
    seconds.
  - Long-run average ≤ the limit, with bursts up to 5 s' worth (1.25 MiB at
    256k).
- **Hazard:** an unparsable value gives `null`. `null !== undefined`, so the
  page builds a zero-capacity bucket and `when()` returns `Infinity`: the
  proxy would accept clients and then never send. The launcher's stricter
  validation (`^[0-9]{1,9}[kKmM]?$`, ≥ 10k) prevents this.

### Measured effect of the limit

Tested 2026-11-11, headless, `--debug`, 20 min per setting, via
`snowflake-browser.sh --offline`:

| Cap | Polls | Clients with data | Per-session traffic (up+down) | Average rate |
|---|---|---|---|---|
| 32k | 7 | 0 (4 matches closed with 0 bytes) | — | — |
| 256k | 5 | 3 | 0.420 MB / 10 m 33 s; 0.075 MB / 5 m 3 s; 0.090 MB / 37 s | ≈ 0.7, 0.25, 2.4 KiB/s |

**Result: inconclusive.** Real sessions stayed far below both caps, so the
limiter never had to act. The cap is verified by code reading (above), not
by observation. Zero data-carrying clients at 32k over 20 min is too small a
sample to blame on the cap.

To observe it, you'd need a heavy client, e.g. a local Snowflake client
pointed at this proxy, which is outside this project. Alternatively, keep
`--debug` on for a long period and look for sessions whose average is near
the cap.

## First-run dialogs

### Windows "pin Firefox to your taskbar?" notification

Seen 2026-11-28 on Windows 10 22H2 (build 19045), Firefox 161, every
`--firefox`/`--extension` desktop run: a Windows notification "Would you like
to pin Firefox to your taskbar? This request is coming from Firefox."
- **Cause (verified in source, mozilla-firefox/firefox at f6fd4acd,
  2026-11-28):** the startup onboarding message
  `PIN_FIREFOX_TASKBAR_WIN_OS_PROMPT` (`browser/components/asrouter/modules/
  OnboardingMessageProvider.sys.mjs`) runs the `PIN_FIREFOX_TO_TASKBAR`
  action on the first startup of a new profile, and Windows shows the
  consent notification. Every run here uses a new profile, so it would come
  back every time. Its targeting needs `WIN_OS_PIN_PROMPT_ENABLED`
  (`MessagingTargetingConstants.sys.mjs`): Windows 10 19045 with UBR >= 3996
  or later builds, **and** `browser.bypassAutoTriggerActions` false.
- Our `DontCheckDefaultBrowser` and `UserMessaging` policies did not stop it
  (it appeared with both set).
- **Fix:** `browser.bypassAutoTriggerActions` = true in `lib/user.js`.
  Mozilla's `firefox.js` sets it false in official builds and true
  otherwise ("bypass auto-triggering actions that show an OS-level consent
  prompt"). It also gates `SET_DEFAULT_OS_PROMPT_ENABLED`, the matching
  silent set-default prompt on macOS and Windows. The pref and the message
  are both in the 160.0 release's `omni.ja` (checked).
- Re-tested 2026-11-29 (same machine, RDP session, plain
  `start-windows.cmd --firefox`): no pin notification within 40 s, where
  every earlier run showed it in that time.

### Terms of Use dialog on every new profile

Tested 2026-11-11 (Firefox 160.0, desktop session on `:0`):
- A new profile opened a modal over the badge: "Welcome to Firefox. By
  continuing, you agree to the Firefox Terms of Use and Privacy Notice ...
  Firefox sends diagnostic and interaction data to Mozilla", with a
  **Continue** button and a "Manage diagnostic and interaction data" section.
  The badge had already started underneath (the log showed `Starting
  snowflake`); the dialog only blocked the window. Headless runs never showed
  it, which is why earlier tests missed it.
- **Why it appears (verified, omni.ja `TelemetryReportingPolicy.sys.mjs`):**
  `_shouldShowTOU()` is true on Linux only when the default-branch
  `distribution.id` starts with `mozilla`, which is the case for Mozilla's own
  tarballs (distro packages such as Debian's `firefox-esr` don't show it). It
  is skipped when `termsofuse.bypassNotification` is true, when the
  `preonboarding` feature is disabled (`browser.preonboarding.enabled`), or
  when `termsofuse.acceptedVersion` is at least `termsofuse.minimumVersion`
  (4 in 160).
- **Fix:**
  - policy `SkipTermsOfUse: true` (Firefox 138+). In `Policies.sys.mjs` it
    sets and locks `termsofuse.acceptedVersion=999` and
    `termsofuse.acceptedDate`;
  - user.js: `termsofuse.bypassNotification=true`,
    `browser.preonboarding.enabled=false` (Mozilla's own test harness sets
    both, `RecommendedPreferences.sys.mjs`), and
    `datareporting.policy.dataSubmissionPolicyBypassNotification=true` for
    the older data-reporting notification bar.
  - With the fix, a run on `:0` showed the badge with **Enabled** switched on
    and no dialog.
- **Data sent if the dialog is accepted anyway:** none from the
  diagnostic-data box. `DisableTelemetry` sets and locks
  `datareporting.healthreport.uploadEnabled`,
  `datareporting.policy.dataSubmissionEnabled` and
  `datareporting.usage.uploadEnabled` to false, whatever the checkbox says.

## Badge page

Read 2026-11-11 from the deployed `index.html`, `embed.js` and `popup.js`
(badge 0.9.6; unchanged from the morning copy).

### Deployed badge lags the extension

Checked 2026-11-11:
- `embed-snowflake.torproject.org/index.html` has
  `<meta name="version" content="0.9.6">`, and its `embed.js` still uses the
  pre-0.10.2 name `MAX_BUFFER`. Tag `webext-0.9.6` is dated 2025-09-16.
- The extension is at 0.10.2 (2026-11-10). Changes since 0.9.6 that the page
  lacks, from `git log webext-0.9.6..webext-0.10.2`: poll interval taken from
  the broker's response (2026-04), proxy pairs closed on timeout or an
  unexpected broker status (2026-06), a timeout on the poll request (2026-06),
  a new default bridge address (2026-01), and the 10 MiB incoming-buffer
  close (2026-10).
- The extension is **not** deprecated in favour of the page.
  `snowflake.torproject.org` (fetched 2026-11-11) says "The easiest way to
  spin up a Snowflake is to install the browser addon", and offers the embed
  as a widget "on your own website so visitors can spin up their own
  Snowflakes". The webext README documents the badge's deployment as a
  manual CI step (`deploy-prod`), which explains why it falls behind.
- **Impact:** this launcher runs older proxy code than the extension. The
  missing fixes are reliability and broker-courtesy changes; none is listed
  as a security fix. Recheck `<meta name="version">` from time to time.

### URL parameters

`embed.js` reads exactly three:
- `ratelimit=N|off`: see [Bandwidth cap](#bandwidth-cap).
- `debug=1`: `dbg()` lines (SDP, broker replies) also go to the console.
- `silent=1`: turns off the `onbeforeunload` "leave page?" prompt, which
  otherwise appears while `ui.active` (a user is connected). The launcher
  passes `silent=0`, which is the default, so the choice is explicit in the
  URL.

Broker, relay, STUN server and `maxNumClients=1` are hard-coded in `Config`.

### Controls

- **Enabled** switch: the consent flag. On sets
  `localStorage["snowflake-allow"]="1"` and starts the proxy; off removes it
  and calls `snowflake.disable()`, which closes the current user's
  connection. The launcher's seeded cookie turns it on (see
  [Consent](#consent)). In a temporary profile, switching it off lasts only
  for that run.
- **Keep running when the browser is closed:** in the HTML but hidden
  (`display-none`). `popup.js` only shows it when
  `SUPPORTS_WEBEXT_OPTIONAL_BACKGROUND_PERMISSION` is defined, which happens
  only in the WebExtension (Chromium's optional `background` permission).
  It never appears on the badge and does nothing there.
- **Retry:** shown only after `Could not connect to the bridge.`; probes the
  relay again.
- **Open consent page:** extension only (`chrome.runtime`); the badge hides it.
- **Stats:** "Number of users currently connected" (0 or 1) and "users ...
  helped ... in the last 24 hours" (a 24-slot hourly array). Both are kept
  only in memory and reset on every load.
- **Per-session traffic** is logged on close **only with `debug`**
  (`ProxyPair.close()` wraps the `getStats()` call in `if (debug)`):
  `Connection closed. Traffic (up|down): X MB|Y MB`. Correction 2026-11-11:
  an earlier version of this entry said it was logged without `debug`; that
  was wrong. Debug is now on by default, so it is logged unless
  `--no-debug`. "up" is
  `bytesReceived` and "down" is `bytesSent`, so the labels are the reverse of
  what a volunteer would expect.

### Page reload

- `index.html` has `<meta http-equiv="refresh" content="86400">`, so the page
  reloads itself every 24 h.
- **A reload drops the connected user** (tested 2026-11-11, Firefox 160.0
  headless, a copy of the cached install without policies, a local page with
  a 4 s meta refresh, an open loopback `RTCDataChannel` and an
  `onbeforeunload` handler):
  - default prefs: 4 loads and 3 unloads in 15 s. Every load opened a new
    data channel, so the old one went with the old page.
  - the `onbeforeunload` prompt did **not** stop the refresh. Firefox only
    shows it after the user has interacted with the page
    (`dom.require_user_interaction_for_beforeunload`).
  - The badge also calls `snowflake.disable()` in `onunload`, which closes
    every proxy pair explicitly.
- **Impact on the censored user is a short stall, not a lost session**
  (snowflake `client/lib/snowflake.go`, commit `d7e5465`): "We build a
  persistent KCP session on a sequence of ephemeral WebRTC connections", via
  `turbotunnel.NewRedialPacketConn`. The client declares a proxy dead after
  `SnowflakeTimeout = 20 * time.Second` of silence and redials through a new
  one. Expect a stall of about 20 s or more for that one user, once a day.
- ~~After the reload, consent still holds (localStorage persists), so the
  badge starts again on its own.~~ **Correction 2026-11-29:** wrong; that
  test used a local stand-in page, not the badge. A reload of the real badge
  **clears consent**, so after the 24 h reload Snowflake is off
  (`Currently not active`) until someone clicks **Enabled**. See
  [The badge forgets consent on every load](#the-badge-forgets-consent-on-every-load).
  The 24 h stats reset.
- **Can it be stopped?** Yes, with `accessibility.blockautorefresh=true`.
  The same test with it set gave 1 load and no reload in 15 s. Firefox then
  shows a "prevented this page from automatically reloading" bar with an
  **Allow** button. **Not set**, because the reload is how a long-running
  badge picks up Tor's code fixes, and the cost is one short stall a day.

## Crash reporter writes outside the profile

Tested 2026-11-11 (Firefox 160.0):
- Without changes, the launcher's Firefox wrote to the **shared**
  `~/.mozilla/firefox/Crash Reports/`: `crash_helper_server-release.log`
  and `glean/` (`client_id.txt`, `db/data.safe.bin`, `crashping.pid`). The
  user's regular Firefox uses that same directory.
- It also tried to send a crash ping:
  `curl: (7) Failed to connect to incoming.telemetry.mozilla.org port 443`,
  logged as `crashreporter::glean::uploader`. The connection was refused
  within 3 ms, so it was most likely blocked before leaving the local
  network (unverified). The `DisableTelemetry` policy does not stop this.
- **Fix:** `MOZ_CRASHREPORTER_DISABLE=1` in the launch environment.
  - With it, a 40 s run changed nothing in `Crash Reports/`.
  - A control run without it rewrote `crash_helper_server-release.log`.
  - Covered by a test (the stub checks the variable is set).
- Nothing else outside the profile changed: `profiles.ini` and
  `installs.ini` were untouched, and `~/.cache/mozilla` changes belonged to
  the user's own `default-esr` profile.
- **Cleanup trap:** the "exited on signal 9" crash-helper lines followed
  runs stopped by `timeout`. The trap now allows 10 s (was 5 s) for a clean
  shutdown before SIGKILL.

### Background-tab timer throttling

Verified (`StaticPrefList.yaml`, 160): `dom.min_background_timeout_value`
defaults to 1000 ms, and `dom.timeout.enable_budget_timer_throttling` to
`true`. The limiter paces with `setTimeout`, so a background or minimised
window could slow relaying below the configured rate.
`lib/policies.json` locks these settings:
- `dom.min_background_timeout_value` = 4
- `dom.min_background_timeout_value_without_budget_throttling` = 4
- `dom.timeout.enable_budget_timer_throttling` = false

The `dom.` prefix is allowed by the Preferences policy (`Policies.sys.mjs`
`allowedPrefixes`).

## Consent

### The badge stays off until a site-local flag is set

Verified (`init-badge.js:104-108,199-213`). The badge runs only if
`localStorage["snowflake-allow"] === "1"` for its origin. If a legacy cookie
`snowflake-allow=1` exists, the badge copies it into localStorage and
deletes the cookie.

### The badge forgets consent on every load

Verified 2026-11-29 (deployed badge `embed.js`, Last-Modified 24 Sep 2025;
snowflake-webext `main` `util.js` and `init-badge.js`; introduced in
commit `68d41fdd`, 2025-01-22, "Use localStorage instead of cookies for
badge"). Not reported upstream as of that date (searched snowflake-webext
issues for consent, localStorage, toggle, remember).
- `Util.hasLocalStorage()` tests storage by writing and **removing** the
  key `"snowflake-allow"`, the same key the badge keeps consent under
  (`LOCALSTORAGE_NAME`). `init()` runs it before `update()` reads consent,
  so every load deletes the stored consent first.
- The legacy cookie path works once: `update()` copies a
  `snowflake-allow=1` cookie into localStorage and expires the cookie. The
  next load wipes the localStorage copy, and the cookie is gone.
- **Tested** (Firefox headless, Marionette, persistent profile):
  - `https://sor.jas0n.ca/`: click **Enabled** → `snowflake-allow` = `1`;
    reload → unchecked, key gone; restart → unchecked.
  - The same with the badge loaded top-level, and framed in a page on
    `127.0.0.1` (no server headers): identical, so it isn't the site's
    headers, framing, or partitioned storage.
  - Control: plain `localStorage` in the same harness survives navigation.
  - Cookie seeded (the `--firefox` method): load 1 enabled with no click;
    load 2 (what the 24 h reload does) off.
- **Impact:** every mode that runs the badge stops at its first reload:
  - default browser and site visitors: a click on every visit, and again
    after each 24 h reload;
  - `--firefox`: runs for up to 24 h, then stops silently (the watchdog
    only checks startup).
  - `--extension` is not affected (its consent is in extension storage).
- **Re-seeding works with Firefox's own cookie DB** (tested 2026-11-29,
  Firefox 161.0 headless, Marionette): a profile whose `cookies.sqlite`
  Firefox created (`user_version` 17), with no consent; `seed_consent`
  adds only the row; next start → enabled with no click; the load after
  that → off again.
- **Decision (2026-11-29):** `--firefox` restarts Firefox when the page
  turns itself off (`turned_itself_off`/`stop_monitor` in `lib/launch.sh`,
  `Read-MozLogs` and `Invoke-FirefoxMode` in `lib/launch.ps1`):
  - Trigger: after `Starting snowflake`, a `Currently not active.` whose
    previous `Snowflake:` line is `== snowflake proxy ==` (`init()` logs
    the banner and calls `update()` at once). A user switching it off
    calls `update()` from the switch, with no banner, and is left alone.
  - Consent is seeded again before the restart, adding only the row to the
    cookie DB Firefox made (no `PRAGMA user_version`, no `CREATE TABLE`).
  - At most one restart per 10 minutes; sooner, only a warning.
  - The site and own-browser pages tell visitors to switch it on each
    visit and after the daily reload; nothing on our side can keep consent
    in Tor's cross-site frame.
  - **Decision (2026-11-29):** the double-click files run `--firefox`
    when given no options, so volunteers get the mode that turns itself
    back on. Cost: a 90 MB download on first use, and on Linux the
    `--firefox` programs ([Requirements](MANUAL.md#requirements)); on
    macOS that path is still untested. Options given are passed on
    unchanged. `start-windows.cmd` uses `goto` rather than a `( )` block
    (an argument with `)` would break it; tested on Windows 10 under
    `cmd.exe` with a stub, 2026-11-29) and is kept in CRLF (`.gitattributes`
    `*.cmd -text`), since `cmd.exe` can miss labels in LF-only files.
  - Tested with a stub Firefox (tests/run.sh: restart, re-seed into a DB
    with a different `user_version`, user switch-off, the 10-minute guard)
    and the Windows detection and re-seed in tests/run.ps1. A real 24 h
    reload has not been observed end to end.

### Seeding the cookie gives consent without a click

Tested 2026-11-11, Firefox 160.0, headless:
1. **Firefox-created DB, then seed.** Let Firefox create `cookies.sqlite`,
   then insert the row with `sqlite3`: `Snowflake: Starting snowflake` with
   no click. The cookie was consumed (row gone afterwards), as the source
   says.
2. **Seed only.** Create `cookies.sqlite` from scratch (schema
   `user_version = 17`, `moz_cookies` copied from a 160 profile) and insert
   the row: same result, so no warm-up run is needed. This is what the
   launcher does.
3. **Control.** With no cookie: `Snowflake: Currently not active.`

**Field values:**
- host `embed-snowflake.torproject.org` (host-only), path `/`
- `isSecure=1`, `schemeMap=2` (https), empty `originAttributes` (first party)
- expiry in milliseconds 30 days out (still valid if read as seconds)

**Risks:**
- Tor could remove the legacy-cookie upgrade path. The launcher's watchdog
  warns on `Currently not active`.
- The cookie DB schema is internal to Firefox. Firefox migrates older
  versions forward on open; a much newer schema might change that.

### Extension path: consent can be pre-seeded too

Verified (source reading, before the switch to the badge):
- `extensions.webextensions.ExtensionStorageIDB.enabled=false` makes
  `storage.local` use `browser-extension-data/<id>/storage.js` (JSON), so
  `{"snowflake-consented":true}` could be written before launch
  (`ExtensionStorageIDB.sys.mjs` `selectBackend`, `ExtensionStorage.sys.mjs`).
- AMO metadata: slug `torproject-snowflake`, GUID
  `{b11bea1f-a888-4332-8d8a-cec2be7d24b9}`, v0.10.2, permission `storage`.

Dropped as the default because the extension can't be capped. Since
2026-11-11 it is available as `--extension`; tested, see
[Extension mode](#extension-mode).

## Firefox build

### Release tarball signing

Verified and tested 2026-11-11 (160.0):
- `ftp.mozilla.org/pub/firefox/releases/<ver>/` has `KEY`, `SHA512SUMS`
  and `SHA512SUMS.asc`.
- **Primary key** `14F2 6682 D091 6CDD 81E3 7B6D 61B7 B526 D98F 0353`. The
  signing subkey rotated on 2026-08-06; the current one is
  `827E658608679618CD349F93678E455D76767AA3`.
- gpg's `VALIDSIG` status line ends with the primary fingerprint, so the
  launcher pins that. It also requires `GOODSIG`, which gpg omits for
  expired or revoked keys.
- The key file is shipped in the repo (`keys/mozilla-release-KEY.asc`). The
  release's own `KEY` is also downloaded and merged into it, in the
  temporary keyring only; nothing is written back to `keys/`. That lets a
  signing subkey added after the repo copy was made verify. Why the merge
  is safe:
  - The pin is the **primary** fingerprint, and gpg only accepts a subkey
    whose binding signature the primary key made. A forged `KEY` can't add
    a subkey or extend one's expiry without Mozilla's primary private key.
    Tested: a foreign subkey spliced onto the pinned key is dropped on
    import.
  - A merge adds signatures and never removes them, so a `KEY` with a
    revocation stripped out can't undo a revocation the repo copy has. The
    repo copy is still needed for that, and as the fallback when `KEY`
    can't be downloaded (said only with --verbose; the run goes on). A
    `KEY` that downloads but lacks the pinned key gets a warning.
  - Only the pinned key is exported from a scratch keyring into the
    verifying one, so other keys in `KEY` are ignored. The repo file itself
    must hold exactly the pinned key.
  - A new **primary** key can't be followed automatically, by design: that
    needs the pin changed in `platform/linux.sh`, after checking the new
    key independently.
- Checked 2026-11-28: each `releases/<ver>/KEY` is a **snapshot** from that
  release. 159.0, 160.0 and 161.0 match the repo copy byte for byte; 140.0's
  predates the 2026-08-06 rotation (no `678E455D76767AA3`, and
  `5ECB6497C1A20256` not yet revoked). The launcher always installs the
  latest release, so it gets the current key.
- The current signing subkey expires **2028-08-05**. `tests/run.sh` prints
  the date, warns from 180 days before (a `::warning::` in GitHub Actions),
  and checks the file holds exactly the pinned key. To refresh: download
  `KEY` from the latest `releases/<ver>/`, check its primary fingerprint is
  the pin, and replace `keys/mozilla-release-KEY.asc`.
- Test result: `GOODSIG 678E455D76767AA3`, `VALIDSIG 827E6586… 14F26682…`,
  and `firefox-160.0.tar.xz: OK`.

Moving a read-only directory to a new parent fails with EACCES (the move
has to update the directory's `..` entry). The launcher keeps the top
directory writable until after the move. Found by the first real run.

### Enterprise policies in a tarball install

Verified:
- `<install>/distribution/policies.json` is read, **unless**
  `/etc/firefox/policies/policies.json` exists. That file wins with no
  merge (`EnterprisePoliciesParent.sys.mjs` `_getLocalConfigurationFile`).
  The launcher refuses to run if it exists. On Debian 13 with the
  `firefox-esr` package, only `/etc/firefox-esr` exists, so it doesn't
  trigger.
- Every policy name used is in 160's `policies-schema.json`. `about:policies`
  shows them all as Active with no Errors section (tested, screenshot
  2026-11-11).
- **`WebsiteFilter` only blocks top-level and frame loads**
  (`WebsiteFilter.sys.mjs` header). The page's fetch, WebSocket and WebRTC
  traffic is not affected, and `<all_urls>` doesn't cover `about:` or
  `moz-extension:`. Tested: `https://example.com` produced no screenshot with
  the policy (blocked) and loaded without it.
- `DisableAppUpdate` stops self-update; the launcher handles updates.
- `DisableDeveloperTools` is deliberately **not** set, because it would
  remove the console (useful for logs).

### Prefs exist in 160

Tested (omni.ja `greprefs.js`, `browser/defaults/preferences`, libxul
strings): every pref in `lib/user.js` and `lib/policies.json` exists in
160.0. Not used because removed or absent in 160:
- `network.predictor.enabled` (use the `NetworkPrediction` policy instead)
- `browser.startup.homepage_override.mstone`

## Logs

### Page console output reaches MOZ_LOG

Verified and tested:
- `console.log` from any window goes to the MOZ_LOG module `console` at
  Info level (`dom/console/Console.cpp`).
- `MOZ_LOG=timestamp,console:4` writes timestamped lines to stderr, from the
  content process too.
- Tested: `I/console log: "Snowflake: Starting snowflake"` and similar
  lines appear on stderr.

### The logs contain censored users' IP addresses

Verified and tested:
- `util.js:185` `console.log(sdp)` logs every client offer. Tested: it's one
  line with literal `\r\n` escapes, holding `o=` and `a=candidate` lines
  with IP addresses.
- `--debug` (`?debug=1`) also logs the answer SDP and per-session traffic
  (`proxypair.js` `close()`).
- **Redaction.** `lib/redact.sed` replaces SDP messages with
  `[SDP redacted]` and masks IPv4/IPv6. Tested on a real log: 0 IPv4
  matches left. Unit-tested on IPv6 forms, timestamps and C++ `::` names.
- The standalone proxy also scrubs IPs unless run with `-unsafe-logging`.
  The launcher mirrors that with `--unsafe-logging`.

### What the badge logs

Verified (`init-badge.js`, `snowflake.js`, `proxypair.js`):
- **Always:** `Starting snowflake`, `Polling broker..`, `NAT type: X`,
  `Setting NAT type: X`, `WebRTC DataChannel opened!/closed.`,
  `websocket-relay connected!/closed.`, `Currently not active.`,
  `Could not connect to bridge.`
- **With `?debug=1`:** `Connection closed. Traffic (up|down): A MB|B MB`.
- **Statistics:** none are stored; there's no persistent counter.
- **Extension 0.10.2** (`snowflake.js`, read 2026-11-29) logs the same
  `NAT type: X` and `Setting NAT type: X` lines, so the launcher's
  plain-language NAT line (`log_pipeline`, `Write-NatMeaning`) works in
  both modes. Only `restricted` and `unrestricted` are explained there;
  `unknown` is logged on the first poll, before the check finishes.

## NAT type and broker pools

### The test machines probe as `restricted`

Tested 2026-11-11, three runs: `Setting NAT type: restricted` each time on
the Linux machine, which has no port forward.

### Broker polls are rate-limited per IP and per NAT pool

Verified (snowflake `broker/ipc.go` `CheckAndLimit`, `broker/ratelimitmap.go`;
ChangeLog v2.15.0, issue 40506):
- The broker limits proxy polls by HMAC(source IP), per pool, with a
  default interval of 20 s.
- **Pools:**
  - `unrestricted` / `open` → open pool
  - `moderate` → moderate pool
  - `restricted` / `strict` / `unknown` → strict pool
- A `restricted` badge is in a different pool from an `open` standalone
  proxy on the same IP, so on code reading they should not share a poll
  slot. Watch for `polled too soon` in either log.
- The badge serves **one client at a time** (`config.js maxNumClients = 1`).
  **Correction 2026-11-11:** except when it is `unrestricted`. After a
  successful connection, an `unrestricted` page or extension sets
  `maxNumClients = 2` and polls every 30 s (`fastBrokerPollInterval`)
  (deployed `embed.js` ~line 688; extension 0.10.2 `snowflake.js` line 645).

### NAT types a browser Snowflake reports, and whom it can serve

Verified 2026-11-11 (deployed badge 0.9.6 `embed.js`; extension 0.10.2
`snowflake.js`; snowflake `main` `d7e5465`: `common/nat/nat.go`,
`broker/broker.go` `GetPool`, `broker/ipc.go` `matchSnowflake`):
- **Browser proxies use the old two-level scheme only:** `unknown` (the
  starting value, and kept if the probe server can't be reached),
  `restricted` or `unrestricted`. Neither the page nor the extension
  reports the newer `open` / `moderate` / `strict` levels; 0.10.2 contains
  none of those strings. The standalone proxy uses the newer ones.
- **How it's measured (`Util.checkNATType`):** a WebRTC data channel to
  Tor's probe server (`https://snowflake-broker.torproject.net:8443/probe`),
  which sits behind a known restrictive NAT, using Google's STUN server
  `stun1.l.google.com:19302`. Opens within the timeout (20 s) →
  `unrestricted`; doesn't → `restricted`. Re-checked every 2 days, and after
  5 failed connections in a row to restricted clients.
- **Broker pools:** `unrestricted`/`open` → open pool; `moderate` → moderate
  pool; `restricted`/`strict`/`unknown`/anything else → strict pool.
- **Matching (by the client's NAT type):**
  - client `unrestricted`/`open`: strict pool first, then moderate, then
    open;
  - client `moderate`: moderate pool, then open;
  - client `restricted`/`strict`/`unknown`: **open pool only**.
- **So:** a `restricted` (or `unknown`) browser proxy is only given clients
  whose own NAT is open, and those clients are offered to strict-pool
  proxies first. It never serves the clients that need the most help
  (restricted ones); only `unrestricted`/`open` proxies, such as a standalone
  proxy with a port forward, do.
- **Observed:** the Linux test machine was always `restricted` (all runs;
  logs: 48 `NAT type: restricted`, 8 `Setting NAT type: restricted`,
  9 `unknown` lines from the first poll before the probe finished). The
  Windows test machine was also `restricted`. Getting `unrestricted` needs a router with
  endpoint-independent mapping and filtering, or a public IP; browsers can't
  use port forwards (WebRTC picks random ports) or UPnP.

### What decides the NAT classification

Two NAT behaviours matter (RFC 4787 terms), not just port randomness:
- **Mapping:** whether the NAT keeps the same public IP:port for a local
  socket whatever the destination (endpoint-independent, "cone"), or
  allocates a new one per destination (address-dependent, "symmetric").
  What matters is stability across destinations, not predictability: a NAT
  that picks a random external port once and keeps it is
  endpoint-independent.
- **Filtering:** who may send in through an open mapping: anyone; only
  addresses already sent to; or only that exact address:port
  (port-dependent).

**Standalone proxy** (verified, snowflake `main` `d7e5465`,
`common/nat/nat.go` `Detect3KindNATType`): two RFC 5780 STUN tests,
`isRestrictedMapping` and then `isRestrictedFiltering`:
- address-dependent mapping → `strict`;
- endpoint-independent mapping, port-dependent filtering → `moderate`;
- endpoint-independent mapping, not port-dependent filtering → `open`.

The deprecated `CheckIfRestrictedNATWithProxy` (two-level) now only runs
the mapping test, although its comment still mentions filtering.

**Browser proxy** (verified, `Util.checkNATType` in the deployed page and
extension 0.10.2): no direct test of either behaviour. It succeeds if a
real WebRTC data channel to Tor's probe server (behind a known restrictive
NAT) opens within 20 s; it fails otherwise. So anything that stops that
connection gives `restricted`:
- address-dependent mapping;
- UDP blocked by the router, ISP or a host firewall;
- carrier-grade or double NAT (the result is as strict as the strictest
  layer);
- some VPNs;
- a slow network missing the 20 s window.

It also re-checks after 5 failed connections in a row to restricted
clients, and every 2 days. `unknown` means the probe server couldn't be
reached.

**Inference, not tested:**
- Both sides send ICE checks during the test, so a NAT with
  endpoint-independent mapping but strict filtering would probably still
  pass. A NAT the standalone test calls `moderate` would then show as
  `unrestricted` in a browser.
- Behind a router with address-dependent mapping for ordinary outbound
  UDP, a machine with no forward probes `restricted`, while a standalone
  proxy with a UDP port-range forward can still probe `open`: the forward
  gives fixed, open mappings.
- A browser can't use a forward: WebRTC picks random local ports, and the
  page has no port-range setting.

### Setting the WebRTC ports

- **Firefox: not possible.** Firefox 160 has no pref or policy for the
  local ports WebRTC uses (verified 2026-11-11). The complete list of
  `media.peerconnection.ice.*` prefs in `greprefs.js` and `libxul.so` is:
  - `default_address_only`, `force_ice_tcp`, `force_interface`,
    `link_local`, `loopback`, `no_host`;
  - `obfuscate_host_addresses` (+`.blocklist`);
  - `proxy_only`, `proxy_only_if_behind_proxy`, `proxy_only_if_pbmode`,
    `relay_only`;
  - `stun_client_maximum_transmits`, `tcp`, `tcp_listen_backlog`,
    `tcp_so_sock_count`, `trickle_grace_period`.

  The policy schema has no WebRTC port policy either.
- **Chromium browsers: policy `WebRtcUdpPortRange`** (verified 2026-11-11):
  - Chromium template `policy_definitions/Miscellaneous/WebRtcUdpPortRange.yaml`:
    "the UDP port range used by WebRTC is restricted to the specified port
    interval (endpoints included)". String value, example `10000-11999`.
    Chrome 54+ (desktop, ChromeOS, Android). Not dynamically refreshed:
    restart the browser. Per profile.
  - Microsoft Edge documents the same policy for Windows/macOS 77+ (learn.microsoft.com,
    "Restrict the range of local UDP ports used by WebRTC").
  - Unset, empty or invalid means any local UDP port.
  - It is an enterprise policy, set system-wide: on Linux, a JSON file in
    `/etc/opt/chrome/policies/managed/`; on Windows, the registry; on macOS,
    a configuration profile. So it would change the user's own browser.
- **Would a fixed range make a browser Snowflake `unrestricted`?** Not
  tested. The idea: a fixed range plus a router UDP forward to that host,
  as a standalone proxy uses, could give the open mapping and filtering
  the probe needs. It would depend on the router keeping the source port
  for outbound traffic from forwarded ports.
  - The range must not overlap one already forwarded to another machine.
  - In the launcher it would mean a Chromium-based separate browser, or
    changing the user's own Chrome system-wide. Neither is done.
- **OS level (Linux):** `net.ipv4.ip_local_port_range` changes the ephemeral
  range for every program on the machine, not just the browser. Whether
  Firefox's ICE binds ephemeral ports from it is unverified.

## LAN proxy

Verified (Firefox source); the HTTP side is unverified in a live test:
- **WebRTC ICE over UDP never goes through a configured proxy.** With
  `media.peerconnection.ice.proxy_only=true`, UDP sockets are rejected
  (`nr_socket_prsock.cpp`), and only TCP through the proxy is left.
- **No TURN servers exist** in the Snowflake config (`config.js` `pcConfig`:
  STUN only). So `proxy_only` stops the proxy from serving clients.
- `proxy_only_if_behind_proxy` applies to pages loaded through a proxy,
  which includes the badge. The launcher locks it to `false`.
- Broker polling, the NAT probe and the relay WebSocket use ordinary
  network channels and follow `network.proxy.*` (unverified in a live test).
- **Net effect of `--proxy`:**
  - signalling and relay traffic leave through the proxy;
  - client WebRTC traffic leaves directly from the launcher's machine;
  - the proxy adds load and failure modes, but hides nothing from clients.

## Extensions

Decision: none besides Snowflake's own. `ExtensionSettings {"*": blocked}`,
with only the Snowflake GUID `allowed` (used by `--extension`; the other
modes never put it in the profile). The browser only loads one page, so
content blockers or script blockers would protect nothing, while adding
code, update traffic and attack surface.

## Coexistence with other proxies on the same IP

- **Several Snowflakes behind one IP is fine.** Verified: Roger Dingledine,
  https://forum.torproject.org/t/multiple-snowflake-proxies-behind-same-ip/4643
- **Don't mix bridge types on one IP.** Same source, and Gus (Tor Project),
  tor-relays 2022-02: if a censor blocks one, it blocks the other. A browser
  Snowflake on an IP that also hosts an obfs4 bridge adds to that coupling.
- **Bandwidth.** Each proxy's cap is separate; the badge's is 256k (up+down)
  by default. Add them up against the connection.
- **Value.** One client at a time, in the strict pool. Next to an uncapped
  open-NAT standalone proxy it adds little capacity, but likely serves
  clients that the open pool doesn't get to first.

## Risks of running it

This section isn't legal advice. Likelihood ratings are my assessment;
sources are listed. Jurisdictions considered: the US, Canada, EU/UK.

| Risk | Likelihood | Evidence |
|---|---|---|
| Abuse or DMCA complaints | Low | Not an exit; nothing leaves toward third parties. Tor: "A bridge isn't likely to receive any abuse complaints" (https://community.torproject.org/relay/types-of-relays/, verified). |
| Legal action | Low | EFF knows of no one prosecuted for running a relay (US, https://community.torproject.org/relay/community-resources/eff-tor-legal-faq/, verified). DMCA §512(a) and DSA Art. 4 "mere conduit" cover passing traffic through (unverified for individuals). Canada: untested. Every raid or seizure found involved exits or operator organisations (e.g. Artikel 5 e.V., 2024, exit). None involved a bridge or Snowflake proxy. |
| ISP terms | Low | Telus AUP prohibits "maintaining a relay service open to the general public" (verified). Rogers/Shaw have "no servers" clauses (unverified). Enforcement follows complaints, and none are expected. A Tor bridge would match this wording more clearly than Snowflake does. |
| Your IP blocked in censoring countries | Medium | Censors can enumerate proxies by posing as clients (Bocovich et al., USENIX Security 2024). The block applies only inside that country. |
| Commercial blocklisting | Low | No evidence found. Exit and listed relays are what get blocklisted; bridges and Snowflake proxies aren't published. |
| Travel or personal targeting | Low | No documented cases found. Precaution: don't carry configs or logs to censoring countries. |
| Browser exploit via WebRTC | Low if patched | Strangers start WebRTC sessions with this browser. Past bugs include usrsctp CVE-2020-6831. Mitigations: latest release every run, throwaway profile, nothing else browsed, policy lockdown. It still runs as your user. |
| Logs with client IPs | Low | Redacted by default; logs pruned after 7 days. |
| Data caps | Medium | At most about 680 GB/month at a saturated 256k (262144 B/s × 30 days). Corrected 2026-11-11: an earlier entry said 85 GB, an arithmetic error. |

## Search engine and default-browser checks

Tested 2026-11-11 on the Linux machine (Firefox 160.0):
- **Engines:** Firefox 160's bundled `search-config-v2.json` (in
  `browser/omni.ja`, `defaults/settings/main/`) defines 142 engine names
  across all regions and locales. Policy `SearchEngines` (release since
  Firefox 139) with `Default`/`DefaultPrivate` DuckDuckGo, `PreventInstalls`
  and `Remove` = the other 141 names. In the run's `search.json.mozlz4`,
  DuckDuckGo was the only engine with `hidden` false (Google, Bing,
  Perplexity, Wikipedia (en), eBay present but `hidden: true`);
  `appDefaultEngineId` and `privateDefaultEngineId` were `ddg`.
- **Built-in engines are hidden, not deleted.** `Policies.sys.mjs` calls
  `SearchService.removeEngine()`, which for application-provided engines
  sets them hidden.
- **The list must be maintained.** `Remove` matches by display name, so a
  new built-in engine in a later Firefox would appear next to DuckDuckGo.
  `tools/search-engines.sh` compares the policy with a cached install's
  config (exit 1 if anything is missing; `--print` lists the names).
- **Region lookup:** without changes, Firefox set `browser.search.region`
  to `CA` from `location.services.mozilla.com`. With
  `browser.region.network.url` = "" and `browser.region.update.enabled` =
  false (both exist in 160), no region was recorded.
- **Default-browser checks:** `DontCheckDefaultBrowser` sets and locks
  `browser.shell.checkDefaultBrowser` = false; user.js also sets
  `browser.shell.skipDefaultBrowserCheckOnFirstRun`.
  `DisableDefaultBrowserAgent` is implemented in the Windows agent itself;
  on Linux/macOS the policy entry exists only so `about:policies` doesn't
  show an error (`Policies.sys.mjs` comment), so it is safe in the shared
  file.
- `unzip` warns about `browser/omni.ja` ("extra bytes at beginning",
  Mozilla's optimized jar layout) and exits non-zero, but extracts files
  correctly.

## DNS

### What the separate Firefox uses

- **Settable:** policy `DNSOverHTTPS` (`Enabled`, `ProviderURL`,
  `ExcludedDomains`, `Fallback`, `Locked`; release since Firefox 63), or the
  `network.trr.*` prefs. Neither is set.
- **Firefox's automatic DoH rollout is off here** (verified,
  `DoHController.sys.mjs` `maybeEnableHeuristics`): if "any non-DoH
  enterprise policies [are] active", `checkEnterprisePolicy()` returns
  `policy_without_doh` and DoH is set to `policyDisabled`. This launcher
  always has policies. (In Canada and the US, an ordinary Firefox would
  otherwise turn DoH on by itself.)
- **Tested 2026-11-11** (headless, `MOZ_LOG=TRRService:5,nsHostResolver:4`):
  `TRRService ... mode=0`, and every `NameLookup` had
  `effectiveTRRmode: 1` (TRR disabled for the request). So all lookups use
  the OS resolver. Snowflake started normally.

### Hostnames the separate Firefox looked up (45 s, badge mode)

- **Snowflake:**
  - `embed-snowflake.torproject.org` (the page);
  - `snowflake-broker.torproject.net` (broker and NAT probe);
  - `snowflake.freehaven.net` (relay);
  - `stun1.l.google.com` (STUN for the NAT probe).
- **Mozilla background services:**
  - `firefox.settings.services.mozilla.com`,
    `firefox-settings-attachments.cdn.mozilla.net` and
    `content-signature-2.cdn.mozilla.net` (Remote Settings: certificate
    revocation, blocklists, search config);
  - `push.services.mozilla.com` (Web Push);
  - `services.addons.mozilla.org`;
  - `aus5.mozilla.org`;
  - `ads.mozilla.org`.
- **Media plugin downloads:** `ciscobinary.openh264.org` (OpenH264),
  `dl.google.com` and `update.googleapis.com` (Widevine DRM). Snowflake uses
  data channels only and needs neither.

Each run is a new profile, so these first-run downloads and checks repeat
every run. Not yet disabled. Candidates: `EncryptedMediaExtensions`
(Widevine), `media.gmp-*` prefs (OpenH264 and the plugin update check at
aus5), `dom.push.connection.enabled`, and the new-tab/sponsored-content
prefs. Remote Settings should stay on (it carries security data).

### What DoH could and couldn't hide (checked 2026-11-11)

- None of the Snowflake hosts publish HTTPS/ECH DNS records:
  `embed-snowflake.torproject.org` (CNAME `static.torproject.org`),
  `snowflake-broker.torproject.net` and `snowflake.freehaven.net` (CNAME
  `snowflake.torproject.net`) returned no HTTPS record (`dig HTTPS`). They
  are Tor-run servers, not behind a CDN.
- So TLS server names (SNI) and server IPs stay visible to the local
  network and the ISP **whatever the DNS setup**. DoH only hides the DNS
  queries themselves.
- Firefox 160 has `network.dns.native_https_query`, so DoH is not a
  prerequisite for ECH in general. It is simply not available for these
  hosts.
- DNS tampering can't redirect Snowflake traffic unnoticed: every
  connection is HTTPS/WSS with certificate checks (and HTTPS-only mode). The
  worst a hostile resolver can do is block it.

### Recommendation, by deployment

| Where it runs | DNS | Why |
|---|---|---|
| Home network, ordinary ISP DNS | System | DoH would hide only the DNS queries; SNI and IPs show the same thing. |
| Network with DNS filtering the owner chose (Pi-hole, parental controls, school, workplace) | System | DoH would bypass the owner's filtering, which may break their rules (acceptable use). |
| Public or untrusted Wi-Fi (café, hotel, campus) | System, or DoH by choice | The operator sees the Tor names via SNI anyway; tampering can only block. DoH with `Fallback: false` breaks before a captive-portal login (this Firefox has captive-portal detection off), so log in with another browser first. |
| Network whose DNS blocks or alters `torproject.org` names | DoH, if the deployer is entitled to bypass it | It is the only DNS change that makes Snowflake reach the page there. On someone else's network this is a policy decision for the deployer. |
| A country that censors Tor | Don't run a proxy there | Snowflake proxies belong on the uncensored side; see Risks. |

- **Default:** keep the system resolver. It respects the network's own DNS
  (filtering, split-horizon names, captive portals) and adds no third
  party.
- **Opt-in DoH:** a deployer on a network that blocks Tor names, or who
  doesn't trust the local resolver, can choose DoH and a provider. That is
  a trust decision about the provider. Not implemented yet (it would be the
  `DNSOverHTTPS` policy, `Fallback: false`).
- **Modes not affected:** the default mode uses the visitor's or user's own
  browser DNS settings, which the launcher doesn't touch. The static site
  is the same: visitors' browsers decide.

## Modes beyond the bare page (2026-11-11)

### Info page

Tested 2026-11-11 on the Linux machine (Firefox 160.0, a scratch copy of the install
with the planned policy, headless, MOZ_LOG console):
- A local page `file://<profile>/sfb-page/index.html` with an iframe of the
  Snowflake page and a seeded consent cookie:
  - default `network.cookie.cookieBehavior` = 5 (Total Cookie Protection):
    `Snowflake: Currently not active.` The framed page's storage is
    partitioned under the `file:` top level, so the unpartitioned seeded
    cookie isn't visible to it;
  - `cookieBehavior` = 4: `Starting snowflake`, NAT probe, broker polling.
    The iframe's `console.log` reaches MOZ_LOG like the top-level page's.
- **WebsiteFilter** exception `file:///*/sfb-page/index.html`: the page
  loads; `other.html` in the same folder does not (0 starts).
- **Decision:** the info page is offered only in the separate Firefox
  (`--firefox --info-page`), whose profile gets `cookieBehavior` = 4. That
  profile loads nothing but this page and the Snowflake page. Not offered
  for the user's own browser, where consent in a `file:` page would be
  partitioned or lost (unverified per browser).
- Real run on the Linux machine's display: the page rendered, Snowflake
  started with no click, log had 0 IPv4 matches. Also on the Windows
  machine (headless):
  `file:///C:/...` URL allowed by the same exception, started, 0 IPs.

### Extension mode

Tested 2026-11-11 on the Linux machine (Firefox 160.0, snowflake-webext 0.10.2 from
AMO):
- **Latest version:** `https://addons.mozilla.org/api/v5/addons/addon/torproject-snowflake/`
  gives `current_version.version` 0.10.2, `file.url`, `file.hash`
  (`sha256:e08b1393...`), permissions `["storage"]`, GUID
  `{b11bea1f-a888-4332-8d8a-cec2be7d24b9}`. The download matched the hash.
- **Loading from the profile:** the XPI copied to
  `<profile>/extensions/<GUID>.xpi` with `extensions.autoDisableScopes` = 0
  and policy `ExtensionSettings` `"*": blocked` plus the GUID `allowed`:
  `extensions.json` shows it `active: true`, `signedState: 2` (signed),
  `location: app-profile`. So one shared policy serves every mode; no
  second Firefox install is needed.
- **Consent:** with `ExtensionStorageIDB.enabled` = false and
  `browser-extension-data/<GUID>/storage.js` =
  `{"snowflake-consented":true,"snowflake-enabled":true}`, the extension
  logged `Starting snowflake` with no click. Its background page's console
  reaches MOZ_LOG.
- **It still opens `consent.html`** ("Thank you for installing...") on
  first run: `snowflake.js` `runtime.onInstalled` with reason `install`
  always opens it, whatever is stored. The launcher tells the user no click
  is needed.
- The extension's `debug` is a constant (`debug = false`); no option.
- **Consenting on that page anyway** (read in `consent.js` and
  `snowflake.js` 0.10.2): the button posts `{consent: true}` over a runtime
  port; the background page's `onConnect` handler calls
  `setConsented(true)` and `storeEnabled(true)`, the same values the
  launcher pre-seeds. Clicking it is harmless and idempotent. The page's
  "remove" button calls `management.uninstallSelf` with a confirmation
  dialog.
- **Toolbar button:** policy `ExtensionSettings[<GUID>].default_area` =
  `navbar` (schema: "Place the extension's button on the toolbar").
  `ExtensionActions.sys.mjs` reads it through
  `Services.policies.getExtensionSettings()` for any install method. Tested
  2026-11-11: the kept profile's `browser.uiCustomization.state` had
  `_b11bea1f-a888-4332-8d8a-cec2be7d24b9_-browser-action` in `nav-bar`, and
  `unified-extensions-area` was empty.

### Default browser mode

- **Detection** (detection only; nothing in the user's browser is changed):
  - Linux: `xdg-settings get default-web-browser`, mapped by `.desktop`
    name; Debian's `debian-sensible-browser.desktop` is followed through
    the `x-www-browser` alternative (on the test machine: `firefox-esr`). Installed
    browsers from binaries on `PATH`, then `.desktop` files in the XDG data
    dirs (covers Flatpak/Snap exports).
  - Windows: `HKCU\...\UrlAssociations\https\UserChoice` ProgId; installed
    browsers from `StartMenuInternet` (HKCU, HKLM, WOW6432Node). On the Windows
    machine (SSH logon) UserChoice was empty and Firefox, Chrome, Edge were found.
    IE's entry has a `shell\open\command` key with no default value, which
    threw under `Set-StrictMode` until reads went through `GetValue`.
  - macOS: LaunchServices `LSHandlers` (https, `LSHandlerRoleAll`); none
    recorded means Safari. Untested.
- **Background tabs in Chrome** (developer.chrome.com, "Heavy throttling of
  chained JS timers", Chrome 88): a hidden tab's timers are checked once per
  second ("WebRTC is in use", i.e. an open `RTCDataChannel`), and once per
  minute (intensive throttling) after 5 minutes hidden with no WebRTC in
  use. So pacing slows to 1 s steps while serving a user, and broker polls
  (every 20 s or more) may be delayed up to a minute when idle. The page
  and the launcher tell users to keep the tab in its own window.

### Debug on by default

Since 2026-11-11 `debug=1` is the default (`--no-debug` turns it off). In
the separate Firefox this adds SDP and broker detail to the log; the SDP
lines are replaced with `[SDP redacted]` (redaction tests cover
`Received:\n\nv=0...` lines). The log grows by a few lines per match.

### Background tabs

Tested 2026-11-11 on the Linux machine (test page: a 100 ms
`setInterval` logging its average interval every 10 s, two tabs, 80-100 s,
real window):

| Setup | Background tab interval |
|---|---|
| Firefox 160, our profile, `file:` pages | 100 ms (no throttling, even with a default profile) |
| Firefox ESR 153, default profile, `http://127.0.0.1` pages | about 1000 ms |
| Firefox ESR 153, plus the four prefs below | 100 ms |

- The `http:` test ran on the system Firefox ESR because the launcher's
  Firefox policy blocks every page but the Snowflake page and its own
  `sfb-page` files. The four prefs exist in Firefox 160 (`strings
  libxul.so`, `browser/defaults/preferences/firefox.js`).
- Headless Firefox didn't throttle in any setup, so this has to be measured
  with a real window.
- **Tab unloading** (verified, Firefox 160
  `moz-src/browser/components/tabbrowser/TabUnloader.sys.mjs`): on low
  memory Firefox unloads background tabs. It never unloads tabs playing
  sound or `usingWebRTC`, which means `browserHasStreams` (camera/mic) or
  `hasActivePeerConnections()`. An idle Snowflake waiting for a client has
  neither. `browser.tabs.unloadOnLowMemory` is `true` on Windows and macOS
  and `false` on Linux (`firefox.js`).
- **Decision:** `lib/user.js` sets `browser.tabs.unloadOnLowMemory=false`,
  `dom.min_background_timeout_value=4`,
  `dom.min_background_timeout_value_without_budget_throttling=4` and
  `dom.timeout.enable_budget_timer_throttling=false`.
- **Real run** (`--firefox`, Firefox 160, Snowflake page in the background
  behind the notes tab): `Starting snowflake`, broker polls continued, and a
  client was served (`WebRTC DataChannel opened!`) within about 1 minute.
- **Not covered:** OS sleep or hibernation (nothing in the browser can
  prevent that), macOS App Nap (unverified), and the user's own browser in
  the default mode (Chrome's Memory Saver and Edge's Sleeping Tabs are not
  changed).

### Notes tab and tab order

Tested 2026-11-11 (Firefox 160, headless and windowed): `firefox notes.html
index.html` opens both, and the **first** URL is the selected tab
(`document.hidden=false`); the second is in the background. The launcher
passes the notes page first so it is what the person sees, with the
Snowflake page second. With `--extension` only the notes page is passed; the
extension opens its own consent tab. Policy exception
`file:///*/sfb-page/notes.html`; screenshot 2026-11-11: rendered, Snowflake
tab beside it.

## Cross-platform

### Linux double-click launcher

A `.desktop` file can't find its own folder: `%k` (the desktop file's
location) expanded to nothing under `gio launch` (GLib 2.84.4, tested
2026-11-11: `Exec=/usr/bin/touch "k-was-[%k]"` created `k-was-[]`), and
the spec doesn't allow shell quoting in `Exec` (`desktop-file-validate`).
Replaced by `start-linux.sh`, which, when started without a terminal,
reopens itself in the first terminal program found
(`x-terminal-emulator`, `gnome-terminal`, ..., `xterm`). Tested with a stub
`x-terminal-emulator`.

It pauses ("Press Enter to close this window") only when the window was
opened to run it, because that window closes when the script exits. That
means either it reopened itself (`SFB_IN_TERMINAL`), or its parent process
(`/proc/$PPID/comm`, else `ps`) isn't a known shell, as with a file
manager's "Run in Terminal". Typed in a shell, e.g. `./start-linux.sh
--help`, it doesn't pause. An unknown or unreadable parent pauses: an extra
prompt is harmless. Tested with script(1) and a stub `bin/snowflake.sh`
(tests/run.sh). Not changed on macOS: Finder runs a `.command` through a
shell, so its parent can't tell a double-click from typing.

### Architecture (ARM builds)

Verified 2026-11-11: `releases/160.0/SHA512SUMS` lists `linux-x86_64`,
`linux-aarch64`, `win64`, `win64-aarch64` and a universal `mac` dmg, all
`en-US`. The launcher downloads the build for the machine:
- **Linux:** `uname -m` (`x86_64`/`amd64` → `linux-x86_64`,
  `aarch64`/`arm64` → `linux-aarch64`) and `getconf LONG_BIT` must be 64.
  32-bit Raspberry Pi OS runs on a 64-bit kernel on Pi 3/4/5, so
  `uname -m` says `aarch64` while the userland can't run a 64-bit Firefox
  (unverified on a Pi). Anything else is refused before downloading.
- **Windows:** the hardware's `PROCESSOR_ARCHITECTURE` from
  `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment`
  (`AMD64` → `win64`, `ARM64` → `win64-aarch64`). The environment variable
  of the same name is the process's, and an x64 PowerShell under emulation
  on ARM reports `AMD64`.
- **Untested** on ARM hardware: the aarch64 Linux download and the
  `win64-aarch64` installer (same `/ExtractDir` and Authenticode signer
  assumed). Covered by unit tests with injected architectures only.

### Windows: run from inside the zip

Explorer can open a zip like a folder. Starting a `.cmd` from there makes it
extract just that file to a temporary folder, so `snowflake.ps1`, `lib\` and
`platform\` aren't beside it (widely documented Windows behaviour; not
re-tested here). `start-windows.cmd` checks for the three files and, if
they're missing, explains **Extract All**. Whether SmartScreen or the
"Open File - Security Warning" prompt appears for the extracted `.cmd` with
its Mark of the Web hasn't been checked on a desktop session.

### Windows: PSModulePath from PowerShell 7

Tested 2026-11-12 on the Windows machine: `Start-Process powershell.exe` from
pwsh 7.6 passes pwsh's `PSModulePath` (its own module folders first). In
that 5.1 process, `Get-Command Get-FileHash` returns nothing and
`--extension` failed with "The term 'Get-FileHash' is not recognized". Run
directly as a native command from pwsh, or from `cmd` with `PSModulePath`
cleared, 5.1 finds it (`Microsoft.PowerShell.Utility`). In 5.1,
`Get-FileHash` is a function in that module, not a compiled cmdlet.
- **Fixes:** hashes are computed with .NET (`Get-FileDigest` in
  `lib/common.ps1`), and `start-windows.cmd` runs `set "PSModulePath="`
  before `powershell.exe`, so 5.1 rebuilds its default path.
- **Tested:** `tests/run.ps1` includes an `--extension` dry run with
  PowerShell 7's module folder first on `PSModulePath`, plus SHA-256/512
  known-answer tests. Through the `.cmd` with that path set: dry run
  succeeded. The new test wasn't seen failing against the old code.

### Linux end-to-end after the 2026-11 changes

Run 2026-11-29 on the development machine's desktop, `bin/snowflake.sh
--firefox -q` (no terminal):
- The old `snowflake-browser` cache, data and state folders were moved to
  `snowflake-onramp` (the cache held a read-only Firefox 160.0).
- 161.0 was offered (newer than the cached 160.0), downloaded without a
  question because of `-q`, verified (signature by the pinned key with the
  release's `KEY` merged, SHA512 match) and installed.
- The profile got 38 prefs (now including `browser.bypassAutoTriggerActions`);
  Snowflake started, reached the broker and a relay; the log had no IPv4
  addresses.
- SIGTERM to the launcher stopped Firefox and removed the temporary profile.
  `--cache` then listed 161.0 and 160.0 under the new folder.

### Windows (Windows 10 22H2, PowerShell 5.1 and 7.6)

Tested 2026-11-11 over SSH:
- **Signature:** `Firefox Setup 160.0.exe` and the extracted `firefox.exe`:
  Authenticode `Valid`, subject `CN=Mozilla Corporation, OU=Firefox
  Engineering Operations, O=Mozilla Corporation, L=San Francisco,
  S=California, C=US`, chain DigiCert Trusted G4 Code Signing RSA4096
  SHA384 2021 CA1 → DigiCert Trusted Root G4. The launcher pins CN and O.
  The installer's SHA512 matched `SHA512SUMS`.
- **Extraction without installing:** `"Firefox Setup.exe" /ExtractDir=<dir>`
  writes `core\firefox.exe` etc., exit 0. **The path must not be quoted**:
  quoted paths (with or without spaces) exit 1 with nothing extracted;
  unquoted paths work, spaces included.
- **Consent:** `winsqlite3.dll` (built in) through P/Invoke creates
  `cookies.sqlite`; Firefox picked up the cookie (no click).
  `sqlite3_open16` creates a UTF-16 database by default; the launcher sets
  `PRAGMA encoding = 'UTF-8'` first so the file matches Linux/macOS.
- **Logging:** Firefox has no usable stderr on Windows. `MOZ_LOG_FILE`
  gives one file per process (`moz.moz_log`, `moz.child-N.moz_log`).
  Without `sync` in `MOZ_LOG`, the files stayed at 0 bytes while Firefox
  ran (buffered until exit); with `timestamp,sync,console:4` lines appear
  immediately. The launcher reads them incrementally, redacts, and deletes
  the raw files at exit (they hold unredacted SDP), even with `--keep`.
- **Stopping Firefox:** `taskkill /T` returned "Access denied" for part of
  the tree, and WMI (`Get-CimInstance Win32_Process`) was denied in the SSH
  logon. The launcher records the tree with the Toolhelp snapshot API
  (parent PIDs, no special rights) while Firefox runs, then
  `CloseMainWindow`, 10 s, and `Stop-Process` for what remains. Tested:
  closing Firefox left 0 of 11 processes and removed the profile.
- **Policies:** the Windows machine has `HKLM\Software\Policies\Mozilla\Firefox\Certificates`
  (empty). Firefox 160's `EnterprisePoliciesParent.sys.mjs` builds a
  `CombinedProvider`: JSON first, then GPO (Windows) or macOS policies;
  "each one takes precedence over those added before it when top-level
  policies conflict". So only a conflicting top-level policy matters; the
  launcher refuses only then. On Linux the system file at
  `/etc/firefox/policies/policies.json` is still read *instead of* the
  bundled one (`_getLocalConfigurationFile`), so that refusal stays.
- **Results:** `tests/run.ps1` 59/59 on both PowerShell versions; real
  `--firefox`, `--firefox --info-page` and `--extension` runs (headless via
  the `SFB_HEADLESS` test hook) started with no click, logged live, 0 IPv4
  in logs, 0 leftover processes, profile removed. `start-windows.cmd`
  ran with arguments and paused. Over SSH, ending the session kills
  everything it started, so the launcher's cleanup can't be observed after
  a dropped session; that is an SSH artifact.
- **Read-only cache:** after verification every file of the install gets
  the read-only attribute (`Set-TreeReadOnly`), matching Linux and macOS.
  The attribute protects files only: Windows ignores it on folders, so new
  files can still be added. An ACL deny would also cover that, but a
  non-technical user deleting the folder would then hit "access denied".
  Pruning and cleanup clear the attribute first (`Remove-Tree`). Installs
  cached before then stay writable until replaced by a newer version.
  Tested 2026-11-28 with 161.0 (`--firefox -q`): all 76 files read-only,
  and a headless run from that install started Snowflake (broker reached,
  SDP redacted, no IPv4 addresses in the log).
- **Desktop session** (2026-11-28, `start-windows.cmd` in an RDP session via a
  scheduled task with "only when logged on"): the account's default was
  Edge (`UserChoice` `MSEdgeHTM`), so the launcher opened Edge, which showed
  its first-run setup over the page. Edge is now never used (project
  decision): an Edge default falls back to the first installed browser on
  the preference list (Firefox here) with a message saying why.
  Re-run: Firefox (`C:\Program Files\Mozilla Firefox`) opened the page
  ("Snowflake is off", **Enabled** switch), under Firefox's own first-run
  "Welcome to Firefox" terms dialog. The launcher doesn't change the user's
  browser, so a never-used browser shows its welcome screen first; README
  says so.
- **Launcher process (bug found and fixed 2026-11-28):** on a desktop,
  `firefox.exe` is a short "launcher process" that starts the browser and
  exits at once with status 0. The launcher took that for Firefox closing,
  ended the run and cleaned up (stopping the browser, deleting the profile)
  within seconds; the log stayed empty. Measured in the RDP session with a
  throwaway profile: plain start, the started process had exited after 10 s
  while 10 browser processes ran; with `--wait-for-browser` it was still
  running alongside them. Over SSH (`--headless`) it never showed. Fixed by
  passing `--wait-for-browser`; stopping now asks the browser's windows to
  close (the launcher process has none) before forcing. Re-test: Firefox
  kept running, Snowflake started and connected to a user, no IPv4 in the
  log; closing the window ended the run with "Firefox exited with status 0",
  all 12 processes gone and the temporary profile deleted.
- **Prompts seen on a desktop with `--firefox`** (Firefox 161, first start
  of a new install path): Windows Defender Firewall's "has blocked some
  features of Firefox" dialog for the cached `firefox.exe` (Snowflake
  connected to a user while it was unanswered), and a "Would you like to pin
  Firefox to your taskbar?" notification from Firefox (since stopped; see
  "Windows 'pin Firefox to your taskbar?' notification"). Firefox's
  first-run and terms screens did not appear (policies). The firewall
  question is per program path, so it comes back for each new version and
  came back once after the folder rename (`snowflake-browser` to
  `snowflake-onramp`, moved for real on this machine 2026-11-29).
- **Download question in a real console** (same RDP session,
  `start-windows.cmd --firefox`, empty test cache, `n` typed on the
  keyboard): the question appeared, `n` was read through
  `[Console]::In.ReadLine()`, the "nothing was downloaded" message followed
  and the `.cmd` waited at "Press any key"; nothing was written to the cache.
  One message line was longer than the 120-column console and wrapped; it is
  now two lines.
- **Download question:** in an SSH session `[Console]::IsInputRedirected` is
  true, so the launcher doesn't ask. Without `-q` it reported the newer
  161.0, kept the cached 160.0 and downloaded nothing; with `-q` it
  downloaded, verified and installed 161.0. `tests/run.ps1` passes under
  PowerShell 7.6 and 5.1 (104 checks each).
- **Not yet done:** a visible-window run by a person (double-click
  `start-windows.cmd`, default browser opening).

### macOS

Not run yet (by decision; tested manually later). What is unverified:
Mozilla's Team ID `43AQ936H96` (from memory, not checked), that Firefox
still starts after `distribution/policies.json` is added to the signed
bundle (curl downloads are not quarantined, so Gatekeeper should not
re-check), `set -m` process groups for cleanup, LaunchServices default
detection. bash 3.2 compatibility was checked by reading only: building
bash 3.2.57 in scratch to run the suite was blocked here. See [MANUAL → macOS checklist](MANUAL.md#macos-checklist).

## GitHub Pages

Tested 2026-11-13 with `curl -I`:
- `https://pages.github.com/` and `https://octocat.github.io/` (200) sent
  `server: GitHub.com` and `access-control-allow-origin: *`, and no
  `Content-Security-Policy`, `X-Content-Type-Options`, `X-Frame-Options` or
  `Referrer-Policy`.
- Pages has no way to add response headers (no `_headers` or `.htaccess`):
  GitHub community discussions #54257 and #199121 (unverified against
  GitHub's own docs). So the MANUAL's recommended headers can't be applied
  there; the page's `<meta>` CSP and referrer policy are what protect it.
- `github.io` is on the Public Suffix List, so each `USER.github.io` is its
  own site for storage partitioning: the badge's consent isn't shared with
  other users' Pages sites (unverified in a browser).
- Action versions pinned in `.github/workflows/pages.yml` (tags read with
  `git ls-remote`, 2026-11-13): checkout v7.0.1, configure-pages v6.0.0
  (output `base_url`, e.g. `https://octocat.github.io/my-repo`, no trailing
  slash), upload-pages-artifact v5.0.0, deploy-pages v5.0.1. The workflow
  has not yet run on GitHub.

## Frame sandbox

Added 2026-11-30 to the Snowflake `<iframe>` on the site and info pages:
`sandbox="allow-scripts allow-same-origin allow-popups
allow-popups-to-escape-sandbox allow-modals"`.
- **Why:** if `embed-snowflake.torproject.org` were compromised, its frame
  could try to navigate the visitor's tab away (to a phishing page, say).
  The sandbox removes that; the CSP already limits what the frame is.
- **What Tor's page needs** (read 2026-11-29/30: `embed.html`, `embed.js`,
  `popup.js`):
  - scripts;
  - its own origin, for `localStorage` (the Enabled setting) and the
    legacy consent cookie;
  - a new tab for its one link (`<a target="_blank">` "Learn more"),
    opened unsandboxed;
  - `allow-modals`: the HTML spec suppresses `beforeunload` prompts from a
    sandboxed frame without it, and `silent=0` relies on that "leave
    page?" prompt;
  - not needed: no forms, downloads, or top-level navigation. Its 24 h
    `meta refresh` still works, because `allow-scripts` lifts the sandbox's
    block on automatic features.
- `allow-scripts` with `allow-same-origin` only defeats a sandbox for
  same-origin content; this frame is cross-origin, so the page can't reach
  it either way.
- **Tested 2026-11-30:**
  - System Firefox, site page over HTTP with its CSP header (Marionette):
    clicking the switch stored `snowflake-allow` = `1`; the page reached
    "Your Snowflake is ready to help users circumvent censorship"; "Learn
    more" opened a new tab; `top.location = ...` from the frame threw
    `SecurityError` and the page stayed put.
  - Launcher Firefox 161, `--firefox --info-page` headless: `Starting
    snowflake` with no click, NAT type `restricted`.
  - Not tested: Chrome and other browsers (same spec; unverified), and
    the "leave page?" prompt itself.

## Favicon

Added 2026-11-30:
- **Source:** Tor's embedded Snowflake page uses
  `https://embed-snowflake.torproject.org/assets/toolbar-on.ico` (the purple
  snowflake, 32x32, sha256 `5d3fae97...c867`). It was converted to PNG
  (`page/favicon.png`, 2279 bytes, pixel-identical) and embedded in both
  templates as a `data:` URI, so it needs no request and works from
  `file:` pages and in the locked-down Firefox. Not used: Tor's purple
  onion (snowflake.torproject.org's favicon), Tor's main logo, which would
  make a volunteer page look like an official Tor Project site.
- **CSP:** favicons fall under `img-src` (MDN). With `default-src 'none'`
  they were blocked, so every page's `<meta>` CSP, the MANUAL's header
  examples, `tools/apache-vhost.conf.in` and http-public's sor vhost now add
  `img-src data:`. That allows inline images only; nothing is fetched.
- **Tested** (Marionette, reading the tab's icon from the browser UI): the
  site page over HTTP with the CSP header, in the system Firefox; the notes
  tab from a `file:` URL in the launcher's Firefox 161 with its policies.
  Both showed the `data:` icon. Firefox 161 needs
  `MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1` for Marionette's chrome context (the
  older `-remote-allow-system-access` flag is refused).

## Cloudflare in front of the site

**Observed 2026-11-29** (`curl -sS https://sor.jas0n.ca/`, compared with a
fresh `tools/create_site_dist.sh --url https://sor.jas0n.ca/` build):
- **The served page matched the build except for one line.** Cloudflare
  inserted an inline `<script>` before `</body>`. Response headers:
  `server: cloudflare`, `cf-cache-status: DYNAMIC`, and the site's own CSP.
- **The script is JavaScript detections.** It embeds the request's ray ID,
  then adds a hidden iframe that loads
  `/cdn-cgi/challenge-platform/scripts/jsd/main.js`. So it differs on every
  response.

**Why the CSP blocks it.** The CSP is `default-src 'none'` with no
`script-src`, sent both as the vhost header and as the page's `<meta>`:
- the inline script needs `'unsafe-inline'`, a hash or a nonce, and a hash
  can't match a script that changes every time;
- `main.js` would need `script-src 'self'`, and its iframe and report-back
  request would need more.

The Snowflake switch works either way.

**What allowing it would take** (Cloudflare docs, read 2026-11-29:
[bots: JavaScript detections](https://developers.cloudflare.com/bots/reference/javascript-detections/),
[challenges: JavaScript detections](https://developers.cloudflare.com/cloudflare-challenges/challenge-types/javascript-detections/),
[Bot Fight Mode](https://developers.cloudflare.com/bots/get-started/bot-fight-mode/)):
- Cloudflare adds a nonce to the scripts it injects by reading the CSP
  response header. A nonce set only in a `<meta>` tag isn't supported. So
  Apache would have to make a per-request nonce, e.g. from `mod_unique_id`,
  which http-public doesn't do.
- `/cdn-cgi/challenge-platform/` must be allowed (`script-src 'self'`).
- The browser enforces the header and `<meta>` policies together, and the
  `<meta>` one blocks all scripts. It would have to change or go, but it
  is what protects the GitHub Pages copy, which can't send headers.
- Cloudflare discourages `'unsafe-inline'` as the shortcut.

**Assessment and decision (2026-11-29): not allowed.**
- **It buys nothing for this page.** The result only feeds Cloudflare's bot
  rules, and Cloudflare says it "does not indicate whether a visitor is a
  human or a bot". A static page with no forms or logins has nothing for
  those rules to protect.
- **The page's safety rests on running no JavaScript next to Tor's frame.**
  Allowing it would run third-party fingerprinting code for visitors to a
  censorship-circumvention page.

**Recommendation** (dashboard not checked): turn off JavaScript detections
in Cloudflare (Security → Bots; Bot Fight Mode switches it on), for the
hostname if the plan allows (e.g. a Configuration Rule), otherwise for the
zone. The other `jas0n.ca` sites on http-public have a strict server-wide
CSP that very likely blocks it too (unverified). Leaving it on is
harmless, since it's blocked.

## Open measurements

1. **Limiter effectiveness under load.** Not yet observed; see "Measured
   effect of the limit".
2. **Background or minimised window.** Background-tab timers are covered
   (see [Background tabs](#background-tabs)). Still to check: that the
   limiter's pacing holds with the window minimised, and macOS App Nap.
3. **Coexistence.** About 2 h each way, badge off vs. on: compare a
   standalone proxy's client connections on the same IP, and `polled too
   soon` lines.
4. **`--proxy`.** With a real LAN proxy: broker and relay traffic in the
   proxy log; WebRTC UDP going out directly (`ss -u` / `tcpdump`).
5. **Windows visible window.** Double-click `start-windows.cmd` on a
   desktop: default browser opens the page; `--firefox` window shows no
   dialogs; Ctrl+C in the console window cleans up.
6. **macOS.** The [MANUAL's macOS checklist](MANUAL.md#macos-checklist).
7. **Info page in other browsers.** Whether consent persists for the
   framed page under `file:` in Chrome/Safari (would allow `--info-page`
   in the user's own browser).
8. **ARM builds.** Run `--firefox` on a 64-bit ARM Linux machine (e.g.
   a Raspberry Pi with a 64-bit system) and on Windows on ARM.
9. **Windows changes of 2026-11-11 (evening): done 2026-11-12.**
   `tests/run.ps1` 74/74 on PowerShell 5.1 and 7.6. Headless real runs:
   - `--firefox`: `win64` chosen, notes page written, Snowflake served two
     clients from the background tab;
   - `--extension`: extension variant of the notes page, a client served.

   Both: 0 IPv4 in the log, no Firefox processes or profile left. A copy of
   `start-windows.cmd` on its own printed the Extract All instructions
   and exited 1. Not checked: which tab is selected in a visible window on
   Windows (headless only).
