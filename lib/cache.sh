# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/cache.sh - --cache: list and remove cached Firefox versions.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- the Firefox cache (--cache) -------------------------------------------------------------
# Only Firefox versions; the extension is always the latest and not managed here.

# cached_firefox_versions - every cached Firefox version, newest first.
cached_firefox_versions() {
    local d v
    for d in "$CACHE_DIR"/firefox/*/; do
        [[ -d $d ]] || continue
        v=$(basename -- "$d")
        [[ $v =~ $VERSION_RE ]] && echo "$v"
    done | sort_versions_desc
}

# human_size PATH - disk use of PATH, e.g. "256 MB" or "312 KB".
human_size() {
    local kb
    kb=$(du -sk -- "$1" 2>/dev/null | awk '{print $1}')
    if [[ ! $kb =~ ^[0-9]+$ ]]; then echo "?"
    elif ((kb >= 1024)); then echo "$(((kb + 512) / 1024)) MB"
    else echo "$kb KB"; fi
}

# remove_firefox_dir PATH - removes a read-only cached install (or leftover).
remove_firefox_dir() {
    chmod -R u+w -- "$1" 2>/dev/null
    rm -rf -- "$1" 2>/dev/null
    [[ ! -e $1 ]]
}

mode_cache() {
    local vers v note path
    vers=$(cached_firefox_versions)
    case $OPT_CACHE_OP in
        ls)
            say "Firefox versions kept in $CACHE_DIR/firefox:"
            if [[ -z $vers ]]; then
                say "  none. The next --firefox or --extension run will ask to download one."
                return 0
            fi
            note="  (newest; used by --offline)"
            while IFS= read -r v; do
                printf '  %-12s %7s%s\n' "$v" "$(human_size "$CACHE_DIR/firefox/$v")" "$note" >&2
                note=""
            done <<<"$vers"
            ;;
        rm)
            if ! grep -qxF -- "$OPT_CACHE_ID" <<<"$vers"; then
                [[ -n $vers ]] || die "no Firefox version is cached, so there is no '$OPT_CACHE_ID' to remove."
                die "Firefox '$OPT_CACHE_ID' isn't cached. Cached: $(join_lines <<<"$vers") (see --cache --ls)."
            fi
            path=$CACHE_DIR/firefox/$OPT_CACHE_ID
            if ((OPT_DRY_RUN)); then
                say "would remove Firefox $OPT_CACHE_ID ($path)"
                return 0
            fi
            remove_firefox_dir "$path" \
                || die "could not remove Firefox $OPT_CACHE_ID ($path). If Snowflake is running from it, close it and try again."
            say "removed Firefox $OPT_CACHE_ID"
            ;;
        clear)
            if [[ ! -e $CACHE_DIR/firefox ]]; then
                say "no Firefox version is cached; nothing to remove."
                return 0
            fi
            if ((OPT_DRY_RUN)); then
                if [[ -n $vers ]]; then say "would remove $CACHE_DIR/firefox: Firefox $(join_lines <<<"$vers"), and any unfinished download"
                else say "would remove $CACHE_DIR/firefox (it holds no complete version)"; fi
                return 0
            fi
            # The whole folder, so unfinished downloads (.download.*) go too.
            remove_firefox_dir "$CACHE_DIR/firefox" \
                || die "could not remove everything in $CACHE_DIR/firefox. If Snowflake is running, close it and try again."
            if [[ -n $vers ]]; then say "removed every cached Firefox version ($(join_lines <<<"$vers"))"
            else say "removed $CACHE_DIR/firefox (it held no complete version)"; fi
            ;;
    esac
}
