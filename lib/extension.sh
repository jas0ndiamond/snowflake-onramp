# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/extension.sh - --extension: the Snowflake add-on download and checks.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- separate Firefox: the Snowflake extension (--extension) ---------------------------------

sha256_of() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
    else shasum -a 256 "$1" | awk '{print $1}'; fi
}

newest_cached_xpi() {
    local f v best=""
    for f in "$CACHE_DIR"/xpi/snowflake-*.xpi; do
        [[ -f $f && -f $f.sha256 ]] || continue
        v=${f##*/snowflake-}; v=${v%.xpi}
        [[ $v =~ $EXT_VERSION_RE ]] && best="$best$v"$'\n'
    done
    [[ -n $best ]] || return 1
    printf '%s' "$best" | sort_versions | tail -n 1
}

# verify_xpi FILE HASHFILE - the cached hash came from AMO over HTTPS.
verify_xpi() {
    local want
    want=$(cat -- "$2") || return 1
    [[ $want =~ ^[0-9a-f]{64}$ && $(sha256_of "$1") == "$want" ]]
}

# Sets XPI and EXT_VERSION. Firefox itself also checks Mozilla's signature
# on the XPI when it loads it (signatures are required on release builds).
resolve_extension() {
    local meta v="" url="" hash="" xdir tmp
    xdir=$CACHE_DIR/xpi
    mkdir -p "$xdir"
    if ((OPT_OFFLINE == 0)); then
        meta=$(mktemp "$RUNTIME_DIR/sfb-amo.XXXXXXXX")
        if fetch --max-time 30 -o "$meta" "$AMO_API_URL"; then
            v=$(json_get "$meta" current_version version)
            url=$(json_get "$meta" current_version file url)
            hash=$(json_get "$meta" current_version file hash)
            [[ $(json_get "$meta" guid) == "$EXT_GUID" ]] || { rm -f -- "$meta"; die "addons.mozilla.org returned an unexpected add-on"; }
        fi
        rm -f -- "$meta"
        if [[ $v =~ $EXT_VERSION_RE && $url == https://addons.mozilla.org/* && $hash =~ ^sha256:[0-9a-f]{64}$ ]]; then
            if [[ ! -f $xdir/snowflake-$v.xpi ]]; then
                say "downloading the Snowflake extension $v..."
                tmp=$(mktemp "$xdir/.download.XXXXXXXX")
                if fetch --max-time 120 -o "$tmp" "$url" && [[ $(sha256_of "$tmp") == "${hash#sha256:}" ]]; then
                    printf '%s\n' "${hash#sha256:}" >"$xdir/snowflake-$v.xpi.sha256"
                    mv -f -- "$tmp" "$xdir/snowflake-$v.xpi"
                else
                    rm -f -- "$tmp"
                    warn "downloading or checking the extension failed; using a cached copy if there is one"
                fi
            fi
        else
            warn "could not get the latest extension version from addons.mozilla.org; using a cached copy"
        fi
    fi
    EXT_VERSION=$(newest_cached_xpi) || die "no Snowflake extension available (download failed and nothing cached)"
    XPI=$xdir/snowflake-$EXT_VERSION.xpi
    verify_xpi "$XPI" "$XPI.sha256" || die "cached extension $XPI does not match its recorded hash; delete it and try again"
    detail "extension: Snowflake $EXT_VERSION (sha256 checked; Firefox checks Mozilla's signature)"
}
