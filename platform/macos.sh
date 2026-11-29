# shellcheck shell=bash
# Variables shared with lib/*.sh are set in one file, used in another.
# shellcheck disable=SC2034
# platform/macos.sh - macOS parts of snowflake.sh. Sourced after
# lib/common.sh; provides the plat_* functions the lib/*.sh files call.
#
# STATUS: not yet run on a Mac. See doc/MANUAL.md, "macOS checklist".
# Uses only tools that ship with macOS (bash 3.2, curl, hdiutil, codesign,
# ditto, sqlite3, perl, shasum, plutil, open).

plat_init() {
    # SFB_* variables are test hooks, not user settings.
    CACHE_DIR=${SFB_CACHE_DIR:-$HOME/Library/Caches/snowflake-onramp}
    DATA_DIR=${SFB_DATA_DIR:-$HOME/Library/Application Support/snowflake-onramp}
    LOG_DIR=${SFB_LOG_DIR:-$HOME/Library/Logs/snowflake-onramp}
    local tmp=${TMPDIR:-/tmp}
    RUNTIME_DIR=${SFB_RUNTIME_DIR:-${tmp%/}}
    # Mozilla's Apple Developer Team ID; Firefox.app must be signed by it.
    # No environment override, so nothing can weaken the check.
    MAC_TEAM_ID=43AQ936H96
}

# plat_old_folders - "OLD|NEW" for each folder still under the project's old
# name (snowflake-browser), to be moved once. Folders a test hook redirects
# are left alone.
plat_old_folders() {
    [[ -n ${SFB_CACHE_DIR:-} ]] || echo "$HOME/Library/Caches/snowflake-browser|$CACHE_DIR"
    [[ -n ${SFB_DATA_DIR:-} ]] || echo "$HOME/Library/Application Support/snowflake-browser|$DATA_DIR"
    [[ -n ${SFB_LOG_DIR:-} ]] || echo "$HOME/Library/Logs/snowflake-browser|$LOG_DIR"
}

# --- dependencies ---------------------------------------------------------------------------

plat_deps() {
    local tools tool missing=""
    case $1 in
        browser|list|site) return 0 ;;
        firefox) tools="curl hdiutil codesign ditto sqlite3 perl shasum tee mkfifo awk plutil" ;;
        extension) tools="curl hdiutil codesign ditto perl shasum tee mkfifo awk plutil" ;;
    esac
    for tool in $tools; do
        command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
    done
    [[ -n $missing ]] || return 0
    say "a separate Firefox needs programs that are normally part of macOS but weren't found:$missing"
    say "Most come with macOS itself or Apple's Command Line Tools. Install them, then run this"
    say "again. Nothing was changed on your computer."
    say "(Or run without --firefox/--extension to use your own browser, which needs none of this.)"
    exit 1
}

# Firefox merges macOS-managed policies with policies.json; a managed policy
# wins when both set the same top-level policy (EnterprisePoliciesParent
# CombinedProvider). Refuse only if one of ours is overridden.
plat_policy_check() {
    local plist ours theirs clash=""
    ours=$(policy_names | tr -d ' ' | tr ',' '\n')
    for plist in "/Library/Managed Preferences/org.mozilla.firefox.plist" \
                 "/Library/Preferences/org.mozilla.firefox.plist"; do
        [[ -r $plist ]] || continue
        theirs=$(plutil -convert json -o - "$plist" 2>/dev/null \
            | perl -MJSON::PP -e 'local $/; my $d = eval { decode_json(<STDIN>) } || {};
                exit 0 unless $d->{EnterprisePoliciesEnabled};
                print "$_\n" for keys %$d') || continue
        while IFS= read -r p; do
            [[ -n $p ]] && grep -qxF -- "$p" <<<"$ours" && clash="$clash $p"
        done <<<"$theirs"
    done
    [[ -z $clash ]] || die "this Mac's managed Firefox policies override this launcher's:$clash. Run without --firefox to use your own browser."
}

# --- Firefox download and verification -------------------------------------------------------

plat_firefox_bin() { printf '%s\n' "$CACHE_DIR/firefox/$1/Firefox.app/Contents/MacOS/firefox"; }
plat_dist_dir() { printf '%s\n' "$CACHE_DIR/firefox/$1/Firefox.app/Contents/Resources/distribution"; }

# mac_verify_app APP - Apple code signature valid and made by Mozilla.
mac_verify_app() {
    local team
    codesign --verify --deep --strict "$1" 2>/dev/null \
        || { warn "Firefox.app code signature did not verify"; return 1; }
    team=$(codesign -dv "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    [[ $team == "$MAC_TEAM_ID" ]] \
        || { warn "Firefox.app is signed by team '$team', not Mozilla ($MAC_TEAM_ID)"; return 1; }
}

# Runs in a subshell so its EXIT trap detaches the image and removes the
# download directory.
plat_install_firefox() (
    ver=$1 base="$RELEASES_URL/$1"
    dmg="Firefox $ver.dmg"
    mkdir -p "$CACHE_DIR/firefox"
    tmp=$(mktemp -d "$CACHE_DIR/firefox/.download.XXXXXXXX")
    # shellcheck disable=SC2064  # expand now: the trap must use these paths
    trap "hdiutil detach -quiet '$tmp/mnt' 2>/dev/null; chmod -R u+w -- '$tmp' 2>/dev/null; rm -rf -- '$tmp'" EXIT

    fetch --max-time 60 -o "$tmp/SHA512SUMS" "$base/SHA512SUMS" || { warn "download failed: SHA512SUMS"; return 1; }
    fetch --max-time 1800 -o "$tmp/$dmg" "$base/mac/en-US/Firefox%20$ver.dmg" \
        || { warn "download failed: $dmg"; return 1; }
    # SHA512SUMS is authenticated by HTTPS only here; the code signature
    # check below is the real verification on macOS.
    expected=$(awk -v p="mac/en-US/$dmg" '{ f = $0; sub(/^[0-9a-f]+  /, "", f) } f == p { print $1 }' "$tmp/SHA512SUMS")
    actual=$(shasum -a 512 "$tmp/$dmg" | awk '{print $1}')
    [[ $expected =~ ^[0-9a-f]{128}$ && $actual == "$expected" ]] \
        || { warn "SHA512 mismatch for $dmg; download discarded"; return 1; }

    mkdir "$tmp/mnt" "$tmp/root"
    hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$tmp/mnt" "$tmp/$dmg" \
        || { warn "could not open $dmg"; return 1; }
    ditto "$tmp/mnt/Firefox.app" "$tmp/root/Firefox.app" || { warn "copying Firefox.app failed"; return 1; }
    hdiutil detach -quiet "$tmp/mnt" || true
    # Verify before adding policies.json, which changes the bundle's sealed
    # resources. Not quarantined (downloaded by curl), so Gatekeeper does not
    # re-check it at launch.
    mac_verify_app "$tmp/root/Firefox.app" || { warn "verification FAILED for Firefox $ver; download discarded"; return 1; }
    detail "verified Firefox $ver (Apple signature by Mozilla team $MAC_TEAM_ID, SHA512 match)"
    install_policies "$tmp/root/Firefox.app/Contents/Resources/distribution"
    chmod -R a-w "$tmp/root"
    chmod u+w "$tmp/root"
    [[ ! -e $CACHE_DIR/firefox/$ver ]] || { [[ -x $(plat_firefox_bin "$ver") ]] && return 0; }
    mv -- "$tmp/root" "$CACHE_DIR/firefox/$ver" || { warn "could not move Firefox $ver into the cache"; return 1; }
    chmod a-w "$CACHE_DIR/firefox/$ver"
)

# plat_launch_firefox OUT URL... - starts Firefox with a tab per non-empty
# URL, writing its output to OUT; sets FF_PID.
# macOS has no setsid(1); with job control on, a background job gets its own
# process group, so cleanup can stop every Firefox process.
plat_launch_firefox() {
    set -m
    MOZ_CRASHREPORTER_DISABLE=1 MOZ_LOG="timestamp,console:4" "$FIREFOX" --no-remote --new-instance \
        --profile "$PROFILE_DIR" "${@:2}" >"$1" 2>&1 &
    FF_PID=$!
    set +m
}

# --- browsers -------------------------------------------------------------------------------

# id|Name|bundle id|app name. Tor Browser (no WebRTC) and Microsoft Edge (not
# used, by project decision) are listed only so they can be recognised as a
# default that won't be used.
mac_browser_table() {
    cat <<'EOF'
firefox|Firefox|org.mozilla.firefox|Firefox.app
chrome|Google Chrome|com.google.Chrome|Google Chrome.app
edge|Microsoft Edge|com.microsoft.edgemac|Microsoft Edge.app
brave|Brave|com.brave.Browser|Brave Browser.app
safari|Safari|com.apple.Safari|Safari.app
vivaldi|Vivaldi|com.vivaldi.Vivaldi|Vivaldi.app
opera|Opera|com.operasoftware.Opera|Opera.app
chromium|Chromium|org.chromium.Chromium|Chromium.app
ddg|DuckDuckGo|com.duckduckgo.macos.browser|DuckDuckGo.app
tor|Tor Browser|org.torproject.torbrowser|Tor Browser.app
EOF
}

# Names --browser accepts. Tor Browser (can't run Snowflake) and Microsoft
# Edge (not used, by project decision) are detected only to say so.
plat_browser_ids() { mac_browser_table | cut -d'|' -f1 | grep -vxE 'tor|edge'; }

plat_detect_browsers() {
    local id name bundle app d
    while IFS='|' read -r id name bundle app; do
        [[ $id == tor || $id == edge ]] && continue
        for d in /Applications "$HOME/Applications" /System/Applications; do
            if [[ -d $d/$app ]]; then
                printf '%s|%s|bundle:%s\n' "$id" "$name" "$bundle"
                break
            fi
        done
    done < <(mac_browser_table)
}

plat_default_browser() {
    local plist=$HOME/Library/Preferences/com.apple.LaunchServices/com.apple.launchservices.secure.plist
    local bundle="" id name b app
    if [[ -r $plist ]]; then
        bundle=$(plutil -convert json -o - "$plist" 2>/dev/null | perl -MJSON::PP -e '
            local $/; my $d = eval { decode_json(<STDIN>) } || {};
            for my $h (@{ $d->{LSHandlers} || [] }) {
                next unless lc($h->{LSHandlerURLScheme} // "") eq "https";
                print lc($h->{LSHandlerRoleAll} // ""); last;
            }')
    fi
    # No handler recorded means the system default, Safari.
    [[ -n $bundle ]] || bundle=com.apple.safari
    while IFS='|' read -r id name b app; do
        if [[ $(printf '%s' "$b" | tr '[:upper:]' '[:lower:]') == "$bundle" ]]; then
            if [[ $id == tor || $id == edge ]]; then echo "unsupported:$name"; else echo "$id"; fi
            return 0
        fi
    done < <(mac_browser_table)
    return 0
}

plat_open_browser() {
    local target=$2 url=$3
    case $target in
        bundle:*) open -b "${target#bundle:}" "$url" ;;
        *) open "$url" ;;
    esac
}
