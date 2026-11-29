# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/page.sh - the badge URL, the page and notes templates, and --generate-site.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- the Snowflake page URL and the info page ---------------------------------------------

# silent=0 (the badge's default): closing while a user is connected asks
# "leave page?" (Firefox only asks after a click in the page). debug=1 adds
# SDP and broker detail to the page's console. doc/FINDINGS.md, "Badge page".
badge_url() {
    printf '%s?ratelimit=%s&silent=%s&debug=%s\n' "$BADGE_URL" "$OPT_RATELIMIT" "$OPT_SILENT" "$OPT_DEBUG"
}

html_escape() {
    local s=$1
    s=${s//&/&amp;}
    s=${s//</&lt;}
    s=${s//>/&gt;}
    s=${s//\"/&quot;}
    s=${s//\'/&#39;}
    printf '%s' "$s"
}

# Plain-language description of the cap.
cap_text() {
    local bytes
    if [[ $OPT_RATELIMIT == off ]]; then
        printf 'no cap. Your Snowflake can use as much bandwidth as a user needs.'
        return 0
    fi
    bytes=$(ratelimit_bytes "$OPT_RATELIMIT")
    awk -v b="$bytes" 'BEGIN { printf "at most %d KiB/s (about %.1f Mbit/s), upload and download combined. That is up to about %.0f GB a month if it were busy all the time; it rarely is.", b / 1024, b * 8 / 1000000, b * 86400 * 30 / 1000000000 }'
}

debug_text() {
    if ((OPT_DEBUG)); then
        printf 'Detailed logging is on: the Snowflake page writes extra technical detail to the browser console. It does not change what is shared.'
    else
        printf 'Detailed logging is off.'
    fi
}

# render_template FILE OUT KEEP [KEY VALUE]... - writes page/FILE to OUT,
# keeping only the <!--BEGIN name--> ... <!--END name--> sections whose name
# is in the space-separated KEEP list, and replacing each @@KEY@@ with the
# HTML-escaped VALUE. Sections don't nest. Mirrors Render-Template in
# lib/page.ps1; both must produce the same bytes.
render_template() {
    local file=$1 out=$2 keep=" $3 " tpl val
    shift 3
    tpl=$(awk -v keep="$keep" '
        match($0, /<!--BEGIN [a-z]+-->/) {
            name = substr($0, RSTART + 10, RLENGTH - 13)
            if (index(keep, " " name " ") == 0) skip = 1
            next
        }
        /<!--END [a-z]+-->/ { skip = 0; next }
        !skip { print }' "$APP_DIR/page/$file") || die "could not read page/$file"
    # bash 5.2 treats & in a ${var//pat/rep} replacement as the match unless
    # patsub_replacement is off; the escaped values contain &amp;.
    shopt -u patsub_replacement 2>/dev/null || true
    while (($# >= 2)); do
        val=$(html_escape "$2")
        tpl=${tpl//@@$1@@/$val}
        shift 2
    done
    printf '%s\n' "$tpl" >"$out"
}

# render_page VARIANT OUT - the info page (local) or static site page (site).
render_page() {
    case $1 in
        local|site) ;;
        *) die "render_page: unknown variant '$1'" ;;
    esac
    render_template index.html.in "$2" "$1" \
        IFRAME_SRC "$(badge_url)" CAP_TEXT "$(cap_text)" DEBUG_TEXT "$(debug_text)"
}

# Bandwidth figures for the notes page: RATE HOUR DAY MONTH, tab-separated.
# Ceilings at the cap; awk printf rounding (ties to even), as Get-Ceilings.
ceilings() {
    awk -v b="$(ratelimit_bytes "$OPT_RATELIMIT")" 'BEGIN {
        printf "%d KiB/s (about %.1f Mbit/s)\t%.0f MB\t%.1f GB\t%.0f GB\n",
            b / 1024, b * 8 / 1000000, b * 3600 / 1000000, b * 86400 / 1000000000, b * 86400 * 30 / 1000000000 }'
}

log_text() {
    if ((OPT_UNSAFE_LOGGING)); then
        printf "This run's log is NOT redacted (--unsafe-logging): the log in %s contains people's IP addresses." "$LOG_DIR"
    else
        printf "This run's log, with people's IP addresses removed, is kept for %s days in %s." "$OPT_LOG_KEEP_DAYS" "$LOG_DIR"
    fi
}

# render_notes OUT - the operating-notes tab for the separate-Firefox modes.
render_notes() {
    local out=$1 sections rate="" hour="" day="" month=""
    if [[ $OPT_MODE == extension ]]; then
        sections=extension
    elif [[ $OPT_RATELIMIT == off ]]; then
        sections="page uncapped"
    else
        sections="page capped"
        IFS=$'\t' read -r rate hour day month <<<"$(ceilings)"
    fi
    render_template notes.html.in "$out" "$sections" \
        RATE "$rate" PER_HOUR "$hour" PER_DAY "$day" PER_MONTH "$month" \
        FIREFOX_VERSION "$FIREFOX_VERSION" LOG_TEXT "$(log_text)"
}

# file:// URL for an absolute path, percent-encoding everything except
# unreserved characters and "/".
file_url() {
    # Byte-wise in the C locale, so non-ASCII paths are encoded as UTF-8 bytes.
    local LC_ALL=C path=$1 out="" c i
    for ((i = 0; i < ${#path}; i++)); do
        c=${path:i:1}
        case $c in
            [A-Za-z0-9._~/-]) out+=$c ;;
            *) out+=$(printf '%%%02X' "'$c") ;;
        esac
    done
    printf 'file://%s\n' "$out"
}

# --- mode: static site ----------------------------------------------------------------------

mode_site() {
    local dir=$OPT_SITE_DIR out tmp
    [[ -d $dir ]] || mkdir -p -- "$dir" || die "could not create $dir"
    out=$dir/index.html
    tmp=$(mktemp "$dir/.index.html.XXXXXXXX") || die "could not write to $dir"
    render_page site "$tmp" || { rm -f -- "$tmp"; die "could not generate the page"; }
    if [[ -e $out ]] && ! cmp -s "$tmp" "$out"; then
        if ((OPT_FORCE == 0)); then
            rm -f -- "$tmp"
            die "$out already exists and is different. Use --force to replace it."
        fi
    fi
    chmod 644 "$tmp"
    mv -f -- "$tmp" "$out"
    say "wrote $out"
    say "  Snowflake page: $(badge_url)"
    say "Upload index.html to your web server. It is a single file with no other"
    say "assets. See doc/MANUAL.md (Static site) for recommended server headers."
}
