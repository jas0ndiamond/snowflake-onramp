# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/firefox.sh - the separate Firefox: latest version, asking before a download,
# install, policies and pruning (platform/*.sh downloads and verifies).
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- separate Firefox: download, cache --------------------------------------------------------

latest_version() {
    local v tmp
    tmp=$(mktemp "$RUNTIME_DIR/sfb-versions.XXXXXXXX") || return 1
    if ! fetch --max-time 30 -o "$tmp" "$VERSIONS_URL"; then rm -f -- "$tmp"; return 1; fi
    v=$(json_get "$tmp" LATEST_FIREFOX_VERSION)
    rm -f -- "$tmp"
    [[ $v =~ $VERSION_RE ]] || { warn "unexpected version string from Mozilla: '$v'"; return 1; }
    printf '%s\n' "$v"
}

newest_cached_version() {
    local d v best=""
    [[ -d $CACHE_DIR/firefox ]] || return 1
    for d in "$CACHE_DIR"/firefox/*/; do
        [[ -d $d ]] || continue
        v=$(basename -- "$d")
        [[ $v =~ $VERSION_RE && -x $(plat_firefox_bin "$v") ]] || continue
        best="$best$v"$'\n'
    done
    [[ -n $best ]] || return 1
    printf '%s' "$best" | sort_versions | tail -n 1
}

# Comma-separated top-level policy names from lib/policies.json.
policy_names() {
    if command -v jq >/dev/null 2>&1; then
        jq -r '.policies | keys | join(", ")' "$APP_DIR/lib/policies.json"
    else
        perl -MJSON::PP -e 'local $/; open my $f, "<", shift or exit 1;
            my $p = JSON::PP->new->decode(<$f>)->{policies}; print join(", ", sort keys %$p), "\n"' \
            "$APP_DIR/lib/policies.json"
    fi
}

# install_policies DISTDIR - copies lib/policies.json into an install's
# distribution directory if it differs. Installs are kept read-only.
install_policies() {
    local dist=$1 parent
    parent=$(dirname -- "$dist")
    if [[ -f $dist/policies.json ]] && cmp -s "$APP_DIR/lib/policies.json" "$dist/policies.json"; then
        detail "policies: up to date ($(policy_names))"
        return 0
    fi
    chmod u+w "$parent"
    [[ ! -d $dist ]] || chmod u+w "$dist"
    mkdir -p "$dist"
    [[ ! -f $dist/policies.json ]] || chmod u+w "$dist/policies.json"
    cp -- "$APP_DIR/lib/policies.json" "$dist/policies.json"
    chmod a-w "$dist/policies.json" "$dist" "$parent"
    detail "policies: installed into $dist ($(policy_names))"
}

# prune_firefox_cache - keeps the newest KEEP_FIREFOX_VERSIONS cached
# versions and removes older ones. Run only after a download succeeds, so
# the cache grows to the limit and a 7th download removes the oldest.
# Removing a version in use (another Snowflake still running from it) may
# fail on some systems; that's a warning, not an error, since the download
# this run needs has already succeeded.
prune_firefox_cache() {
    local keep_list v d
    keep_list=$(for d in "$CACHE_DIR"/firefox/*/; do
        [[ -d $d ]] || continue
        v=$(basename -- "$d"); [[ $v =~ $VERSION_RE ]] && echo "$v"
    done | sort_versions | tail -n "$KEEP_FIREFOX_VERSIONS")
    for d in "$CACHE_DIR"/firefox/*/; do
        [[ -d $d ]] || continue
        v=$(basename -- "$d")
        [[ $v =~ $VERSION_RE ]] || continue
        grep -qxF -- "$v" <<<"$keep_list" && continue
        say "removing the oldest downloaded Firefox, $v (keeping $KEEP_FIREFOX_VERSIONS)"
        remove_firefox_dir "$CACHE_DIR/firefox/$v" \
            || warn "could not remove Firefox $v ($CACHE_DIR/firefox/$v); --cache --rm $v removes it later"
    done
}

# confirm QUESTION - asks a yes/no question on the terminal. Succeeds on
# yes. -q/--quiet answers yes. Returns 1 on no (or end of input), 2 if there
# is no terminal to ask on (SFB_ASSUME_TTY: test hook, reads stdin anyway).
confirm() {
    local answer
    if ((OPT_ASSUME_YES)); then
        detail "$1 yes (-q)"
        return 0
    fi
    [[ -t 0 || -n ${SFB_ASSUME_TTY:-} ]] || return 2
    while :; do
        printf 'Snowflake: %s [y/n] ' "$1" >&2
        read -r answer || { printf '\n' >&2; return 1; }
        case $answer in
            [yY]|[yY][eE][sS]) return 0 ;;
            [nN]|[nN][oO]) return 1 ;;
        esac
        say "Please type y (yes) or n (no), then press Enter."
    done
}

# download_firefox VERSION CACHED - asks, then downloads and installs
# VERSION. CACHED is the newest cached version, or empty. Sets
# FIREFOX_VERSION to the version to use: VERSION, or CACHED if the answer is
# no or the install fails. Exits if there is nothing to use. (Not run in
# $(...): its exit must end the script, and its output isn't a result.)
download_firefox() {
    local ver=$1 cached=$2 rc=0 q
    if [[ -n $cached ]]; then
        q="Firefox $ver is out (you have $cached). Download it now (about 90 MB)?"
    else
        q="This needs its own copy of Firefox $ver, downloaded from Mozilla (about 90 MB). Download it now?"
    fi
    confirm "$q" || rc=$?
    if ((rc == 0)); then
        say "downloading Firefox $ver..."
        if plat_install_firefox "$ver"; then
            FIREFOX_VERSION=$ver
            prune_firefox_cache
            return 0
        fi
        [[ -n $cached ]] || die "could not download Firefox $ver, and none is cached. Check your internet connection and try again."
        warn "could not install Firefox $ver; using the cached Firefox $cached"
    elif [[ -n $cached ]]; then
        ((rc == 2)) && say "Firefox $ver is out; not downloading it without asking (no terminal to ask in; -q downloads without asking)."
        say "Using the Firefox already downloaded, $cached."
    else
        if ((rc == 2)); then
            say "Firefox needs downloading (about 90 MB), and there is no terminal to ask in."
            say "Run this in a terminal, or add -q to download without asking."
        else
            say "Nothing was downloaded, and there is no Firefox downloaded earlier to use instead, so this can't start."
            say "To go ahead, run this again and answer y."
            say "Or run it without --firefox and --extension to use your own browser, which needs no download."
        fi
        say "Nothing was changed on your computer."
        exit 1
    fi
    FIREFOX_VERSION=$cached
}

# Sets FIREFOX and FIREFOX_VERSION.
resolve_firefox() {
    local ver="" cached=""
    if ((OPT_OFFLINE)); then
        ver=$(newest_cached_version) || die "--offline: no cached Firefox in $CACHE_DIR/firefox"
        detail "--offline: using cached Firefox $ver"
    elif detail "checking the latest Firefox release" && ver=$(latest_version); then
        if [[ -x $(plat_firefox_bin "$ver") ]]; then
            detail "latest Firefox is $ver (already downloaded and verified)"
        else
            cached=$(newest_cached_version) || cached=""
            download_firefox "$ver" "$cached"
            ver=$FIREFOX_VERSION
        fi
    else
        warn "could not check the latest Firefox version; using the newest cached version"
        ver=$(newest_cached_version) || die "could not reach Mozilla to download Firefox, and none is cached. Check your internet connection and try again."
    fi
    install_policies "$(plat_dist_dir "$ver")"
    FIREFOX=$(plat_firefox_bin "$ver")
    FIREFOX_VERSION=$ver
}
