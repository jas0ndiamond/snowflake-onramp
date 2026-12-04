#!/usr/bin/env bash
# SC1090: the script under test is sourced from a computed path.
# SC2012: ls is only used on log names this suite controls.
# shellcheck disable=SC1090,SC2012
# Offline tests for snowflake.sh (Linux). No network, no real browsers:
# stub "firefox" in a fake cache, and stub browsers on PATH.
# Usage: bash tests/run.sh
set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT=$ROOT/bin/snowflake.sh
T=$(mktemp -d "${TMPDIR:-/tmp}/sfb-test.XXXXXXXX")
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT

PASS=0 FAIL=0
pass() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; [[ -z ${2:-} ]] || printf '     %s\n' "$2"; }
check() { local name=$1; shift; if "$@"; then pass "$name"; else fail "$name"; fi; }

# --- isolated environment ----------------------------------------------------------
export SFB_CACHE_DIR=$T/cache SFB_DATA_DIR=$T/data SFB_LOG_DIR=$T/logs
export SFB_RUNTIME_DIR=$T/run SFB_SYSTEM_POLICY=$T/etc/policies.json
export SFB_WATCHDOG_SECS=5 SFB_STOP_POLL_SECS=1
mkdir -p "$SFB_RUNTIME_DIR" "$T/etc"

STUB_DIR=$SFB_CACHE_DIR/firefox/160.0/firefox
mkdir -p "$STUB_DIR"
cat >"$STUB_DIR/firefox" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >"${STUB_ARGS:-/dev/null}"
printf 'crashreporter_disable=%s\n' "${MOZ_CRASHREPORTER_DISABLE:-}" >>"${STUB_ARGS:-/dev/null}"
case ${STUB_MODE:-ok} in
    ok)
        echo '2026-01-01 00:00:00.000000 UTC - [Child 1: Main Thread]: I/console log: "Snowflake: Starting snowflake"' >&2
        echo '2026-01-01 00:00:01.000000 UTC - [Child 1: Main Thread]: I/console log: "v=0\r\no=- 1 2 IN IP4 203.0.113.9\r\na=candidate:1 1 udp 1 198.51.100.7 5000 typ host\r\n"' >&2
        echo 'peer 2001:db8::7 from 192.0.2.44'
        exit 0 ;;
    inactive)
        echo 'I/console log: "Snowflake: Currently not active."' >&2
        sleep 3; exit 0 ;;
    sleep)
        echo $$ >"$STUB_PIDFILE"
        sleep 30; exit 0 ;;
    reload|reload-again|useroff)
        # Counts its starts in STUB_COUNT. "reload": the first start runs,
        # then the page reloads and comes back off (Tor's bug), like a newer
        # Firefox that made cookies.sqlite (user_version 99) and consumed the
        # cookie; later starts record the cookie DB and run, then exit.
        # "reload-again": every start turns itself off. "useroff": the user
        # switches it off (no reload banner).
        n=$(( $(cat "$STUB_COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$STUB_COUNT"
        prof=$(sed -n 's/.*--profile \([^ ]*\).*/\1/p' <<<"$*")
        line() { echo "2026-01-01 00:00:0$n.000000 UTC - [Child 1: Main Thread]: I/console log: \"$1\"" >&2; }
        if ((n > 1)); then
            sqlite3 "$prof/cookies.sqlite" "SELECT 'version=' || (SELECT user_version FROM pragma_user_version) || ' rows=' || count(*) FROM moz_cookies WHERE name = 'snowflake-allow' AND value = '1'" >>"$STUB_SEEN"
        fi
        line 'Snowflake: == snowflake proxy =='
        line 'Snowflake: Starting snowflake'
        if [[ $STUB_MODE == useroff ]]; then
            sleep 1; line 'Snowflake: Currently not active.'; sleep 3; exit 0
        fi
        if ((n == 1)) || [[ $STUB_MODE == reload-again ]]; then
            sqlite3 "$prof/cookies.sqlite" "PRAGMA user_version = 99; DELETE FROM moz_cookies;"
            sleep 1; line 'Snowflake: == snowflake proxy =='; line 'Snowflake: Currently not active.'
            sleep 6; exit 0
        fi
        sleep 1; exit 0 ;;
    fail) exit 3 ;;
esac
EOF
chmod +x "$STUB_DIR/firefox"

run() { "$SCRIPT" --firefox --offline "$@"; }

# --- argument parsing --------------------------------------------------------------------
parses() { (source "$SCRIPT"; parse_args "$@") >/dev/null 2>&1; }
rejects() { ! parses "$@"; }

check "default args parse" parses
check "ratelimit 256k" parses --ratelimit 256k
check "ratelimit 1m" parses --ratelimit 1m
check "ratelimit bytes" parses --ratelimit 65536
check "ratelimit off + allow" parses --ratelimit off --allow-uncapped
check "reject ratelimit off alone" rejects --ratelimit off
check "reject ratelimit below 10k" rejects --ratelimit 5k
check "reject ratelimit junk" rejects --ratelimit 12x
check "reject ratelimit injection" rejects --ratelimit '256k&debug=1'
check "reject unknown option" rejects --bogus
check "reject missing value" rejects --ratelimit
check "proxy http" parses --firefox --proxy http://192.168.1.10:3128
check "proxy socks5 hostname" parses --firefox --proxy socks5://proxy.lan:1080
check "proxy ipv6" parses --firefox --proxy 'http://[fd00::1]:3128'
check "reject proxy ftp" rejects --firefox --proxy ftp://h:21
check "reject proxy no port" rejects --firefox --proxy http://h
check "reject proxy port 0" rejects --firefox --proxy http://h:0
check "reject proxy port 70000" rejects --firefox --proxy http://h:70000
check "reject proxy quote in host" rejects --firefox --proxy 'http://h"x:80'
check "reject proxy-only-webrtc without proxy" rejects --firefox --proxy-only-webrtc
check "reject bad log-keep-days" rejects --firefox --log-keep-days x
check "debug on by default" test "$( (source "$SCRIPT"; parse_args; echo "$OPT_DEBUG$OPT_SILENT") )" = 10
check "--no-debug --silent" test "$( (source "$SCRIPT"; parse_args --no-debug --silent; echo "$OPT_DEBUG$OPT_SILENT") )" = 01
check "default URL" test "$( (source "$SCRIPT"; parse_args; badge_url) )" = 'https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1'
check "default mode is the default browser" test "$( (source "$SCRIPT"; parse_args; echo "$OPT_MODE") )" = browser
check "reject two modes" rejects --firefox --extension
check "reject --keep without --firefox" rejects --keep
check "reject --proxy without --firefox" rejects --proxy http://h:1
check "--extension takes --keep" parses --extension --keep
check "reject --info-page without --firefox" rejects --info-page
check "reject --force without --generate-site" rejects --force
check "reject --browser with --firefox" rejects --firefox --browser chrome
check "reject odd --browser name" rejects --browser 'a b'
check "reject --generate-site without dir" rejects --generate-site

bytes_of() { (source "$SCRIPT"; ratelimit_bytes "$1"); }
check "256k = 262144 bytes" test "$(bytes_of 256k)" = 262144
check "1m = 1048576 bytes" test "$(bytes_of 1m)" = 1048576

# --- preflight ------------------------------------------------------------------------------
touch "$SFB_SYSTEM_POLICY"
out=$(run --dry-run 2>&1); rc=$?
check "refuse when system policies.json exists" test "$rc" -ne 0
check "  ...and say why" grep -q 'would override' <<<"$out"
rm -f "$SFB_SYSTEM_POLICY"

# --- dry run: profile contents, policies, URL ---------------------------------------------
out=$(run --dry-run --keep 2>&1); rc=$?
check "dry-run --keep succeeds" test "$rc" -eq 0
prof=$(sed -n 's/^profile: *//p' <<<"$out")
check "profile created" test -d "$prof"
check "profile is mode 700" test "$(stat -c %a "$prof")" = 700
check "user.js copied" cmp -s "$ROOT/lib/user.js" "$prof/user.js"
check "no proxy prefs by default" bash -c "! grep -q network.proxy '$prof/user.js'"
cookie=$(sqlite3 "$prof/cookies.sqlite" "select name||'='||value||'@'||host||path||' secure='||isSecure from moz_cookies" 2>&1)
check "consent cookie seeded" test "$cookie" = "snowflake-allow=1@embed-snowflake.torproject.org/ secure=1"
check "cookie schema version" test "$(sqlite3 "$prof/cookies.sqlite" 'PRAGMA user_version')" = 17
check "URL carries default ratelimit" grep -qx 'url: *https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1' <<<"$out"
pol=$STUB_DIR/distribution/policies.json
check "policies.json installed into Firefox" cmp -s "$ROOT/lib/policies.json" "$pol"
check "policies.json is valid JSON" jq -e . "$pol" >/dev/null
check "WebsiteFilter blocks all" test "$(jq -r '.policies.WebsiteFilter.Block[0]' "$pol")" = '<all_urls>'
check "WebsiteFilter allows only the badge, info page and notes page" test "$(jq -c '.policies.WebsiteFilter.Exceptions' "$pol")" = '["https://embed-snowflake.torproject.org/*","file:///*/sfb-page/index.html","file:///*/sfb-page/notes.html"]'
check "tab unloading off (pref)" grep -q 'user_pref("browser.tabs.unloadOnLowMemory", false);' "$prof/user.js"
check "background timer clamp off (pref)" grep -q 'user_pref("dom.min_background_timeout_value", 4);' "$prof/user.js"
check "background budget throttling off (pref)" grep -q 'user_pref("dom.timeout.enable_budget_timer_throttling", false);' "$prof/user.js"
check "dry-run names the notes page" grep -qx "notes: *file://$prof/sfb-page/notes.html" <<<"$out"
check "notes page written" test -f "$prof/sfb-page/notes.html"
check "DuckDuckGo is the default search engine" test "$(jq -r '.policies.SearchEngines.Default + "/" + .policies.SearchEngines.DefaultPrivate' "$pol")" = DuckDuckGo/DuckDuckGo
check "DuckDuckGo is not removed" bash -c "! jq -r '.policies.SearchEngines.Remove[]' '$pol' | grep -qx DuckDuckGo"
check "other built-in engines removed" bash -c "jq -r '.policies.SearchEngines.Remove[]' '$pol' | grep -qx Google && test \$(jq '.policies.SearchEngines.Remove | length' '$pol') -gt 100"
check "no search engine installs" test "$(jq -r '.policies.SearchEngines.PreventInstalls' "$pol")" = true
check "default-browser check off (policy)" test "$(jq -r '.policies.DontCheckDefaultBrowser' "$pol")" = true
check "default-browser agent off (policy)" test "$(jq -r '.policies.DisableDefaultBrowserAgent' "$pol")" = true
check "no region lookup (pref)" grep -q 'user_pref("browser.region.network.url", "");' "$prof/user.js"
check "first-run default-browser check skipped (pref)" grep -q 'user_pref("browser.shell.skipDefaultBrowserCheckOnFirstRun", true);' "$prof/user.js"
check "Snowflake button pinned to the toolbar" test "$(jq -r '.policies.ExtensionSettings["{b11bea1f-a888-4332-8d8a-cec2be7d24b9}"].default_area' "$pol")" = navbar
check "only the Snowflake add-on allowed" test "$(jq -c '.policies.ExtensionSettings | del(.["*"]) | keys' "$pol")" = '["{b11bea1f-a888-4332-8d8a-cec2be7d24b9}"]'
check "all add-ons blocked" test "$(jq -r '.policies.ExtensionSettings["*"].installation_mode' "$pol")" = blocked
check "WebRTC locked on" test "$(jq -r '.policies.Preferences["media.peerconnection.enabled"].Value' "$pol")" = true
check "Terms of Use dialog skipped by policy" test "$(jq -r '.policies.SkipTermsOfUse' "$pol")" = true
check "ToU bypass pref in profile" grep -q 'user_pref("termsofuse.bypassNotification", true);' "$prof/user.js"
check "preonboarding off in profile" grep -q 'user_pref("browser.preonboarding.enabled", false);' "$prof/user.js"
check "data-policy bar bypassed in profile" grep -q 'user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);' "$prof/user.js"
check "no auto-triggered OS prompts (Windows pin to taskbar)" grep -q 'user_pref("browser.bypassAutoTriggerActions", true);' "$prof/user.js"
check "console: preflight reported" grep -q 'Snowflake:   preflight ok' <<<"$out"
check "console: policies reported" grep -qE 'Snowflake:   policies: (installed|up to date).*SkipTermsOfUse' <<<"$out"
check "console: profile reported" grep -q 'Snowflake:   profile: new kept profile' <<<"$out"
check "console: prefs reported" grep -qE 'Snowflake:   prefs: [0-9]+ prefs from lib/user.js' <<<"$out"
check "console: consent reported" grep -q 'Snowflake:   consent: seeded cookie' <<<"$out"

out=$(run --dry-run --keep --ratelimit 1m --no-debug --proxy socks5://10.0.0.2:1080 --proxy-only-webrtc 2>&1)
prof2=$(sed -n 's/^profile: *//p' <<<"$out")
check "URL carries custom ratelimit + debug" grep -qx 'url: *https://embed-snowflake.torproject.org/?ratelimit=1m&silent=0&debug=0' <<<"$out"
check "socks proxy prefs written" grep -q 'user_pref("network.proxy.socks", "10.0.0.2");' "$prof2/user.js"
check "socks remote DNS" grep -q 'socks_remote_dns", true' "$prof2/user.js"
check "proxy_only written when asked" grep -q 'ice.proxy_only", true' "$prof2/user.js"
check "console: proxy reported" grep -q 'prefs: LAN proxy socks5 10.0.0.2:1080' <<<"$out"
check "console: proxy_only warned" grep -q 'WARNING: --proxy-only-webrtc' <<<"$out"
out=$(run --dry-run --keep --proxy 'http://[fd00::1]:3128' 2>&1)
prof3=$(sed -n 's/^profile: *//p' <<<"$out")
check "http proxy prefs (ipv6, no brackets)" grep -q 'user_pref("network.proxy.ssl", "fd00::1");' "$prof3/user.js"

out=$(run --dry-run 2>&1)
tprof=$(sed -n 's/^profile: *//p' <<<"$out")
check "dry-run temp profile under runtime dir" test "${tprof#"$SFB_RUNTIME_DIR"/snowflake-ff.}" != "$tprof"
check "temp profile removed on exit" test ! -e "$tprof"

# --- launch with the stub ---------------------------------------------------------------------
logs_before=$(ls "$SFB_LOG_DIR" 2>/dev/null | wc -l)
err=$(STUB_MODE=ok STUB_ARGS=$T/args run 2>&1); rc=$?
check "launch exits with Firefox status 0" test "$rc" -eq 0
log=$(ls -t "$SFB_LOG_DIR"/snowflake-*.log | head -n 1)
check "a new log file was written" test "$(ls "$SFB_LOG_DIR" | wc -l)" -gt "$logs_before"
check "Firefox got --no-remote --new-instance" grep -q -- '--no-remote --new-instance --profile' "$T/args"
check "Firefox got the badge URL" grep -q 'https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1$' "$T/args"
check "Firefox got the notes tab, then the badge" grep -qE -- '--profile [^ ]+ file://[^ ]+/sfb-page/notes\.html https://embed-snowflake' "$T/args"
check "console: keep the computer awake" grep -q 'Keep the computer awake' <<<"$err"
check "crash reporter disabled for Firefox" grep -qx 'crashreporter_disable=1' "$T/args"
check "console: launch and cap reported" bash -c "grep -q 'starting Firefox' <<<\"\$1\" && grep -q 'cap: ratelimit=256k' <<<\"\$1\"" _ "$err"
check "log keeps Snowflake lines" grep -q 'Snowflake: Starting snowflake' "$log"
check "log has SDP redacted" grep -q 'console log: "\[SDP redacted\]"' "$log"
check "log has no IPv4" bash -c "! grep -qE '([0-9]{1,3}\.){3}[0-9]{1,3}' '$log'"
check "log has no IPv6" bash -c "! grep -q '2001:db8' '$log'"
check "terminal shows Snowflake lines" grep -q 'Starting snowflake' <<<"$err"
check "no temp profile left" test -z "$(ls "$SFB_RUNTIME_DIR")"

STUB_MODE=ok run --unsafe-logging >/dev/null 2>&1
log=$(ls -t "$SFB_LOG_DIR"/snowflake-*.log | head -n 1)
check "--unsafe-logging keeps raw IPs" grep -q '198.51.100.7' "$log"

STUB_MODE=fail run >/dev/null 2>&1; rc=$?
check "Firefox failure status is returned" test "$rc" -eq 3

err=$(STUB_MODE=inactive run 2>&1)
check "watchdog reports missing consent" grep -q "Currently not active" <<<"$err"
check "  ...and doesn't restart (it never started)" bash -c "! grep -q 'Restarting Firefox' <<<\"\$1\"" _ "$err"

# The page turns itself off at a reload (Tor's bug): Firefox is restarted
# with consent seeded again.
RS=$T/restart; mkdir -p "$RS"
err=$(STUB_MODE=reload STUB_COUNT=$RS/n1 STUB_SEEN=$RS/seen1 run 2>&1); rc=$?
check "restart: page turned itself off, Firefox started again" test "$(cat "$RS/n1")" = 2
check "  ...saying why" grep -q 'The Snowflake page reloaded and turned itself off' <<<"$err"
check "  ...consent seeded again, Firefox's own cookie DB schema left alone" test "$(cat "$RS/seen1")" = 'version=99 rows=1'
check "  ...then ends normally when Firefox is closed" test "$rc" -eq 0
check "  ...no temp profile left" test -z "$(ls "$SFB_RUNTIME_DIR")"
err=$(STUB_MODE=useroff STUB_COUNT=$RS/n2 run 2>&1)
check "restart: not when the user switched it off" bash -c "test \"\$(cat '$RS/n2')\" = 1 && ! grep -q 'Restarting Firefox' <<<\"\$1\"" _ "$err"
err=$(STUB_MODE=reload-again STUB_COUNT=$RS/n3 STUB_SEEN=$RS/seen3 run 2>&1)
check "restart: off again within 10 minutes, only a warning" bash -c "test \"\$(cat '$RS/n3')\" = 2 && grep -q 'less than 10 minutes after the last restart' <<<\"\$1\"" _ "$err"

# SIGTERM: Firefox is stopped and the temp profile removed.
# Run the script itself in the background (not the run() function, whose
# subshell would receive the signal instead of the script).
STUB_MODE=sleep STUB_PIDFILE=$T/stub.pid "$SCRIPT" --firefox --offline >/dev/null 2>&1 &
spid=$!
for _ in $(seq 50); do [[ -s $T/stub.pid ]] && break; sleep 0.1; done
kill -TERM "$spid"; wait "$spid" 2>/dev/null
check "stub Firefox was stopped on SIGTERM" bash -c "! kill -0 $(cat "$T/stub.pid" 2>/dev/null || echo 999999) 2>/dev/null"
check "temp profile removed on SIGTERM" test -z "$(ls "$SFB_RUNTIME_DIR")"

# Old logs are pruned.
old=$SFB_LOG_DIR/snowflake-19990101-000000-1.log
touch -d '30 days ago' "$old"
STUB_MODE=ok run --log-keep-days 7 >/dev/null 2>&1
check "logs older than --log-keep-days pruned" test ! -e "$old"

# --- NAT type meaning on the terminal -------------------------------------------------------
# shellcheck disable=SC2034  # read by log_pipeline in the sourced script
natlog() { local l="" x; for x in "$@"; do l+="2026-11-30 02:34:43.136489 UTC - [Child 1: Main Thread]: I/console log: \"$x\""$'\n'; done
    (source "$SCRIPT"; OPT_UNSAFE_LOGGING=0; log_pipeline "$T/nat.log" <<<"${l%$'\n'}" 2>&1 >/dev/null); }
out=$(natlog 'NAT type: unknown' 'Setting NAT type: restricted' 'NAT type: restricted' 'NAT type: restricted')
check "NAT unknown isn't explained" bash -c "! grep -q '^Snowflake: NAT type unknown' <<<\"\$1\"" _ "$out"
check "NAT restricted explained once" test "$(grep -c '^Snowflake: NAT type restricted: normal for home networks' <<<"$out")" -eq 1
check "  ...after the badge's own line" test "$(grep -n -m1 '^Snowflake: NAT type restricted' <<<"$out" | cut -d: -f1)" -eq 3
out=$(natlog 'Setting NAT type: restricted' 'Setting NAT type: unrestricted' 'NAT type: unrestricted' 'Setting NAT type: restricted')
check "NAT explained again on each change" test "$(grep -c '^Snowflake: NAT type ' <<<"$out")" -eq 3
check "NAT unrestricted explained" grep -q '^Snowflake: NAT type unrestricted: your Snowflake can help any user' <<<"$out"
check "NAT meanings not written to the log" bash -c "! grep -q '^Snowflake: NAT type' '$T/nat.log'"
check "NAT meanings identical in bash and PowerShell" bash -c "for t in restricted unrestricted; do m=\$(grep -o \"Snowflake: NAT type \$t: [^\\\"']*\" '$ROOT/lib/launch.sh'); test -n \"\$m\" && grep -qF \"'\$m'\" '$ROOT/lib/launch.ps1' || exit 1; done"

# --- redaction filter ----------------------------------------------------------------------------
red() { (source "$SCRIPT"; redact_stream <<<"$1"); }
check "redact IPv4" test "$(red 'from 10.1.2.3 ok')" = 'from <ip4> ok'
check "redact IPv6 compressed" test "$(red 'peer fe80::1ff:fe23:4567:890a%eth0')" = 'peer <ip6>%eth0'
check "redact IPv6 full" test "$(red '2001:0db8:0000:0000:0000:ff00:0042:8329')" = '<ip6>'
check "keep timestamps" test "$(red '12:04:44.127411 UTC')" = '12:04:44.127411 UTC'
check "keep C++ names" test "$(red 'ServiceManager::GetService')" = 'ServiceManager::GetService'
check "redact bare candidate line" test "$(red 'a=candidate:1 1 udp 1 192.0.2.5 9 typ host')" = '[SDP redacted]'
check "redact SDP console message, keep prefix" test "$(red 'X I/console log: "Snowflake: Received:\n\nv=0\r\no=- 1 2 IN IP4 203.0.113.9\r\n"')" = 'X I/console log: "[SDP redacted]"'
check "redact several IPs on one line" test "$(red '1.2.3.4 and 5.6.7.8')" = '<ip4> and <ip4>'

# --- release verification --------------------------------------------------------------------
G=$T/gpg; mkdir -m 700 "$G"
genkey() {
    gpg --homedir "$G" --batch --passphrase '' --quick-gen-key "$1 <$1@test.invalid>" ed25519 sign 1d 2>/dev/null
    gpg --homedir "$G" --batch --with-colons --list-keys "$1@test.invalid" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}'
}
FPR_A=$(genkey pinned); FPR_B=$(genkey other)
gpg --homedir "$G" --batch --armor --export "$FPR_A" >"$T/keyA.asc"
gpg --homedir "$G" --batch --armor --export "$FPR_B" >"$T/keyB.asc"

R=$T/release; mkdir -p "$R/src/firefox"
echo stub >"$R/src/firefox/firefox"
tar -cJf "$R/firefox-1.0.tar.xz" -C "$R/src" firefox
printf '%s  linux-x86_64/en-US/firefox-1.0.tar.xz\n%s  linux-x86_64/de/firefox-1.0.tar.xz\n' \
    "$(sha512sum "$R/firefox-1.0.tar.xz" | cut -d' ' -f1)" "$(printf '0%.0s' {1..128})" >"$R/SHA512SUMS"
sign() { gpg --homedir "$G" --batch --yes --pinentry-mode loopback --passphrase '' \
    --local-user "$1" --armor --detach-sign -o "$R/SHA512SUMS.asc" "$R/SHA512SUMS" 2>/dev/null; }
# The key file and pin have no environment hook; set them after sourcing.
# shellcheck disable=SC2034  # read by verify_release
verifies() { (source "$SCRIPT"; KEY_FILE=$1 KEY_FPR=$2; verify_release "$R" 1.0) >/dev/null 2>&1; }
rejected() { ! verifies "$@"; }

sign "$FPR_A"
check "valid signature + hash verifies" verifies "$T/keyA.asc" "$FPR_A"
check "aarch64 needs its own SHA512SUMS entry" bash -c "! (export SFB_UNAME_M=aarch64 SFB_LONG_BIT=64; source '$SCRIPT'; KEY_FILE='$T/keyA.asc' KEY_FPR='$FPR_A'; verify_release '$R' 1.0) >/dev/null 2>&1"
check "reject key file not matching the pin" rejected "$T/keyB.asc" "$FPR_A"
sign "$FPR_B"
check "reject signature by an unpinned key" rejected "$T/keyA.asc" "$FPR_A"
sign "$FPR_A"
cp "$R/firefox-1.0.tar.xz" "$T/good.tar.xz"
printf 'x' >>"$R/firefox-1.0.tar.xz"
check "reject tampered tarball" rejected "$T/keyA.asc" "$FPR_A"
cp "$T/good.tar.xz" "$R/firefox-1.0.tar.xz"
# Mozilla's current KEY merged into the bundled key (signing-subkey rotation)
subfpr() { gpg --homedir "$G" --batch --with-colons --list-keys "$1" 2>/dev/null | awk -F: '$1=="sub"{s=1; next} $1=="fpr" && s {print $10; s=0}' | sed -n "${2}p"; }
addsub() { gpg --homedir "$G" --batch --pinentry-mode loopback --passphrase '' --quick-add-key "$1" ed25519 sign 1d 2>/dev/null; }
FPR_R=$(genkey rot); addsub "$FPR_R"
gpg --homedir "$G" --batch --armor --export "$FPR_R" >"$T/rot-old.asc"
addsub "$FPR_R"
gpg --homedir "$G" --batch --armor --export "$FPR_R" >"$T/rot-new.asc"
SUB1=$(subfpr "$FPR_R" 1) SUB2=$(subfpr "$FPR_R" 2)
# vkey BUNDLED KEY|"" - verifies $R with the bundled key file and, if given, a fetched KEY.
vkey() { rm -f "$R/KEY"; [[ -z $2 ]] || cp "$2" "$R/KEY"; verifies "$1" "$FPR_R"; local rc=$?; rm -f "$R/KEY"; return $rc; }
nvkey() { ! vkey "$@"; }
sign "$SUB2!"; cp "$R/SHA512SUMS.asc" "$T/sig-sub2.asc"
check "key: new subkey rejected with the bundled key alone" nvkey "$T/rot-old.asc" ""
check "key: new subkey accepted once KEY is merged" vkey "$T/rot-old.asc" "$T/rot-new.asc"
printf 'not a key\n' >"$T/junk.asc"
check "key: unusable KEY ignored, new subkey still rejected" nvkey "$T/rot-old.asc" "$T/junk.asc"
check "key: KEY without the pinned key ignored" nvkey "$T/rot-old.asc" "$T/keyB.asc"
cat "$T/rot-new.asc" "$T/keyB.asc" >"$T/rot-plus-b.asc"
check "key: KEY with an extra key: the pinned one is still merged" vkey "$T/rot-old.asc" "$T/rot-plus-b.asc"
sign "$FPR_B"
check "key: ...and the extra key's signature is rejected" nvkey "$T/rot-old.asc" "$T/rot-plus-b.asc"
sign "$SUB1!"
check "key: unusable KEY falls back to the bundled key" vkey "$T/rot-old.asc" "$T/junk.asc"
# A subkey of another key spliced onto the pinned key: its binding signature
# isn't the pinned key's, so gpg must drop it.
FPR_C=$(genkey foreign); addsub "$FPR_C"
gpg --homedir "$G" --batch --export "$FPR_C" >"$T/c.gpg"
off=$(gpg --list-packets "$T/c.gpg" 2>/dev/null | awk '/^# off=.* tag=14 /{sub(/^# off=/, ""); print $1; exit}')
{ gpg --homedir "$G" --batch --export "$FPR_R"; tail -c +$((off + 1)) "$T/c.gpg"; } >"$T/spliced.gpg"
sign "$(subfpr "$FPR_C" 1)!"
check "key: foreign subkey spliced into KEY rejected" nvkey "$T/rot-old.asc" "$T/spliced.gpg"
# A revocation in the bundled key survives a KEY that lacks it.
printf 'key 2\nrevkey\ny\n0\n\ny\nsave\n' | gpg --homedir "$G" --batch --yes --command-fd 0 \
    --pinentry-mode loopback --passphrase '' --edit-key "$FPR_R" >/dev/null 2>&1
gpg --homedir "$G" --batch --armor --export "$FPR_R" >"$T/rot-revoked.asc"
cp "$T/sig-sub2.asc" "$R/SHA512SUMS.asc"
check "key: (control) old signature by the subkey verifies" vkey "$T/rot-new.asc" ""
check "key: bundled revocation not undone by a KEY without it" nvkey "$T/rot-revoked.asc" "$T/rot-new.asc"
cat "$T/keyA.asc" "$T/keyB.asc" >"$T/two.asc"
sign "$FPR_A"
check "key: bundled file with a second key rejected" rejected "$T/two.asc" "$FPR_A"

# plat_install_firefox fetches KEY, and installs without it.
R2=$T/release2; mkdir -p "$R2/src/firefox"
printf '#!/bin/sh\n' >"$R2/src/firefox/firefox"; chmod 755 "$R2/src/firefox/firefox"
tar -cJf "$R2/firefox-1.0.tar.xz" -C "$R2/src" firefox
printf '%s  linux-x86_64/en-US/firefox-1.0.tar.xz\n' "$(sha512sum "$R2/firefox-1.0.tar.xz" | cut -d' ' -f1)" >"$R2/SHA512SUMS"
# stub_fetch: serves "$R2/<last URL component>" in place of curl.
stub_fetch() {
    local o="" u=""
    while (($#)); do case $1 in -o) o=$2; shift ;; --max-time) shift ;; *) u=$1 ;; esac; shift; done
    [[ -e $R2/${u##*/} ]] || return 22
    cp "$R2/${u##*/}" "$o"
}
# install CACHE SIGNER [KEY] - runs plat_install_firefox 1.0 against $R2 with stub_fetch.
install() {
    gpg --homedir "$G" --batch --yes --pinentry-mode loopback --passphrase '' \
        --local-user "$2" --armor --detach-sign -o "$R2/SHA512SUMS.asc" "$R2/SHA512SUMS" 2>/dev/null
    rm -f "$R2/KEY"; [[ -z ${3:-} ]] || cp "$3" "$R2/KEY"
    SFB_CACHE_DIR=$1 SFB_UNAME_M=x86_64 SFB_LONG_BIT=64 \
        bash -c 'source "$1"; eval "$2"; KEY_FILE=$3 KEY_FPR=$4; fetch() { stub_fetch "$@"; }; plat_install_firefox 1.0' \
        _ "$SCRIPT" "$(declare -f stub_fetch; declare -p R2)" "$T/rot-old.asc" "$FPR_R" >/dev/null 2>&1
}
gpg --homedir "$G" --batch --yes --pinentry-mode loopback --passphrase '' --quick-add-key "$FPR_R" ed25519 sign 1d 2>/dev/null
SUB3=$(subfpr "$FPR_R" 3)
gpg --homedir "$G" --batch --armor --export "$FPR_R" >"$T/rot-3.asc"
install "$T/ic1" "$SUB1!"
check "install: works when KEY can't be downloaded" test -x "$T/ic1/firefox/1.0/firefox/firefox"
install "$T/ic2" "$SUB3!" "$T/rot-3.asc"
check "install: new signing subkey accepted via the release's KEY" test -x "$T/ic2/firefox/1.0/firefox/firefox"
install "$T/ic3" "$SUB3!"
check "install: new signing subkey refused without KEY" test ! -e "$T/ic3/firefox/1.0"
check "  ...and the download discarded" test -z "$(ls -A "$T/ic3/firefox" 2>/dev/null)"
sign "$FPR_A"

# The bundled Mozilla key: exactly the pinned key, and how long its signing subkey lasts.
PIN=$(bash -c "source '$SCRIPT'; printf '%s' \"\$KEY_FPR\"")
check "signing pin can't be changed from the environment" test "$(SFB_KEY_FPR=$FPR_A SFB_KEY_FILE=$T/keyA.asc bash -c "source '$SCRIPT'; printf '%s|%s' \"\$KEY_FPR\" \"\$KEY_FILE\"")" = "$PIN|$ROOT/keys/mozilla-release-KEY.asc"
check "  ...so a key file from the environment isn't trusted" bash -c "! (export SFB_KEY_FILE='$T/keyA.asc' SFB_KEY_FPR='$FPR_A'; source '$SCRIPT'; verify_release '$R' 1.0) >/dev/null 2>&1"
check "macOS Team ID can't be changed from the environment" test "$(SFB_OS=Darwin SFB_MAC_TEAM_ID=EVIL bash -c "source '$SCRIPT'; printf '%s' \"\$MAC_TEAM_ID\"")" = 43AQ936H96
GM=$T/gpg-moz; mkdir -m 700 "$GM"
gpg --homedir "$GM" --batch --quiet --import "$ROOT/keys/mozilla-release-KEY.asc" 2>/dev/null
check "keys/: holds exactly the pinned key" test "$(gpg --homedir "$GM" --batch --with-colons --list-keys 2>/dev/null | awk -F: '$1=="pub"{p=1; next} $1=="fpr" && p {print $10; p=0}')" = "$PIN"
# Newest usable signing subkey's expiry (0 = never). A warning, not a failure:
# the launcher also merges the release's own KEY (platform/linux.sh).
exp=$(gpg --homedir "$GM" --batch --with-colons --list-keys 2>/dev/null \
    | awk -F: '$1=="sub" && $2!~/[erd]/ && $12~/s/ {e = ($7 == "" ? 0 : $7); if (e == 0) {n=1} else if (e > m) m=e} END {print (n ? 0 : m+0)}')
if [[ $exp == 0 ]] && ! gpg --homedir "$GM" --batch --with-colons --list-keys 2>/dev/null | awk -F: '$1=="sub" && $2!~/[erd]/ && $12~/s/' | grep -q .; then
    msg="keys/mozilla-release-KEY.asc has no usable signing subkey; refresh it (doc/FINDINGS.md, Release tarball signing)"
elif [[ $exp != 0 ]] && ((exp < $(date +%s) + 180 * 86400)); then
    msg="keys/mozilla-release-KEY.asc: signing subkey expires $(date -u -d "@$exp" +%F 2>/dev/null || date -u -r "$exp" +%F); refresh it (doc/FINDINGS.md, Release tarball signing)"
else
    msg=""
    printf 'note keys/: signing subkey expires %s\n' "$( ((exp == 0)) && echo never || date -u -d "@$exp" +%F 2>/dev/null || date -u -r "$exp" +%F)"
fi
if [[ -n $msg ]]; then
    printf 'WARN %s\n' "$msg"
    [[ -z ${GITHUB_ACTIONS:-} ]] || printf '::warning::%s\n' "$msg"
fi
gpgconf --homedir "$GM" --kill all 2>/dev/null
sed -i 's/^\([0-9a-f]\)/f/' "$R/SHA512SUMS"
check "reject SHA512SUMS changed after signing" rejected "$T/keyA.asc" "$FPR_A"
gpgconf --homedir "$G" --kill all 2>/dev/null

# --- info page (--firefox --info-page) ----------------------------------------------------
out=$(run --dry-run --keep --info-page 2>&1)
iprof=$(sed -n 's/^profile: *//p' <<<"$out")
check "info page URL is a file:// URL to sfb-page/index.html" grep -qx "url: *file://$iprof/sfb-page/index.html" <<<"$out"
check "info page written" test -f "$iprof/sfb-page/index.html"
check "info page frames the badge with escaped URL" grep -q 'src="https://embed-snowflake.torproject.org/?ratelimit=256k&amp;silent=0&amp;debug=1"' "$iprof/sfb-page/index.html"
check "info page is the local variant" grep -q 'Your Snowflake is running' "$iprof/sfb-page/index.html"
check "info page has no site wording" bash -c "! grep -q 'Help people get around censorship' '$iprof/sfb-page/index.html'"
check "info page has no template markers" bash -c "! grep -qE '@@|<!--(BEGIN|END)' '$iprof/sfb-page/index.html'"
check "info page profile uses cookieBehavior 4" grep -q 'user_pref("network.cookie.cookieBehavior", 4);' "$iprof/user.js"
check "badge profile keeps cookieBehavior 5 only" test "$(grep -c 'cookieBehavior' "$prof/user.js")" -eq 1
fu() { (source "$SCRIPT"; file_url "$1"); }
check "file_url encodes spaces and non-ASCII" test "$(fu '/a b/Application Support/é')" = 'file:///a%20b/Application%20Support/%C3%A9'

# --- static site (--generate-site) -----------------------------------------------------------
SITE=$T/site
out=$("$SCRIPT" --generate-site "$SITE" 2>&1); rc=$?
check "generate-site succeeds" test "$rc" -eq 0
check "site index.html written" test -f "$SITE/index.html"
check "site page matches golden file" cmp -s "$ROOT/tests/golden/site-default.html" "$SITE/index.html"
check "site page is world-readable" test "$(stat -c %a "$SITE/index.html")" = 644
check "site page: Snowflake frame sandboxed to exactly the flags it needs" grep -q 'sandbox="allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox allow-modals"></iframe>' "$SITE/index.html"
check "  ...never allowed to navigate the page away" bash -c "! grep -q 'allow-top-navigation' '$SITE/index.html'"
check "site page has CSP limited to the badge" grep -q "frame-src https://embed-snowflake.torproject.org;" "$SITE/index.html"
check "site page has no scripts" bash -c "! grep -qi '<script' '$SITE/index.html'"
check "site page has no local wording" bash -c "! grep -q 'Logs for this run' '$SITE/index.html'"
"$SCRIPT" --generate-site "$SITE" >/dev/null 2>&1; rc=$?
check "regenerating an identical page is fine" test "$rc" -eq 0
out=$("$SCRIPT" --generate-site "$SITE" --ratelimit 128k --no-debug 2>&1); rc=$?
check "refuse to overwrite a different page" test "$rc" -ne 0
check "  ...and say how" grep -q -- '--force' <<<"$out"
"$SCRIPT" --generate-site "$SITE" --ratelimit 128k --no-debug --force >/dev/null 2>&1
check "--force overwrites with new settings" grep -q 'ratelimit=128k&amp;silent=0&amp;debug=0' "$SITE/index.html"
check "cap text follows ratelimit" grep -q 'at most 128 KiB/s (about 1.0 Mbit/s)' "$SITE/index.html"
check "no stray temp files in site dir" test "$(ls -A "$SITE")" = index.html
check "site page: switch on each visit, because of Tor's bug" grep -q "Switch it on each visit:</strong> click the <em>Enabled</em> switch. A bug in Tor's Snowflake page" "$SITE/index.html"
check "site page: daily refresh says it turns Snowflake off" grep -q 'Because of the same bug, this turns your Snowflake off' "$SITE/index.html"
check "site page: Bandwidth is the last section" test "$(grep -o '<h2>[^<]*' "$SITE/index.html" | tail -1)" = '<h2>Bandwidth'
check "site page: a rule before every section" test "$(grep -c '^<hr>$' "$SITE/index.html")" = "$(grep -c '<h2[ >]' "$SITE/index.html")"
check "site page: Other ways section links the project and its quick start" bash -c "grep -qF 'This page comes from <a href=\"https://github.com/jas0ndiamond/snowflake-onramp\"' '$SITE/index.html' && grep -qF 'href=\"https://github.com/jas0ndiamond/snowflake-onramp/blob/main/QUICKSTART.md\"' '$SITE/index.html'"
check "  ...and no clone command" bash -c "! grep -q 'git clone' '$SITE/index.html'"
check "site page: no separate-Firefox notes or restart wording" bash -c "! grep -qE 'This is a separate Firefox|restarts Firefox|Ctrl\\+C' '$SITE/index.html'"
check "info page: says Firefox is restarted after the daily reload" grep -q 'snowflake-onramp notices and restarts Firefox' "$iprof/sfb-page/index.html"
check "info page: Other ways section, with addresses as text, not links" bash -c "grep -q 'Other ways to run snowflake-onramp' '$iprof/sfb-page/index.html' && ! grep -q 'href=\"http' '$iprof/sfb-page/index.html'"
check "info page: no QR marker or link" bash -c "! grep -qE 'qr-link|qr\\.png' '$iprof/sfb-page/index.html'"
check "info page: separate-Firefox note, no each-visit wording" bash -c "grep -q 'This is a separate Firefox' '$iprof/sfb-page/index.html' && ! grep -q 'Switch it on each visit' '$iprof/sfb-page/index.html'"
# The same warning, first on every page: the site, the info page and the notes tab.
warning() { grep -m1 '<p' "$1"; }
check "site page opens with the network-consent warning" bash -c "warning() { grep -m1 '<p' \"\$1\"; }; warning '$SITE/index.html' | grep -q 'class=\"warning\">Only run Snowflake on a network whose owner agrees'"
check "info page opens with the same warning" test "$(warning "$iprof/sfb-page/index.html")" = "$(warning "$SITE/index.html")"

# --- operating-notes tab ---------------------------------------------------------------------
# shellcheck disable=SC2034  # read by render_notes in the sourced script
notes() { (source "$SCRIPT"; OPT_MODE=$1; OPT_RATELIMIT=$2; OPT_ALLOW_UNCAPPED=1; FIREFOX_VERSION=160.0; LOG_DIR=/logs; render_notes "$3"); }
notes firefox 256k "$T/notes-default.html"
check "notes page matches golden file" cmp -s "$ROOT/tests/golden/notes-default.html" "$T/notes-default.html"
notes extension 256k "$T/notes-ext.html"
check "extension notes match golden file" cmp -s "$ROOT/tests/golden/notes-extension.html" "$T/notes-ext.html"
notes firefox off "$T/notes-off.html"
check "uncapped notes say so" grep -q 'No cap</strong> (<code>--ratelimit off</code>)' "$T/notes-off.html"
check "uncapped notes have no ceilings table" bash -c "! grep -q '<table>' '$T/notes-off.html'"
notes firefox 10k "$T/notes-10k.html"
check "notes ceilings follow the cap" grep -q '<td>0.9 GB</td>' "$T/notes-10k.html"
check "no template markers in any notes variant" bash -c "! grep -qE '@@|<!--(BEGIN|END)' '$T'/notes-*.html"
# Addresses may appear as text; nothing may load or link (the policy blocks
# every site but the badge, so a link would open a "blocked" page).
check "notes page has no scripts, remote content or links (the favicon is inline data)" bash -c "! sed 's|<link rel=\"icon\" type=\"image/png\" href=\"data:image/png;base64,[A-Za-z0-9+/=]*\">||' '$T'/notes-*.html | grep -qiE '<script|<link|src=|href=|url\\('"
check "notes page opens with the same warning as the site" test "$(warning "$T/notes-default.html")" = "$(warning "$SITE/index.html")"
check "notes page: Bandwidth is the last section" test "$(grep -o '<h2>[^<]*' "$T/notes-default.html" | tail -1)" = '<h2>Bandwidth'
check "notes page: a rule before every section" test "$(grep -c '^<hr>$' "$T/notes-default.html")" = "$(grep -c '<h2[ >]' "$T/notes-default.html")"
check "NAT explanations identical on the notes tab and the site page" test "$(grep '<li><strong>\(unknown\|restricted\|unrestricted\):' "$T/notes-default.html")" = "$(grep '<li><strong>\(unknown\|restricted\|unrestricted\):' "$SITE/index.html")"
# Same general information on every page (site, info page, notes tab),
# in the same order, worded for each mode.
PARITY=("$SITE/index.html" "$iprof/sfb-page/index.html" "$T/notes-default.html" "$T/notes-ext.html")
# on_every_page TEXT - every page in PARITY contains TEXT.
on_every_page() { local f; for f in "${PARITY[@]}"; do grep -qF -- "$1" "$f" || { echo "     missing in $f"; return 1; }; done; }
# same_on_every_page COMMAND... - COMMAND FILE prints the same on every page.
same_on_every_page() { local f x o="" first=1; for f in "${PARITY[@]}"; do x=$("$@" "$f"); ((first)) || [[ $x == "$o" ]] || { echo "     differs in $f"; return 1; }; o=$x first=0; done; }
headings() { grep -o '<h2[^>]*>[^<]*' "$1" | sed 's/<h2[^>]*>//'; }
shared_text() { grep -E '^<p>Snowflake is a Tor Project tool|<strong>(What it shares|Your IP address|unknown|restricted|unrestricted):' "$1"; }
for item in 'class="warning"' '<h2>What is Snowflake?</h2>' '<strong>What it shares:</strong>' '<strong>Your IP address:</strong>' \
    'Read more' 'Thank you for sharing your bandwidth' '<h2>Keep it running</h2>' '<strong>Keep the computer awake.</strong>' \
    "closing a laptop's lid" 'set the computer not to sleep' '<strong>Stopping it' 'Other ways to run snowflake-onramp</h2>' '<h2>Run Snowflake directly</h2>' 'User traffic is not accessible to anyone running Snowflake' 'a wrapper to easily run Snowflake; however, Snowflake can be run directly.' 'bookmarks, saved passwords' \
    'supports running Snowflake in the following ways' 'container guide' '<h2>NAT type</h2>' "You don't need to do anything about it" '<h2>Good to know</h2>' \
    '<h2>Bandwidth</h2>' 'One person at a time' 'Hours can pass with nobody connected'; do
    check "every page has: $item" on_every_page "$item"
done
check "every page has its sections in the same order" same_on_every_page headings
# Pages in the launcher's Firefox show web addresses as text (it opens only
# Snowflake); each one carries a tooltip saying to copy it into another browser.
check "launcher pages: every web address has the copy-it tooltip" bash -c "for f; do test \$(grep -c 'class=\"addr\"' \"\$f\") -ge 5 || exit 1; done" _ "$iprof/sfb-page/index.html" "$T/notes-default.html" "$T/notes-ext.html"
check "  ...and no address without it" bash -c "! grep -hoE '<code[^>]*>https?://[^<]*</code>' \"\$@\" | grep -qv 'class=\"addr\"'" _ "$iprof/sfb-page/index.html" "$T/notes-default.html" "$T/notes-ext.html"
check "every way in Other ways has a description and two sub-bullets" bash -c "for f; do test \$(sed -n '/id=\"other-ways\"/,/<hr>/p' \"\$f\" | grep -c '^      <li>') -eq 6 || exit 1; done" _ "$SITE/index.html" "$iprof/sfb-page/index.html" "$T/notes-default.html"
favicon_uri() { grep -o 'rel="icon" type="image/png" href="data:image/png;base64,[A-Za-z0-9+/=]*"' "$1" | sed 's/.*base64,//; s/"$//'; }
check "every page has the favicon, the same one" same_on_every_page favicon_uri
check "  ...and it is page/favicon.png" test "$(favicon_uri "$SITE/index.html")" = "$(base64 -w0 "$ROOT/page/favicon.png")"
check "  ...which is a 32x32 PNG" bash -c "file '$ROOT/page/favicon.png' | grep -q 'PNG image data, 32 x 32'"
check "every page's CSP allows only data: images (for the favicon)" on_every_page "content=\"default-src 'none'; img-src data:; "
check "site page: note under the switch says it turns itself off at reloads" grep -q '<p class="switch-note">Click <strong>Enabled</strong>. It switches itself off whenever this page reloads' "$SITE/index.html"
check "site page: metered-connection advice for visitors" grep -q "On a metered connection or a data plan, don't switch it on" "$SITE/index.html"
check "info page: note under the switch says it turns on by itself" grep -q "This switch turns on by itself; there's nothing to click" "$iprof/sfb-page/index.html"
check "site page: switch comes before the thank-you and Read more" bash -c "awk '/class=\"badge\"/{b=NR} /class=\"thanks\"/{t=NR} /Read more/{r=NR} END{exit !(b && b<t && t<r)}' '$SITE/index.html'"
check "notes: log folder in code, redacted variant" grep -q 'kept for 7 days in <code>/logs</code>' "$T/notes-default.html"
# shellcheck disable=SC2034  # read by render_notes in the sourced script
check "notes: --unsafe-logging variant says the log isn't redacted" bash -c "(source '$SCRIPT'; OPT_MODE=firefox OPT_RATELIMIT=256k OPT_UNSAFE_LOGGING=1 FIREFOX_VERSION=160.0 LOG_DIR=/logs; render_notes '$T/notes-unsafe.html') && grep -q 'is <strong>not</strong> redacted' '$T/notes-unsafe.html' && ! grep -q 'kept for' '$T/notes-unsafe.html' && ! grep -q '@@' '$T/notes-unsafe.html'"
check "extension notes: no unqualified claim it comes back after a daily refresh" bash -c "! grep -q 'starts by itself and comes back on after the daily refresh' '$T/notes-ext.html' && grep -q 'With Tor.s page, it also comes back on' '$T/notes-ext.html'"
check "shared text identical on every page (summary, shares, NAT)" same_on_every_page shared_text
flow_block() { sed -n '/<ol class="flow"/,/flow-caption/p' "$1"; }
check "every page ends What is Snowflake? with the same connection flow" bash -c "for f; do sed -n '/<h2>What is Snowflake/,/<h2>Keep it running/p' \"\$f\" | grep -q 'class=\"flow\"' || exit 1; done" _ "${PARITY[@]}"
check "  ...identical" same_on_every_page flow_block
two_way_arrows() { grep -qF 'content: "\2194";' "$1" && grep -qF 'content: "\2195";' "$1" && ! grep -qF -e 'content: "\2192";' -e 'content: "\2193";' "$1" && grep -q 'Traffic flows both ways' "$1"; }
check "  ...with two-way arrows, as traffic flows both ways" two_way_arrows "$SITE/index.html"
check "  ...five steps, in order" bash -c "test \"\$(grep -o '<li[^>]*><strong>[^<]*' '$SITE/index.html' | sed -n '/Censored person/,/Website/p' | sed 's/.*<strong>//' | tr '\n' '|')\" = 'Censored person|Your Snowflake|Tor'\\''s Snowflake bridge|Tor network|Website|'"
check "notes tab: heading and thank-you intro" bash -c "for f; do grep -q '<h1>snowflake-onramp - a quick way to launch an instance of Tor Snowflake</h1>' \"\$f\" && grep -q '<p class=\"lede\">Thank you for running this project.<br>\$' \"\$f\" && grep -q '^This tab is only notes' \"\$f\" || exit 1; done" _ "$T/notes-default.html" "$T/notes-ext.html"
check "notes page: Firefox is restarted after the daily reload" grep -q 'snowflake-onramp notices and restarts Firefox' "$T/notes-default.html"
check "notes page explains all three NAT types" bash -c "for t in unknown restricted unrestricted; do grep -q \"<li><strong>\$t:</strong>\" '$T/notes-default.html' || exit 1; done"
check "extension notes: NAT recheck without the daily refresh" bash -c "grep -q 'checked each time Snowflake starts, every' '$T/notes-ext.html' && ! grep -q 'including the daily refresh' '$T/notes-ext.html'"
check "notes page says it's a separate Firefox" bash -c "grep -q 'This is a separate Firefox' '$T/notes-default.html' && grep -q 'This is a separate Firefox' '$T/notes-ext.html'"
check "Windows wrapper clears PSModulePath for Windows PowerShell" grep -q 'set "PSModulePath="' "$ROOT/start-windows.cmd"
check "Windows wrapper refuses to run from inside a zip" grep -q 'if not exist "%~dp0lib\\common.ps1" goto notextracted' "$ROOT/start-windows.cmd"
check "Windows wrapper runs bin\\snowflake.ps1, passing options on" grep -qF -- '-File "%~dp0bin\snowflake.ps1" %*' "$ROOT/start-windows.cmd"
check "Windows wrapper: no options runs --firefox" grep -qF -- '-File "%~dp0bin\snowflake.ps1" --firefox' "$ROOT/start-windows.cmd"
check "Windows wrapper keeps CRLF line endings (cmd.exe labels)" bash -c "test \"\$(grep -c \$'\\r\$' '$ROOT/start-windows.cmd')\" = \"\$(wc -l <'$ROOT/start-windows.cmd')\""
# shellcheck disable=SC2016  # literal text in the wrappers
check "macOS wrapper runs bin/snowflake.sh" grep -qF './bin/snowflake.sh "$@"' "$ROOT/start-macos.command"
# macOS wrapper: run with a stub bin/snowflake.sh (it pauses; stdin is closed).
MW=$T/macwrap; mkdir -p "$MW/bin"; cp "$ROOT/start-macos.command" "$MW/"
printf '#!/bin/sh\necho "stub ran: $*"\n' >"$MW/bin/snowflake.sh"; chmod +x "$MW/bin/snowflake.sh" "$MW/start-macos.command"
check "macOS wrapper: no options runs --firefox" bash -c "'$MW/start-macos.command' </dev/null 2>/dev/null | grep -qx 'stub ran: --firefox'"
check "macOS wrapper: options passed on unchanged" bash -c "'$MW/start-macos.command' --ratelimit 128k </dev/null 2>/dev/null | grep -qx 'stub ran: --ratelimit 128k'"
# shellcheck disable=SC2016  # literal text in the wrappers
check "Linux wrapper runs bin/snowflake.sh" grep -qF '"$here/bin/snowflake.sh" "$@"' "$ROOT/start-linux.sh"
# The Linux wrapper's closing pause: only in a window opened to run it, not
# when typed in a shell. script(1) gives it a terminal; a stub stands in for
# bin/snowflake.sh. "bash -c '...; exit'" keeps bash as the parent.
if command -v script >/dev/null 2>&1; then
    WR=$T/wrapper; mkdir -p "$WR/bin"; cp "$ROOT/start-linux.sh" "$WR/"
    printf '#!/bin/sh\necho "stub ran: $*"\nexit 3\n' >"$WR/bin/snowflake.sh"; chmod +x "$WR/bin/snowflake.sh"
    wrap() { printf '\n' | script -qec "$1" /dev/null 2>&1; }
    out=$(wrap "bash -c '\"$WR/start-linux.sh\"; exit \$?'")
    check "Linux wrapper: no options runs --firefox" grep -q 'stub ran: --firefox' <<<"$out"
    out=$(wrap "bash -c '\"$WR/start-linux.sh\" --help; exit \$?'"); rc=$?
    check "Linux wrapper typed in a shell: no pause" bash -c "grep -q 'stub ran: --help' <<<\"\$1\" && ! grep -q 'Press Enter' <<<\"\$1\"" _ "$out"
    check "  ...options passed on unchanged (no --firefox added)" bash -c "! grep -q -- '--firefox' <<<\"\$1\"" _ "$out"
    check "  ...exit status passed on" test "$rc" -eq 3
    out=$(wrap "\"$WR/start-linux.sh\" --help"); rc=$?
    check "Linux wrapper in a window opened for it: pauses" grep -q 'Press Enter to close this window' <<<"$out"
    check "  ...exit status passed on" test "$rc" -eq 3
    out=$(wrap "bash -c 'SFB_IN_TERMINAL=1 \"$WR/start-linux.sh\"; exit \$?'")
    check "Linux wrapper reopened in a terminal: pauses" grep -q 'Press Enter to close this window' <<<"$out"
else
    printf 'skip Linux wrapper pause checks (script not installed)\n'
fi
MISS=$T/missing-part; mkdir -p "$MISS"; cp -R "$ROOT/bin" "$ROOT/lib" "$ROOT/platform" "$MISS/"; rm "$MISS/lib/cache.sh"
out=$("$MISS/bin/snowflake.sh" --help 2>&1); rc=$?
check "a missing lib file is named, not a bash error" bash -c "test $rc -eq 1 && grep -qx 'Snowflake: ERROR: lib/cache.sh is missing. Download the whole Snowflake folder again.' <<<\"\$1\"" _ "$out"
# Without it, a desktop Firefox's launcher process exits at once and the run
# ends itself (doc/FINDINGS.md, Windows); only a desktop session shows it.
check "Windows starts Firefox with --wait-for-browser" grep -q "@('--wait-for-browser', '--no-remote'" "$ROOT/platform/windows.ps1"
check "only start-* scripts at the top level" test -z "$(cd "$ROOT" && find . -maxdepth 1 -type f \( -name '*.sh' -o -name '*.ps1' -o -name '*.cmd' -o -name '*.command' -o -perm -u+x \) ! -name 'start-*' -print)"

# --- extension (--extension) -----------------------------------------------------------------
XD=$SFB_CACHE_DIR/xpi; mkdir -p "$XD"
printf 'fake xpi' >"$XD/snowflake-0.10.2.xpi"
sha256sum "$XD/snowflake-0.10.2.xpi" | cut -d' ' -f1 >"$XD/snowflake-0.10.2.xpi.sha256"
out=$("$SCRIPT" --extension --offline --dry-run --keep 2>&1); rc=$?
check "extension dry-run succeeds" test "$rc" -eq 0
eprof=$(sed -n 's/^profile: *//p' <<<"$out")
G_ID='{b11bea1f-a888-4332-8d8a-cec2be7d24b9}'
check "XPI installed into the profile" cmp -s "$XD/snowflake-0.10.2.xpi" "$eprof/extensions/$G_ID.xpi"
check "extension consent pre-seeded" test "$(cat "$eprof/browser-extension-data/$G_ID/storage.js")" = '{"snowflake-consented":true,"snowflake-enabled":true}'
check "profile add-ons enabled" grep -q 'extensions.autoDisableScopes", 0' "$eprof/user.js"
check "JSON extension storage" grep -q 'ExtensionStorageIDB.enabled", false' "$eprof/user.js"
check "extension mode opens no page URL" grep -qx 'url: *' <<<"$out"
check "extension mode opens the notes page" grep -qx "notes: *file://$eprof/sfb-page/notes.html" <<<"$out"
check "extension notes say there is no cap" grep -q 'extension has no bandwidth limit' "$eprof/sfb-page/notes.html"
check "extension notes have no daily-refresh note" bash -c "! grep -q 'Daily refresh' '$eprof/sfb-page/notes.html'"
check "no badge cookie in extension mode" test ! -e "$eprof/cookies.sqlite"
out=$("$SCRIPT" --extension --offline --dry-run --ratelimit 128k 2>&1)
check "page flags warned as unsupported by the extension" grep -q 'not supported by the extension' <<<"$out"
printf 'tampered' >>"$XD/snowflake-0.10.2.xpi"
out=$("$SCRIPT" --extension --offline --dry-run 2>&1); rc=$?
check "reject a cached XPI that fails its hash" test "$rc" -ne 0
check "  ...and say why" grep -q 'does not match its recorded hash' <<<"$out"

# --- default browser mode ----------------------------------------------------------------------
FB=$T/fakebin; mkdir -p "$FB" "$T/xdg" "$T/xdgh"
for b in firefox google-chrome; do
    printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" %s "$*" >>"%s"\n' "$b" "$T/opened" >"$FB/$b"
    chmod +x "$FB/$b"
done
mkxs() { printf '#!/usr/bin/env bash\necho %s\n' "$1" >"$FB/xdg-settings"; chmod +x "$FB/xdg-settings"; }
bmode() { PATH="$FB:$PATH" XDG_DATA_DIRS=$T/xdg XDG_DATA_HOME=$T/xdgh "$SCRIPT" "$@"; }
waitopen() { for _ in $(seq 50); do [[ -s $T/opened ]] && return 0; sleep 0.1; done; return 1; }

mkxs google-chrome.desktop
out=$(bmode --list-browsers 2>&1)
check "list shows Firefox and Chrome" bash -c "grep -q 'firefox  *Firefox' <<<\"\$1\" && grep -q 'chrome  *Google Chrome' <<<\"\$1\"" _ "$out"
check "list marks the default" grep -q 'Google Chrome  (default)' <<<"$out"

rm -f "$T/opened"; out=$(bmode 2>&1); rc=$?
check "default browser mode succeeds" test "$rc" -eq 0
waitopen
check "opens the default browser (Chrome) with the badge URL" grep -qx 'google-chrome https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1' "$T/opened"
check "tells the user to click Enabled" grep -q 'Click the "Enabled" switch' <<<"$out"
check "explains the daily reload" grep -q 'reloads itself every 24 hours' <<<"$out"
check "  ...and that it turns Snowflake off, pointing to --firefox" bash -c "grep -q 'that turns it off' <<<\"\$1\" && grep -q 'use --firefox' <<<\"\$1\"" _ "$out"

rm -f "$T/opened"; bmode --browser firefox --ratelimit 64k --no-debug >/dev/null 2>&1; waitopen
check "--browser picks Firefox and passes settings" grep -qx 'firefox https://embed-snowflake.torproject.org/?ratelimit=64k&silent=0&debug=0' "$T/opened"

mkxs torbrowser.desktop
rm -f "$T/opened"; out=$(bmode 2>&1); waitopen
check "Tor Browser default falls back to Firefox" grep -q '^firefox ' "$T/opened"
check "  ...and says why" grep -q "Tor Browser, isn't used for Snowflake" <<<"$out"

# Microsoft Edge is never used (project decision): not offered, not opened as the default.
printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" microsoft-edge "$*" >>"%s"\n' "$T/opened" >"$FB/microsoft-edge"; chmod +x "$FB/microsoft-edge"
mkxs microsoft-edge.desktop
rm -f "$T/opened"; out=$(bmode 2>&1); waitopen
check "Edge default falls back to Firefox" grep -q '^firefox ' "$T/opened"
check "  ...never opens Edge" bash -c "! grep -q '^microsoft-edge ' '$T/opened'"
check "  ...and says why" grep -q "Microsoft Edge, isn't used for Snowflake" <<<"$out"
out=$(bmode --list-browsers 2>&1)
check "Edge not listed even when installed" bash -c "! grep -qE '^  edge ' <<<\"\$1\" && grep -q \"Microsoft Edge, isn't used for Snowflake\" <<<\"\$1\"" _ "$out"
check "--browser edge refused" bash -c "! PATH='$FB':\$PATH '$SCRIPT' --browser edge --dry-run >/dev/null 2>&1"
rm -f "$FB/microsoft-edge"

out=$(bmode --browser brave 2>&1); rc=$?
check "missing --browser is an error" test "$rc" -ne 0
check "  ...pointing at --list-browsers" grep -q -- '--list-browsers' <<<"$out"

out=$(bmode --dry-run 2>&1)
check "browser dry-run prints the choice" grep -qx 'browser: firefox' <<<"$out"

mkdir -p "$T/xdg/applications"; : >"$T/xdg/applications/brave-browser.desktop"
out=$(bmode --list-browsers 2>&1)
check "desktop-file-only browser detected" grep -q 'brave  *Brave' <<<"$out"

# --- dependency remediation ---------------------------------------------------------------------
LIM=$T/limited; mkdir -p "$LIM"
for t in sed tr curl; do ln -sf "$(command -v "$t")" "$LIM/$t"; done
deps() { printf 'ID=%s\nID_LIKE="%s"\n' "$1" "$2" >"$T/os-release"
    (source "$SCRIPT"; export SFB_OS_RELEASE=$T/os-release; plat_init; PATH=$LIM; plat_deps firefox) 2>&1; }
out=$(deps debian "")
check "missing tools listed" grep -q "aren't installed:.*gpg.*sqlite3" <<<"$out"
check "Debian package names" grep -q 'these packages:.*gnupg.*xz-utils.*sqlite3' <<<"$out"
check "says nothing was changed" grep -q 'Nothing was changed on your computer' <<<"$out"
check "no sudo or install command suggested" bash -c "! grep -qE 'sudo|apt install|dnf install|pacman -S' <<<\"\$1\"" _ "$out"
check "Fedora package names" grep -q 'these packages:.*gnupg2.*sqlite' <<<"$(deps fedora "")"
check "Ubuntu via ID_LIKE gets Debian names" grep -q 'these packages:.*xz-utils' <<<"$(deps linuxmint "ubuntu debian")"
check "unknown distro gets package names" grep -q "software manager:" <<<"$(deps plan9 "")"

# --- architecture (which Firefox build to download) --------------------------------------------
ffplat() { (export SFB_UNAME_M=$1 SFB_LONG_BIT=$2; source "$SCRIPT"; printf '%s' "$FF_PLATFORM"); }
check "x86_64 gets linux-x86_64" test "$(ffplat x86_64 64)" = linux-x86_64
check "aarch64 gets linux-aarch64" test "$(ffplat aarch64 64)" = linux-aarch64
check "32-bit system on a 64-bit ARM kernel is unsupported" test -z "$(ffplat aarch64 32)"
check "armv7l is unsupported" test -z "$(ffplat armv7l 32)"
check "i686 is unsupported" test -z "$(ffplat i686 32)"
out=$(SFB_UNAME_M=armv7l SFB_LONG_BIT=32 "$SCRIPT" --firefox --offline --dry-run 2>&1); rc=$?
check "unsupported architecture refuses --firefox" test "$rc" -ne 0
check "  ...and points at the own-browser mode" grep -q 'use your own browser' <<<"$out"
out=$(SFB_UNAME_M=armv7l SFB_LONG_BIT=32 bmode --dry-run 2>&1); rc=$?
check "default mode works on any architecture" test "$rc" -eq 0
check "browser mode needs no tools" bash -c "(source '$SCRIPT'; PATH=/nonexistent; plat_deps browser)"

# --- asking before a Firefox download -----------------------------------------------------
# askrun CACHE INPUT [VAR=VALUE...] - resolve_firefox with Mozilla saying 161.0 is
# current; the stub install records itself in CACHE/installed. stdin is INPUT
# (backslash escapes expanded).
# Prints the script's messages, then "using VERSION" (or "exit N").
askrun() {
    local cache=$1 input=$2
    shift 2
    mkdir -p "$cache/firefox"
    # shellcheck disable=SC2016  # the script runs in the child bash
    printf '%b' "$input" | env SFB_CACHE_DIR="$cache" "$@" bash -c '
        source "$1"
        OPT_MODE=firefox OPT_VERBOSE=1
        latest_version() { echo 161.0; }
        plat_install_firefox() {
            echo "$1" >>"$CACHE_DIR/installed"
            [[ -z ${STUB_INSTALL_FAILS:-} ]] || return 1
            mkdir -p "$(dirname "$(plat_firefox_bin "$1")")"
            printf "#!/bin/sh\n" >"$(plat_firefox_bin "$1")"; chmod 755 "$(plat_firefox_bin "$1")"
        }
        [[ -z ${SET_YES:-} ]] || OPT_ASSUME_YES=1
        resolve_firefox
        echo "using $FIREFOX_VERSION"' _ "$SCRIPT" 2>&1 || echo "exit $?"
}
# withcache DIR - DIR's cache holds Firefox 160.0.
withcache() { mkdir -p "$(dirname "$1/firefox/160.0/firefox/firefox")"; printf '#!/bin/sh\n' >"$1/firefox/160.0/firefox/firefox"; chmod 755 "$1/firefox/160.0/firefox/firefox"; }
A=$T/ask
out=$(askrun "$A/1" 'y\n' SFB_ASSUME_TTY=1)
check "ask: first download asks" grep -q 'needs its own copy of Firefox 161.0.*about 90 MB.*Download it now? \[y/n\]' <<<"$out"
check "ask: y downloads and uses it" bash -c "grep -qx 'using 161.0' <<<\"\$1\" && test \"\$(cat '$A/1/installed')\" = 161.0" _ "$out"
out=$(askrun "$A/2" 'n\n' SFB_ASSUME_TTY=1)
check "ask: n with nothing cached quits" grep -qx 'exit 1' <<<"$out"
check "  ...saying why and what to do" bash -c "grep -q 'Nothing was downloaded, and there is no Firefox downloaded earlier' <<<\"\$1\" && grep -q 'answer y' <<<\"\$1\" && grep -q 'without --firefox' <<<\"\$1\" && ! grep -q ERROR <<<\"\$1\"" _ "$out"
check "  ...and downloads nothing" test ! -e "$A/2/installed"
out=$(askrun "$A/3" '')
check "ask: no terminal, nothing cached: quits without asking" bash -c "grep -qx 'exit 1' <<<\"\$1\" && ! grep -q '\[y/n\]' <<<\"\$1\" && grep -q 'add -q' <<<\"\$1\"" _ "$out"
check "  ...and downloads nothing" test ! -e "$A/3/installed"
withcache "$A/4"; out=$(askrun "$A/4" 'n\n' SFB_ASSUME_TTY=1)
check "ask: upgrade asks, naming both versions" grep -q 'Firefox 161.0 is out (you have 160.0)' <<<"$out"
check "ask: n to the upgrade runs the cached version" bash -c "grep -qx 'using 160.0' <<<\"\$1\" && test ! -e '$A/4/installed'" _ "$out"
withcache "$A/5"; out=$(askrun "$A/5" 'Yes\n' SFB_ASSUME_TTY=1)
check "ask: yes to the upgrade downloads it" grep -qx 'using 161.0' <<<"$out"
withcache "$A/6"; out=$(askrun "$A/6" 'maybe\nN\n' SFB_ASSUME_TTY=1)
check "ask: other answers ask again" bash -c "grep -q 'Please type y (yes) or n (no)' <<<\"\$1\" && grep -qx 'using 160.0' <<<\"\$1\"" _ "$out"
withcache "$A/7"; out=$(askrun "$A/7" '' SFB_ASSUME_TTY=1)
check "ask: end of input counts as no" grep -qx 'using 160.0' <<<"$out"
withcache "$A/8"; out=$(askrun "$A/8" '')
check "ask: no terminal, cached: runs it, says how to upgrade" bash -c "grep -qx 'using 160.0' <<<\"\$1\" && grep -q 'not downloading it without asking' <<<\"\$1\" && ! grep -q '\[y/n\]' <<<\"\$1\"" _ "$out"
out=$(askrun "$A/9" '' SET_YES=1)
check "ask: -q downloads without asking" bash -c "grep -qx 'using 161.0' <<<\"\$1\" && ! grep -q '\[y/n\]' <<<\"\$1\"" _ "$out"
withcache "$A/10"; out=$(askrun "$A/10" 'y\n' SFB_ASSUME_TTY=1 STUB_INSTALL_FAILS=1)
check "ask: failed upgrade falls back to the cached version" grep -qx 'using 160.0' <<<"$out"
out=$(askrun "$A/11" 'y\n' SFB_ASSUME_TTY=1 STUB_INSTALL_FAILS=1)
check "ask: failed first download quits" bash -c "grep -qx 'exit 1' <<<\"\$1\" && grep -q 'could not download Firefox 161.0' <<<\"\$1\"" _ "$out"
withcache "$A/12"; mkdir -p "$A/12/firefox/161.0/firefox"; cp "$A/12/firefox/160.0/firefox/firefox" "$A/12/firefox/161.0/firefox/"
out=$(askrun "$A/12" '')
check "ask: nothing asked when the latest is cached" bash -c "grep -qx 'using 161.0' <<<\"\$1\" && ! grep -q '\[y/n\]' <<<\"\$1\"" _ "$out"
# Cache limit: 6 versions, pruned only after a successful download.
# versions DIR V... - DIR's cache holds these read-only Firefox versions.
versions() { local d=$1 v; shift; for v in "$@"; do
    mkdir -p "$d/firefox/$v/firefox"; printf '#!/bin/sh\n' >"$d/firefox/$v/firefox/firefox"
    chmod 755 "$d/firefox/$v/firefox/firefox"; chmod -R a-w "$d/firefox/$v"; done; }
cached() { (cd "$1/firefox" && ls -d -- */ 2>/dev/null | tr -d / | sort -V | tr '\n' ' '); }
versions "$A/c1" 99.0 155.0 156.0 157.0 158.0 159.0; mkdir -p "$A/c1/xpi"; : >"$A/c1/xpi/keep.xpi"
out=$(askrun "$A/c1" '' SET_YES=1)
check "cache: a 7th download removes the oldest" test "$(cached "$A/c1")" = '155.0 156.0 157.0 158.0 159.0 161.0 '
check "  ...oldest by version, not by name (99.0 < 155.0)" test ! -e "$A/c1/firefox/99.0"
check "  ...and says so" grep -q 'removing the oldest downloaded Firefox, 99.0 (keeping 6)' <<<"$out"
check "  ...leaving the extension cache alone" test -e "$A/c1/xpi/keep.xpi"
versions "$A/c2" 156.0 157.0 158.0 159.0 160.0
askrun "$A/c2" '' SET_YES=1 >/dev/null
check "cache: a 6th download removes nothing" test "$(cached "$A/c2")" = '156.0 157.0 158.0 159.0 160.0 161.0 '
versions "$A/c3" 150.0 155.0 156.0 157.0 158.0 159.0 160.0
askrun "$A/c3" '' SET_YES=1 >/dev/null
check "cache: more than 6 (from before the limit) trimmed to the newest 6" test "$(cached "$A/c3")" = '156.0 157.0 158.0 159.0 160.0 161.0 '
versions "$A/c4" 155.0 156.0 157.0 158.0 159.0 160.0
askrun "$A/c4" 'n\n' SFB_ASSUME_TTY=1 >/dev/null
check "cache: declining the download removes nothing" test "$(cached "$A/c4")" = '155.0 156.0 157.0 158.0 159.0 160.0 '
versions "$A/c5" 155.0 156.0 157.0 158.0 159.0 160.0
askrun "$A/c5" 'y\n' SFB_ASSUME_TTY=1 STUB_INSTALL_FAILS=1 >/dev/null
check "cache: a failed download removes nothing" test "$(cached "$A/c5")" = '155.0 156.0 157.0 158.0 159.0 160.0 '
versions "$A/c6" 150.0 155.0 156.0 157.0 158.0 159.0 160.0 161.0
askrun "$A/c6" '' >/dev/null
check "cache: a run with no download removes nothing" test "$(cached "$A/c6")" = '150.0 155.0 156.0 157.0 158.0 159.0 160.0 161.0 '
chmod -R u+w "$A"
check "-q accepted with --firefox" bash -c "source '$SCRIPT'; parse_args --firefox -q && ((OPT_ASSUME_YES))"
check "--quiet accepted with --extension" bash -c "source '$SCRIPT'; parse_args --extension --quiet && ((OPT_ASSUME_YES))"
check "-q rejected without --firefox/--extension" bash -c "! (source '$SCRIPT'; parse_args -q) 2>/dev/null"

# --- old folder name (snowflake-browser) moved once ---------------------------------------
H=$T/home; mkdir -p "$H/.cache/snowflake-browser/firefox/160.0/firefox" "$H/.local/state/snowflake-browser/logs" "$H/.local/share/snowflake-browser/profiles"
printf '#!/bin/sh\n' >"$H/.cache/snowflake-browser/firefox/160.0/firefox/firefox"; chmod 755 "$H/.cache/snowflake-browser/firefox/160.0/firefox/firefox"
chmod -R a-w "$H/.cache/snowflake-browser/firefox/160.0"
: >"$H/.local/state/snowflake-browser/logs/old.log"
inhome() { env -u SFB_CACHE_DIR -u SFB_DATA_DIR -u SFB_LOG_DIR -u XDG_CACHE_HOME -u XDG_DATA_HOME -u XDG_STATE_HOME HOME="$H" "$SCRIPT" "$@" 2>&1; }
inhome --help >/dev/null
check "rename: --help moves nothing" test -d "$H/.cache/snowflake-browser" -a ! -e "$H/.cache/snowflake-onramp"
out=$(inhome --cache)
check "rename: --cache moves the old cache, read-only versions included" bash -c "test ! -e '$H/.cache/snowflake-browser' && grep -qE '^  160\.0 ' <<<\"\$1\"" _ "$out"
check "rename: logs and kept profiles moved too" test -f "$H/.local/state/snowflake-onramp/logs/old.log" -a -d "$H/.local/share/snowflake-onramp/profiles" -a ! -e "$H/.local/state/snowflake-browser"
mkdir -p "$H/.cache/snowflake-browser/firefox/99.0"
inhome --cache >/dev/null
check "rename: an old folder is left alone once the new one exists" test -d "$H/.cache/snowflake-browser/firefox/99.0" -a ! -e "$H/.cache/snowflake-onramp/firefox/99.0"
chmod -R u+w "$H"

# --- help text, per platform ---------------------------------------------------------------
helpfor() { env SFB_OS="$1" "$SCRIPT" --help 2>&1; }
hl=$(helpfor Linux); hm=$(helpfor Darwin)
check "help: Linux lists only browsers Linux detects" bash -c "grep -q 'firefox, chrome, brave, vivaldi, opera, chromium\.$' <<<\"\$1\" && ! grep -qE 'safari|ddg|tor\b|edge' <<<\"\$1\"" _ "$hl"
check "help: macOS lists Safari and DuckDuckGo" bash -c "grep -q 'safari' <<<\"\$1\" && grep -q 'chromium, ddg\.$' <<<\"\$1\"" _ "$hm"
check "help: both describe -q/--quiet" bash -c "grep -q -- '-q, --quiet' <<<\"\$1\" && grep -q -- '-q, --quiet' <<<\"\$2\"" _ "$hl" "$hm"
# The log folder line holds the user's own path, which can be any length.
check "help: no line over 80 columns (except the log folder path)" bash -c "! awk 'length > 80 && !/^ +\//' <<<\"\$1\$2\" | grep -q ." _ "$hl" "$hm"
check "help: platform log directory" bash -c "grep -qE '^ +/.*/\.local/state/snowflake-onramp/logs$' <<<\"\$1\" && grep -q 'Library/Logs/snowflake-onramp' <<<\"\$2\"" _ "$(env -u SFB_LOG_DIR SFB_OS=Linux "$SCRIPT" --help)" "$(env -u SFB_LOG_DIR SFB_OS=Darwin "$SCRIPT" --help)"
check "help: --log-dir before --help doesn't change the default shown" bash -c "! '$SCRIPT' --log-dir /elsewhere --help | grep -q elsewhere"
check "help: unknown option prints help to stderr, not stdout" bash -c "test -z \"\$('$SCRIPT' --bogus 2>/dev/null)\" && '$SCRIPT' --bogus 2>&1 | grep -q '^Usage:'"

# --- --cache (cached Firefox versions) ------------------------------------------------------
CC=$T/cachecmd
# mkcache - CC holds read-only Firefox 99.0, 160.0 and 161.0, an unfinished
# download and a cached extension.
mkcache() {
    chmod -R u+w "$CC" 2>/dev/null; rm -rf "$CC"
    for v in 99.0 160.0 161.0; do
        mkdir -p "$CC/firefox/$v/firefox"; printf '#!/bin/sh\n' >"$CC/firefox/$v/firefox/firefox"
        chmod 755 "$CC/firefox/$v/firefox/firefox"; chmod -R a-w "$CC/firefox/$v"
    done
    mkdir -p "$CC/firefox/.download.abc" "$CC/xpi"; : >"$CC/xpi/snowflake-0.10.2.xpi"
}
cache() { SFB_CACHE_DIR=$CC "$SCRIPT" --cache "$@" 2>&1; }
mkcache
out=$(cache)
check "cache: lists versions, newest first" test "$(grep -oE '^  [0-9.]+' <<<"$out" | tr -d ' ' | tr '\n' ' ')" = '161.0 160.0 99.0 '
check "cache: newest marked" grep -qE '^  161\.0 .*\(newest; used by --offline\)$' <<<"$out"
check "cache: unfinished download and extension not listed" bash -c "! grep -qE 'download|xpi|0\.10\.2' <<<\"\$1\"" _ "$out"
check "cache: --ls and -ls same as --cache" bash -c "test \"\$1\" = \"\$2\" && test \"\$1\" = \"\$3\"" _ "$out" "$(cache --ls)" "$(cache -ls)"
out=$(cache --rm 159.0); rc=$?
check "cache: --rm of a missing version fails" test "$rc" -ne 0
check "  ...naming what is cached" grep -q "Firefox '159.0' isn't cached. Cached: 161.0, 160.0, 99.0" <<<"$out"
check "cache: --rm refuses a path" bash -c "! SFB_CACHE_DIR='$CC' '$SCRIPT' --cache --rm ../xpi >/dev/null 2>&1 && test -d '$CC/xpi'"
cache --rm 99.0 --dry-run >/dev/null
check "cache: --rm --dry-run removes nothing" test -d "$CC/firefox/99.0"
out=$(cache --rm 99.0); rc=$?
check "cache: --rm removes a read-only version" bash -c "test $rc -eq 0 && test ! -e '$CC/firefox/99.0' && grep -q 'removed Firefox 99.0' <<<\"\$1\"" _ "$out"
check "  ...and only that one" test -d "$CC/firefox/160.0" -a -d "$CC/firefox/161.0"
cache --clear --dry-run >/dev/null
check "cache: --clear --dry-run removes nothing" test -d "$CC/firefox/161.0"
out=$(cache --clear); rc=$?
check "cache: --clear removes every version and unfinished downloads" bash -c "test $rc -eq 0 && test ! -e '$CC/firefox' && grep -q 'removed every cached Firefox version (161.0, 160.0)' <<<\"\$1\"" _ "$out"
check "  ...and leaves the extension alone" test -f "$CC/xpi/snowflake-0.10.2.xpi"
check "cache: --clear when empty succeeds" bash -c "SFB_CACHE_DIR='$CC' '$SCRIPT' --cache --clear 2>&1 | grep -q 'nothing to remove'"
check "cache: listing an empty cache says so" grep -q 'none. The next --firefox or --extension run will ask' <<<"$(cache)"
check "cache: --rm with nothing cached fails" bash -c "! SFB_CACHE_DIR='$CC' '$SCRIPT' --cache --rm 161.0 >/dev/null 2>&1"
check "cache: --ls without --cache rejected" bash -c "! '$SCRIPT' --ls >/dev/null 2>&1"
check "cache: two operations rejected" bash -c "! '$SCRIPT' --cache --rm 1.0 --clear >/dev/null 2>&1"
check "cache: --rm needs a version" bash -c "! '$SCRIPT' --cache --rm >/dev/null 2>&1"
check "cache: --cache with --firefox rejected" bash -c "! '$SCRIPT' --cache --firefox >/dev/null 2>&1"
check "help: both platforms describe --cache" bash -c "grep -q -- '--rm VERSION' <<<\"\$1\" && grep -q -- '--rm VERSION' <<<\"\$2\"" _ "$hl" "$hm"

# --- site distribution (tools/create_site_dist.sh) ---------------------------------------------
DIST=$ROOT/tools/create_site_dist.sh
check "dist: --url required" bash -c "! '$DIST' --out '$T/d0' >/dev/null 2>&1"
check "dist: http:// URL rejected" bash -c "! '$DIST' --url http://example.org/ --out '$T/d0' >/dev/null 2>&1"
check "dist: URL with a quote rejected" bash -c "! '$DIST' --url 'https://example.org/a\"b' --out '$T/d0' >/dev/null 2>&1"
check "dist: URL with a query rejected" bash -c "! '$DIST' --url 'https://example.org/?x=1' --out '$T/d0' >/dev/null 2>&1"
check "dist: unknown option rejected" bash -c "! '$DIST' --url https://example.org/ --firefox >/dev/null 2>&1"
check "dist: rejected options write nothing" test ! -e "$T/d0"
NOQR=$T/noqr; mkdir -p "$NOQR"
for t in dirname mkdir; do ln -sf "$(command -v "$t")" "$NOQR/$t"; done
out=$(PATH=$NOQR "$(command -v bash)" "$DIST" --url https://example.org/ --out "$T/d0" 2>&1); rc=$?
check "dist: missing qrencode refused" test "$rc" -ne 0
check "  ...and named, without an install command" bash -c "grep -q \"qrencode isn't installed\" <<<\"\$1\" && ! grep -qE 'sudo|apt' <<<\"\$1\"" _ "$out"
if command -v qrencode >/dev/null 2>&1; then
    out=$("$DIST" --url https://user.example.io/proj --out "$T/dist" 2>&1); rc=$?
    check "dist: build succeeds" test "$rc" -eq 0
    check "dist: only index.html and QR codes written" test "$(ls -A "$T/dist" | tr '\n' ' ')" = 'index.html qr.png qr.svg '
    "$SCRIPT" --generate-site "$T/dist-ref" --no-debug >/dev/null 2>&1
    check "dist: page is --generate-site --no-debug, plus the QR link" test "$(diff "$T/dist-ref/index.html" "$T/dist/index.html" | grep -c '^[<>]')" -eq 2
    check "dist: page links qr.png for download" grep -qF '<a href="qr.png" download="snowflake-qr.png">' "$T/dist/index.html"
    check "  ...in place of the template's marker" bash -c "grep -q '<!--qr-link' '$T/dist-ref/index.html' && ! grep -q '<!--qr-link' '$T/dist/index.html'"
    check "  ...and the linked file is there" test -s "$T/dist/qr.png"
    check "plain --generate-site has no QR link (it writes no qr.png)" bash -c "! grep -q 'href=\"qr.png\"' '$T/dist-ref/index.html'"
    check "dist: files world-readable" test "$(stat -c %a "$T/dist/index.html" "$T/dist/qr.svg" "$T/dist/qr.png" | sort -u)" = 644
    check "dist: qr.svg is SVG" grep -q '<svg' "$T/dist/qr.svg"
    check "dist: trailing slash added" grep -q 'QR code: https://user.example.io/proj/$' <<<"$out"
    if command -v zbarimg >/dev/null 2>&1; then
        check "dist: QR decodes to the URL" test "$(zbarimg --quiet --raw "$T/dist/qr.png" 2>/dev/null)" = https://user.example.io/proj/
    else
        printf 'skip dist: QR decode (zbarimg not installed)\n'
    fi
    "$DIST" --url https://user.example.io/proj/ --out "$T/dist" --debug --ratelimit 128k >/dev/null 2>&1
    check "dist: page options passed through" grep -q 'ratelimit=128k&amp;silent=0&amp;debug=1' "$T/dist/index.html"
    check "dist: bad --ratelimit refused" bash -c "! '$DIST' --url https://user.example.io/ --out '$T/dist' --ratelimit 5 >/dev/null 2>&1"
    : >"$T/dist/keep.txt"
    "$DIST" --url https://user.example.io/ --out "$T/dist" >/dev/null 2>&1
    check "dist: rebuild leaves other files alone" test -e "$T/dist/keep.txt"
    check "dist: no temp files left" bash -c "! ls -A '$T/dist' | grep -q '^\\.'"
    # Archives
    AR=$T/arc; mkdir -p "$AR/tmp"
    dist_before=$(ls -lA "$ROOT/dist" 2>&1)
    out=$(TMPDIR=$AR/tmp "$DIST" --url https://user.example.io/ --archive "$AR/site.tar.gz" 2>&1); rc=$?
    check "archive: .tar.gz written" test "$rc" -eq 0 -a -f "$AR/site.tar.gz"
    check "archive: tar holds just the three files, root-owned" \
        test "$(tar -tvzf "$AR/site.tar.gz" | awk '{print $1, $2, $NF}' | sort | tr '\n' ';')" \
        = '-rw-r--r-- 0/0 index.html;-rw-r--r-- 0/0 qr.png;-rw-r--r-- 0/0 qr.svg;'
    mkdir -p "$AR/x"; tar -xzf "$AR/site.tar.gz" -C "$AR/x"
    check "archive: tar page equals the directory build" cmp -s "$AR/x/index.html" "$T/dist/index.html"
check "archive: page in the tarball has the QR link" grep -qF 'href="qr.png"' "$AR/x/index.html"
    check "archive: unpack command printed" grep -q "tar -xzf $AR/site.tar.gz -C DOCROOT" <<<"$out"
    check "archive: temp dir removed" test -z "$(ls -A "$AR/tmp")"
    check "archive: dist/ untouched" test "$(ls -lA "$ROOT/dist" 2>&1)" = "$dist_before"
    check "archive: archive is world-readable" test "$(stat -c %a "$AR/site.tar.gz")" = 644
    "$DIST" --url https://user.example.io/ --archive "$AR/site.tgz" >/dev/null 2>&1
    check "archive: .tgz accepted" bash -c "tar -tzf '$AR/site.tgz' >/dev/null"
    if command -v zip >/dev/null 2>&1 && command -v unzip >/dev/null 2>&1; then
        "$DIST" --url https://user.example.io/ --archive "$AR/site.zip" >/dev/null 2>&1
        check "archive: zip holds just the three files" \
            test "$(unzip -Z1 "$AR/site.zip" | sort | tr '\n' ' ')" = 'index.html qr.png qr.svg '
        mkdir -p "$AR/z"; unzip -q "$AR/site.zip" -d "$AR/z"
        check "archive: zip page equals the directory build" cmp -s "$AR/z/index.html" "$T/dist/index.html"
        "$DIST" --url https://user.example.io/ --archive "$AR/site.zip" >/dev/null 2>&1
        check "archive: rebuilding replaces the zip" test "$(unzip -Z1 "$AR/site.zip" | wc -l)" -eq 3
    else
        printf 'skip archive: zip checks (zip or unzip not installed)\n'
    fi
    NOZIP=$T/nozip; mkdir -p "$NOZIP"
    for t in dirname mkdir qrencode; do ln -sf "$(command -v "$t")" "$NOZIP/$t"; done
    out=$(PATH=$NOZIP "$(command -v bash)" "$DIST" --url https://user.example.io/ --archive "$AR/n.zip" 2>&1); rc=$?
    check "archive: missing zip refused before building" bash -c "test $rc -ne 0 && grep -q \"zip isn't installed\" <<<\"\$1\" && test ! -e '$AR/n.zip'" _ "$out"
    arej() { ! "$DIST" --url https://sor.example.org/ "$@" >/dev/null 2>&1; }
    check "archive: other extension rejected" arej --archive "$AR/site.tar"
    check "archive: with --out rejected" arej --archive "$AR/r.zip" --out "$AR/r"
    check "archive: missing directory rejected" arej --archive "$AR/no/such/site.zip"
    check "archive: vhost with the same name rejected" arej --archive "$AR/same.tgz" --apache-vhost "$AR/same.tgz"
    check "  ...rejections wrote nothing" test ! -e "$AR/r.zip" -a ! -e "$AR/r" -a ! -e "$AR/same.tgz"
    "$DIST" --url https://sor.example.org/ --archive "$AR/v.tgz" --apache-vhost "$AR/v.conf" >/dev/null 2>&1
    check "archive: vhost written alongside, not inside" \
        bash -c "test -f '$AR/v.conf' && ! tar -tzf '$AR/v.tgz' | grep -q conf"
    # Apache vhost
    VH=$T/vhost; mkdir -p "$VH"
    out=$("$DIST" --url https://sor.example.org --out "$VH/site" --apache-vhost "$VH/sor.conf" 2>&1); rc=$?
    check "vhost: written" test "$rc" -eq 0 -a -f "$VH/sor.conf"
    check "vhost: ServerName in both vhosts" test "$(grep -c '^    ServerName sor.example.org$' "$VH/sor.conf")" = 2
    check "vhost: default docroot" grep -q '^    DocumentRoot "/var/www/sor.example.org"$' "$VH/sor.conf"
    check "vhost: default Origin CA paths" grep -q 'SSLCertificateKeyFile "/etc/ssl/cloudflare/sor.example.org.key"' "$VH/sor.conf"
    check "vhost: HTTP redirects to HTTPS" grep -q 'Redirect permanent / https://sor.example.org/' "$VH/sor.conf"
    check "vhost: no access log" test "$(grep -c 'CustomLog /dev/null' "$VH/sor.conf")" = 2
    check "vhost: frame-ancestors header" grep -q "frame-ancestors 'none'" "$VH/sor.conf"
    check "vhost: CSP header matches the MANUAL" grep -qF "$(grep -o 'Content-Security-Policy "[^"]*"' "$ROOT/doc/MANUAL.md" | head -1)" "$VH/sor.conf"
    check "vhost: no placeholders left" bash -c "! grep -q '@@' '$VH/sor.conf'"
    check "vhost: not in the published dir" test "$(ls -A "$VH/site" | tr '\n' ' ')" = 'index.html qr.png qr.svg '
    "$DIST" --url https://sor.example.org/ --out "$VH/site" --apache-vhost "$VH/c.conf" --docroot /srv/sor/ --cert /etc/x/c.pem --key /etc/x/c.key >/dev/null 2>&1
    check "vhost: custom paths" bash -c "grep -q 'DocumentRoot \"/srv/sor\"$' '$VH/c.conf' && grep -q 'SSLCertificateFile \"/etc/x/c.pem\"' '$VH/c.conf'"
    vrej() { ! "$DIST" --url "$1" --out "$VH/r" --apache-vhost "${2:-$VH/r.conf}" "${@:3}" >/dev/null 2>&1 && test ! -e "$VH/r.conf"; }
    check "vhost: URL with a path rejected" vrej https://sor.example.org/x/
    check "vhost: URL with a port rejected" vrej https://sor.example.org:8443/
    check "vhost: relative docroot rejected" vrej https://sor.example.org/ "" --docroot srv
    check "vhost: docroot with .. rejected" vrej https://sor.example.org/ "" --docroot /var/www/../etc
    check "vhost: docroot with a quote rejected" vrej https://sor.example.org/ "" --docroot '/var/www/a"b'
    check "vhost: file inside the published dir rejected" vrej https://sor.example.org/ "$VH/r/sor.conf"
    check "vhost: --docroot without --apache-vhost rejected" bash -c "! '$DIST' --url https://sor.example.org/ --out '$VH/r2' --docroot /srv >/dev/null 2>&1"
else
    printf 'skip dist: build checks (qrencode not installed)\n'
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
((FAIL == 0))
