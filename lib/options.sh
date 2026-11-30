# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/options.sh - help text, option parsing and validation.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

usage() {
    cat <<EOF
Usage: ${SFB_PROG:-snowflake.sh} [options]

Helps people in censored countries reach Tor by running a Snowflake proxy.
With no options, opens the Snowflake page in your default browser.
The double-click files (start-*) run --firefox when given no options.

Where it runs:
  (no option)          Your default browser (or the first supported one found).
  --browser NAME       A specific installed browser, one of:
$(browser_id_lines)
  --list-browsers      Show the browsers found and which one is the default.
  --firefox            A separate, locked-down Firefox downloaded and verified
                       by this script. Starts without a click; logs kept.
                       Asks before downloading Firefox (about 90 MB).
    --info-page        With --firefox: show an explanation page around the
                       Snowflake switch instead of the bare switch.
  --extension          A separate Firefox with the latest Snowflake extension
                       from addons.mozilla.org. The extension has no
                       bandwidth cap.
  --generate-site DIR  Write DIR/index.html, a page you can put on any web
                       server so visitors can run a Snowflake. Opens nothing.
    --force            Overwrite an existing DIR/index.html.

Downloaded Firefox versions (up to 6 kept, for --firefox and --extension):
  --cache              List them (same as --cache --ls).
    --ls, -ls          List them, with their sizes.
    --rm VERSION       Remove one, e.g. --rm 160.0.
    --clear            Remove them all.
                       A removed version is downloaded again when next needed.

Snowflake page settings (not used by --extension):
  --ratelimit N        Bandwidth cap, upload+download combined, bytes/s
                       (k = KiB, m = MiB). Default: ${DEFAULT_RATELIMIT} (~2 Mbit/s).
                       Minimum 10k. "off" needs --allow-uncapped.
  --allow-uncapped     Permit --ratelimit off.
  --debug, --no-debug  More detail in the page's log. Default: on.
  --silent, --no-silent
                       Don't / do ask "leave page?" when closing while a user
                       is connected. Default: ask (--no-silent).

Separate-Firefox options (--firefox, --extension):
  -q, --quiet          Don't ask before downloading Firefox; answer yes.
  --keep               Keep the profile (default: deleted on exit).
  --offline            Use the newest cached Firefox; don't check for updates.
  --proxy URL          LAN proxy for web traffic: http://HOST:PORT or
                       socks5://HOST:PORT. WebRTC to users never uses it.
  --proxy-only-webrtc  TESTING ONLY: force WebRTC through the proxy (stops
                       Snowflake serving users).
  --log-dir DIR        Log directory. Default:
                       ${DEFAULT_LOG_DIR:-$LOG_DIR}
  --log-keep-days N    Delete logs older than N days (default: 7).
  --unsafe-logging     Keep users' IP addresses in the log.

General:
  --verbose            Show every setting as it is applied.
  --dry-run            Prepare everything, print what would run, don't start.
  -h, --help           Show this help.
EOF
}

# browser_id_lines - this platform's --browser names as wrapped help lines.
browser_id_lines() {
    plat_browser_ids | paste -s -d , - | sed 's/,/, /g; s/$/./' | fold -s -w 55 \
        | sed 's/ *$//; s/^/                       /'
}

# --- argument validation ----------------------------------------------------------------

# Prints the byte count for a ratelimit spec like 256k, 1m, 20000.
ratelimit_bytes() {
    local spec=$1 num
    [[ $spec =~ ^([0-9]{1,9})([kKmM]?)$ ]] || return 1
    num=$((10#${BASH_REMATCH[1]}))
    case ${BASH_REMATCH[2]} in
        k|K) num=$((num * 1024)) ;;
        m|M) num=$((num * 1024 * 1024)) ;;
    esac
    printf '%s\n' "$num"
}

validate_ratelimit() {
    local spec=$1 bytes
    if [[ $spec == off ]]; then
        ((OPT_ALLOW_UNCAPPED)) || die "--ratelimit off removes the bandwidth cap; add --allow-uncapped to confirm"
        return 0
    fi
    bytes=$(ratelimit_bytes "$spec") || die "invalid --ratelimit '$spec' (expected e.g. 256k, 1m, 65536)"
    ((bytes >= MIN_RATELIMIT_BYTES)) || die "--ratelimit '$spec' is below the minimum of 10k"
}

# Sets PROXY_SCHEME, PROXY_HOST, PROXY_PORT.
parse_proxy() {
    local url=$1
    if [[ $url =~ ^(http|socks5)://(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?):([0-9]{1,5})$ ]]; then
        PROXY_SCHEME=${BASH_REMATCH[1]}
        PROXY_HOST=${BASH_REMATCH[2]}
        PROXY_HOST=${PROXY_HOST#[}
        PROXY_HOST=${PROXY_HOST%]}
        PROXY_PORT=$((10#${BASH_REMATCH[4]}))
        ((PROXY_PORT >= 1 && PROXY_PORT <= 65535)) || die "proxy port out of range in '$url'"
    else
        die "invalid --proxy '$url' (expected http://HOST:PORT or socks5://HOST:PORT)"
    fi
}

need_value() { [[ $# -ge 2 && -n $2 ]] || die "$1 needs a value"; }

set_mode() {
    if [[ $OPT_MODE != browser && $OPT_MODE != "$1" ]]; then
        die "choose only one of --firefox, --extension, --generate-site, --list-browsers, --cache"
    fi
    OPT_MODE=$1
}

firefox_only() { OPT_FIREFOX_ONLY_FLAGS="$OPT_FIREFOX_ONLY_FLAGS $1"; }

set_cache_op() {
    [[ -z $OPT_CACHE_OP || $OPT_CACHE_OP == "$1" ]] || die "choose only one of --ls, --rm, --clear"
    OPT_CACHE_OP=$1
}

parse_args() {
    DEFAULT_LOG_DIR=$LOG_DIR
    while (($#)); do
        case $1 in
            --firefox) set_mode firefox ;;
            --extension) set_mode extension ;;
            --generate-site) need_value "$@"; set_mode site; OPT_SITE_DIR=$2; shift ;;
            --list-browsers) set_mode list ;;
            --cache) set_mode cache ;;
            -ls|--ls) set_cache_op ls ;;
            --rm) need_value "$@"; set_cache_op rm; OPT_CACHE_ID=$2; shift ;;
            --clear) set_cache_op clear ;;
            --browser) need_value "$@"; OPT_BROWSER=$2; shift ;;
            --info-page) OPT_INFO_PAGE=1 ;;
            --force) OPT_FORCE=1 ;;
            --ratelimit) need_value "$@"; OPT_RATELIMIT=$2; OPT_SET_PAGE_FLAGS=1; shift ;;
            --allow-uncapped) OPT_ALLOW_UNCAPPED=1 ;;
            --debug) OPT_DEBUG=1; OPT_SET_PAGE_FLAGS=1 ;;
            --no-debug) OPT_DEBUG=0; OPT_SET_PAGE_FLAGS=1 ;;
            --silent) OPT_SILENT=1; OPT_SET_PAGE_FLAGS=1 ;;
            --no-silent) OPT_SILENT=0; OPT_SET_PAGE_FLAGS=1 ;;
            -q|--quiet) OPT_ASSUME_YES=1; firefox_only "$1" ;;
            --keep) OPT_KEEP=1; firefox_only "$1" ;;
            --offline) OPT_OFFLINE=1; firefox_only "$1" ;;
            --proxy) need_value "$@"; OPT_PROXY=$2; firefox_only "$1"; shift ;;
            --proxy-only-webrtc) OPT_PROXY_ONLY_WEBRTC=1; firefox_only "$1" ;;
            --log-dir) need_value "$@"; LOG_DIR=$2; firefox_only "$1"; shift ;;
            --log-keep-days) need_value "$@"; OPT_LOG_KEEP_DAYS=$2; firefox_only "$1"; shift ;;
            --unsafe-logging) OPT_UNSAFE_LOGGING=1; firefox_only "$1" ;;
            --verbose) OPT_VERBOSE=1 ;;
            --dry-run) OPT_DRY_RUN=1 ;;
            -h|--help) usage; exit 0 ;;
            *) usage >&2; die "unknown option: $1" ;;
        esac
        shift
    done
    validate_ratelimit "$OPT_RATELIMIT"
    [[ $OPT_LOG_KEEP_DAYS =~ ^[0-9]{1,4}$ ]] || die "--log-keep-days must be a whole number of days"
    [[ $WATCHDOG_SECS =~ ^[0-9]{1,5}$ ]] || die "SFB_WATCHDOG_SECS must be a whole number"
    if [[ -n $OPT_PROXY ]]; then
        parse_proxy "$OPT_PROXY"
    elif ((OPT_PROXY_ONLY_WEBRTC)); then
        die "--proxy-only-webrtc needs --proxy"
    fi
    if [[ -n $OPT_FIREFOX_ONLY_FLAGS && $OPT_MODE != firefox && $OPT_MODE != extension ]]; then
        local flags=${OPT_FIREFOX_ONLY_FLAGS# } verb=works
        [[ $flags != *" "* ]] || verb=work
        die "$flags only $verb with --firefox or --extension"
    fi
    ((OPT_INFO_PAGE == 0)) || [[ $OPT_MODE == firefox ]] || die "--info-page only works with --firefox"
    ((OPT_FORCE == 0)) || [[ $OPT_MODE == site ]] || die "--force only works with --generate-site"
    if [[ -n $OPT_CACHE_OP && $OPT_MODE != cache ]]; then
        die "--ls, --rm and --clear only work with --cache"
    fi
    if [[ $OPT_MODE == cache && -z $OPT_CACHE_OP ]]; then OPT_CACHE_OP="ls"; fi
    if [[ -n $OPT_BROWSER ]]; then
        [[ $OPT_MODE == browser ]] || die "--browser can't be combined with --firefox, --extension, --generate-site, --list-browsers or --cache"
        [[ $OPT_BROWSER =~ ^[a-z]+$ ]] || die "invalid --browser '$OPT_BROWSER'"
    fi
    # Self-contained runs show every setting as it is applied.
    if [[ $OPT_MODE == firefox || $OPT_MODE == extension ]]; then OPT_VERBOSE=1; fi
    return 0
}
