# shellcheck shell=bash
# Variables shared with platform/*.sh are set in one file, used in the other.
# shellcheck disable=SC2034
# lib/common.sh - shared code for bin/snowflake.sh on Linux and macOS:
# constants, state, messages, shared helpers and main. Loads the other
# lib/*.sh files (listed at the end). Sourced by bin/snowflake.sh after
# platform detection; platform/linux.sh or platform/macos.sh provides the
# plat_* functions.
#
# Must run on bash 3.2 (macOS /bin/bash): no associative arrays, mapfile,
# ${var,,}, wait -n, or empty "${array[@]}" expansions under set -u.
#
# See README.md for a summary, doc/MANUAL.md for usage and doc/FINDINGS.md for
# the evidence behind each design choice.

readonly BADGE_HOST="embed-snowflake.torproject.org"
readonly BADGE_URL="https://${BADGE_HOST}/"
readonly VERSIONS_URL="https://product-details.mozilla.org/1.0/firefox_versions.json"
readonly RELEASES_URL="https://ftp.mozilla.org/pub/firefox/releases"
readonly AMO_API_URL="https://addons.mozilla.org/api/v5/addons/addon/torproject-snowflake/"
readonly EXT_GUID="{b11bea1f-a888-4332-8d8a-cec2be7d24b9}"
readonly VERSION_RE='^[0-9]+\.[0-9]+(\.[0-9]+)?$'
readonly EXT_VERSION_RE='^[0-9]+(\.[0-9]+){1,3}$'
# Firefox's cookies.sqlite schema version written by seed_consent. Firefox
# migrates older schema versions forward on open (checked with 160.0).
readonly COOKIE_SCHEMA_VERSION=17
# Minimum the badge's limiter is meant to run at (config.js minRateLimit).
readonly MIN_RATELIMIT_BYTES=$((10 * 1024))
readonly DEFAULT_RATELIMIT="256k"
# Cached Firefox versions to keep (the newest; older ones go after a download).
readonly KEEP_FIREFOX_VERSIONS=6
# Browsers used for Snowflake, in order of preference when the default
# browser can't be used. Tor Browser is absent (no WebRTC); Microsoft Edge is
# absent by project decision (detected only to say it isn't used).
readonly BROWSER_PREFERENCE="firefox chrome brave safari vivaldi opera chromium ddg"

# Test hooks only (the suite shortens them); not user settings.
WATCHDOG_SECS=${SFB_WATCHDOG_SECS:-60}
# How often the log is checked for the badge turning itself off, and the
# shortest time between two restarts (see stop_monitor in lib/launch.sh).
STOP_POLL_SECS=${SFB_STOP_POLL_SECS:-5}
RESTART_MIN_SECS=${SFB_RESTART_MIN_SECS:-600}

# Options (set by parse_args).
OPT_MODE=browser          # browser | firefox | extension | site | list | cache
OPT_BROWSER=""
OPT_INFO_PAGE=0
OPT_SITE_DIR=""
OPT_FORCE=0
OPT_RATELIMIT=$DEFAULT_RATELIMIT
OPT_ALLOW_UNCAPPED=0
OPT_DEBUG=1
OPT_SILENT=0
OPT_SET_PAGE_FLAGS=0      # 1 if --ratelimit/--debug/--silent etc. were given
OPT_KEEP=0
OPT_OFFLINE=0
OPT_PROXY=""
OPT_PROXY_ONLY_WEBRTC=0
OPT_UNSAFE_LOGGING=0
OPT_LOG_KEEP_DAYS=7
OPT_DRY_RUN=0
OPT_ASSUME_YES=0          # -q/--quiet: download Firefox without asking
OPT_CACHE_OP=""           # --cache: ls | rm | clear
OPT_CACHE_ID=""           # --cache --rm VERSION
OPT_VERBOSE=0
OPT_FIREFOX_ONLY_FLAGS=""  # self-contained-only flags seen, for validation

# Runtime state (used by the cleanup trap).
PROFILE_DIR=""
PROFILE_IS_TEMP=0
RUN_TMP=""
FF_PID=""
LOGGER_PID=""
WATCHDOG_PID=""
MONITOR_PID=""
FIREFOX=""
FIREFOX_VERSION=""
EXT_VERSION=""

# --- messages ------------------------------------------------------------------------

say() { printf 'Snowflake: %s\n' "$*" >&2; }
detail() { ((OPT_VERBOSE)) && printf 'Snowflake:   %s\n' "$*" >&2; return 0; }
warn() { printf 'Snowflake: WARNING: %s\n' "$*" >&2; }
die() { printf 'Snowflake: ERROR: %s\n' "$*" >&2; exit 1; }
# Back-compat names used by platform scripts and older code paths.
info() { detail "$@"; }

# --- shared helpers --------------------------------------------------------------------------

fetch() { curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 2 --connect-timeout 20 "$@"; }

# json_get FILE KEY... - prints the value at the nested object path.
json_get() {
    local file=$1
    shift
    if command -v jq >/dev/null 2>&1; then
        local filter="" k
        for k in "$@"; do filter="${filter}[\"$k\"]"; done
        jq -r ".${filter#.} // empty" "$file"
    else
        perl -MJSON::PP -e 'local $/; open my $f, "<", shift or exit 1; my $d = decode_json(<$f>);
            for my $k (@ARGV) { $d = ref $d eq "HASH" ? $d->{$k} : undef } print defined $d ? "$d\n" : ""' \
            "$file" "$@"
    fi
}

# Sorts version strings (one per line) ascending; portable (no sort -V).
sort_versions() { sort -t. -k1,1n -k2,2n -k3,3n -k4,4n; }
sort_versions_desc() { sort -t. -k1,1nr -k2,2nr -k3,3nr -k4,4nr; }

# join_lines - joins stdin's lines with ", ".
join_lines() { paste -s -d, - | sed 's/,/, /g'; }

# move_old_folders - moves folders from the project's old name
# (snowflake-browser) to the new one, once: only if the new one doesn't exist
# yet. A failure only warns; the old folder can be deleted by hand.
move_old_folders() {
    local old new
    while IFS='|' read -r old new; do
        [[ -n $old && -d $old && ! -e $new ]] || continue
        if mkdir -p -- "$(dirname -- "$new")" && mv -- "$old" "$new" 2>/dev/null; then
            detail "moved $old to $new (the project's new name)"
        else
            warn "could not move $old to $new. It can be deleted; anything needed is downloaded again."
        fi
    done < <(plat_old_folders)
}

# --- entry ---------------------------------------------------------------------------------

main() {
    parse_args "$@"
    case $OPT_MODE in
        browser) mode_browser ;;
        list) mode_list_browsers ;;
        site) mode_site ;;
        cache) move_old_folders; mode_cache ;;
        firefox|extension) move_old_folders; mode_firefox ;;
    esac
}

# --- the other shared files ---------------------------------------------------------------

# Each holds functions only, so the order doesn't matter.
for _sfb_part in options page browser firefox cache extension profile launch; do
    if [[ ! -r $APP_DIR/lib/$_sfb_part.sh ]]; then
        printf 'Snowflake: ERROR: lib/%s.sh is missing. Download the whole Snowflake folder again.\n' "$_sfb_part" >&2
        exit 1
    fi
    # shellcheck source=/dev/null
    . "$APP_DIR/lib/$_sfb_part.sh"
done
unset _sfb_part
