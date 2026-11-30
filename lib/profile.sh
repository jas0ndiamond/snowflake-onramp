# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/profile.sh - the separate Firefox profile: prefs, consent, info and notes pages.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- separate Firefox: profile --------------------------------------------------------------

make_profile() {
    if ((OPT_KEEP)); then
        mkdir -p "$DATA_DIR/profiles"
        PROFILE_DIR="$DATA_DIR/profiles/$(date +%Y%m%d-%H%M%S)-$$"
        mkdir -- "$PROFILE_DIR"
    else
        PROFILE_DIR=$(mktemp -d "$RUNTIME_DIR/snowflake-ff.XXXXXXXX")
        PROFILE_IS_TEMP=1
    fi
    chmod 700 "$PROFILE_DIR"
    if ((PROFILE_IS_TEMP)); then
        detail "profile: new temporary profile $PROFILE_DIR (mode 700, deleted on exit)"
    else
        detail "profile: new kept profile $PROFILE_DIR (mode 700, --keep)"
    fi
}

write_prefs() {
    local p=$PROFILE_DIR/user.js
    cp -- "$APP_DIR/lib/user.js" "$p"
    detail "prefs: $(grep -c '^user_pref(' "$p") prefs from lib/user.js (telemetry, first-run dialogs, prefetch off; HTTPS-only; WebRTC on)"
    if [[ $OPT_MODE == extension ]]; then
        {
            echo
            echo '// --- --extension: load the Snowflake extension from the profile ---'
            echo '// Profile-folder add-ons are otherwise installed disabled.'
            echo 'user_pref("extensions.autoDisableScopes", 0);'
            echo '// JSON storage, so consent can be pre-seeded in storage.js.'
            echo 'user_pref("extensions.webextensions.ExtensionStorageIDB.enabled", false);'
        } >>"$p"
        detail "prefs: extension loaded from the profile, JSON extension storage"
    fi
    if ((OPT_INFO_PAGE)); then
        {
            echo
            echo '// --- --info-page: the Snowflake page runs in an iframe of a local page ---'
            echo '// Total Cookie Protection would partition its storage and hide the'
            echo '// seeded consent; 4 = block only trackers (doc/FINDINGS.md, "Info page").'
            echo 'user_pref("network.cookie.cookieBehavior", 4);'
        } >>"$p"
        detail "prefs: cookieBehavior 4 so the framed Snowflake page sees its consent"
    fi
    [[ -n $OPT_PROXY ]] || { detail "prefs: no LAN proxy (direct connection)"; return 0; }
    {
        echo
        echo "// --- LAN proxy (--proxy $OPT_PROXY) ---"
        echo 'user_pref("network.proxy.type", 1);'
        if [[ $PROXY_SCHEME == http ]]; then
            echo "user_pref(\"network.proxy.http\", \"$PROXY_HOST\");"
            echo "user_pref(\"network.proxy.http_port\", $PROXY_PORT);"
            echo "user_pref(\"network.proxy.ssl\", \"$PROXY_HOST\");"
            echo "user_pref(\"network.proxy.ssl_port\", $PROXY_PORT);"
        else
            echo "user_pref(\"network.proxy.socks\", \"$PROXY_HOST\");"
            echo "user_pref(\"network.proxy.socks_port\", $PROXY_PORT);"
            echo 'user_pref("network.proxy.socks_version", 5);'
            echo 'user_pref("network.proxy.socks_remote_dns", true);'
        fi
        if ((OPT_PROXY_ONLY_WEBRTC)); then
            echo '// TESTING ONLY: rejects WebRTC UDP; Snowflake cannot serve clients.'
            echo 'user_pref("media.peerconnection.ice.proxy_only", true);'
        fi
    } >>"$p"
    detail "prefs: LAN proxy $PROXY_SCHEME $PROXY_HOST:$PROXY_PORT for broker/relay traffic (WebRTC UDP still goes direct)"
    if ((OPT_PROXY_ONLY_WEBRTC)); then
        warn "--proxy-only-webrtc: WebRTC UDP is blocked; Snowflake cannot serve clients (testing only)"
    fi
    return 0
}

# The badge only runs once localStorage["snowflake-allow"] == "1". It
# upgrades a legacy cookie snowflake-allow=1 into that entry on load
# (init-badge.js), so seeding the cookie gives consent without a click.
# Also run again before a restart (stop_monitor in lib/launch.sh): Firefox
# has then made cookies.sqlite itself, so only the row is added and its
# schema and version are left alone (doc/FINDINGS.md, "Seeding the cookie",
# case 1: a Firefox-created DB, then the row).
seed_consent() {
    local db=$PROFILE_DIR/cookies.sqlite now_us exp_ms create=""
    now_us=$(($(date +%s) * 1000000))
    # Expiry in ms (Firefox's current unit); if read as seconds it is still
    # far in the future, so either interpretation keeps the cookie valid.
    exp_ms=$((($(date +%s) + 30 * 86400) * 1000))
    [[ -e $db ]] || create="PRAGMA user_version = ${COOKIE_SCHEMA_VERSION};
CREATE TABLE moz_cookies (id INTEGER PRIMARY KEY, originAttributes TEXT NOT NULL DEFAULT '', name TEXT, value TEXT, host TEXT, path TEXT, expiry INTEGER, lastAccessed INTEGER, creationTime INTEGER, isSecure INTEGER, isHttpOnly INTEGER, inBrowserElement INTEGER DEFAULT 0, sameSite INTEGER DEFAULT 0, schemeMap INTEGER DEFAULT 0, isPartitionedAttributeSet INTEGER DEFAULT 0, updateTime INTEGER, CONSTRAINT moz_uniqueid UNIQUE (name, host, path, originAttributes));"
    # A new profile: failing ends the run, as before. A restart: Snowflake
    # would stay off, so say so and let Firefox start anyway.
    sqlite3 "$db" <<SQL || { [[ -z $create ]] || die "could not write the consent cookie to $db"; warn "could not write the consent cookie; click Enabled on the page"; return 0; }
${create}
INSERT OR REPLACE INTO moz_cookies (originAttributes, name, value, host, path, expiry, lastAccessed, creationTime, isSecure, isHttpOnly, inBrowserElement, sameSite, schemeMap, isPartitionedAttributeSet, updateTime)
VALUES ('', 'snowflake-allow', '1', '${BADGE_HOST}', '/', ${exp_ms}, ${now_us}, ${now_us}, 1, 0, 0, 0, 2, 0, ${now_us});
SQL
    detail "consent: seeded cookie snowflake-allow=1 for $BADGE_HOST (proxy starts without a click)"
}

# --extension: install the XPI into the profile and pre-seed consent in the
# extension's JSON storage (doc/FINDINGS.md, "Extension mode").
seed_extension() {
    local data="$PROFILE_DIR/browser-extension-data/$EXT_GUID"
    mkdir -p "$PROFILE_DIR/extensions" "$data"
    cp -- "$XPI" "$PROFILE_DIR/extensions/$EXT_GUID.xpi"
    printf '{"snowflake-consented":true,"snowflake-enabled":true}' >"$data/storage.js"
    detail "extension: installed into the profile, consent pre-seeded (snowflake-consented=true)"
}

# Writes the local info page into the profile; prints its file:// URL. The
# policy's WebsiteFilter allows only file:///*/sfb-page/index.html.
write_info_page() {
    mkdir -p "$PROFILE_DIR/sfb-page"
    render_page local "$PROFILE_DIR/sfb-page/index.html"
    detail "info page: $PROFILE_DIR/sfb-page/index.html"
    file_url "$PROFILE_DIR/sfb-page/index.html"
}

# Writes the operating-notes page into the profile; prints its file:// URL.
# Allowed by the policy's WebsiteFilter exception file:///*/sfb-page/notes.html.
write_notes_page() {
    mkdir -p "$PROFILE_DIR/sfb-page"
    render_notes "$PROFILE_DIR/sfb-page/notes.html"
    detail "notes page: $PROFILE_DIR/sfb-page/notes.html"
    file_url "$PROFILE_DIR/sfb-page/notes.html"
}
