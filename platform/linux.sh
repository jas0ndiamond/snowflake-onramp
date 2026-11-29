# shellcheck shell=bash
# Variables shared with lib/*.sh are set in one file, used in another.
# shellcheck disable=SC2034
# platform/linux.sh - Linux parts of snowflake.sh. Sourced after
# lib/common.sh; provides the plat_* functions the lib/*.sh files call.

plat_init() {
    # SFB_* variables are test hooks (the suite points them at a scratch
    # area). The signing key and its pin deliberately have none: nothing in
    # the environment can weaken verification. Tests set KEY_FILE/KEY_FPR
    # directly after sourcing.
    CACHE_DIR=${SFB_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/snowflake-onramp}
    DATA_DIR=${SFB_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/snowflake-onramp}
    LOG_DIR=${SFB_LOG_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/snowflake-onramp/logs}
    RUNTIME_DIR=${SFB_RUNTIME_DIR:-${XDG_RUNTIME_DIR:-/tmp}}
    SYSTEM_POLICY=${SFB_SYSTEM_POLICY:-/etc/firefox/policies/policies.json}
    KEY_FILE=$APP_DIR/keys/mozilla-release-KEY.asc
    KEY_FPR=14F26682D0916CDD81E37B6D61B7B526D98F0353
    OS_RELEASE=${SFB_OS_RELEASE:-/etc/os-release}
    # SFB_UNAME_M / SFB_LONG_BIT: test hooks for the architecture check.
    MACHINE=${SFB_UNAME_M:-$(uname -m)}
    LONG_BIT=${SFB_LONG_BIT:-$(getconf LONG_BIT 2>/dev/null || echo 64)}
    FF_PLATFORM=$(linux_firefox_platform)
}

# plat_old_folders - "OLD|NEW" for each folder still under the project's old
# name (snowflake-browser), to be moved once. Folders a test hook redirects
# are left alone.
plat_old_folders() {
    [[ -n ${SFB_CACHE_DIR:-} ]] || echo "${XDG_CACHE_HOME:-$HOME/.cache}/snowflake-browser|$CACHE_DIR"
    [[ -n ${SFB_DATA_DIR:-} ]] || echo "${XDG_DATA_HOME:-$HOME/.local/share}/snowflake-browser|$DATA_DIR"
    [[ -n ${SFB_LOG_DIR:-} ]] || echo "${XDG_STATE_HOME:-$HOME/.local/state}/snowflake-browser|${XDG_STATE_HOME:-$HOME/.local/state}/snowflake-onramp"
}

# --- dependencies ---------------------------------------------------------------------------

# Prints the package manager for this distribution, or nothing.
linux_pkg_manager() {
    local id="" like=""
    if [[ -r $OS_RELEASE ]]; then
        id=$(sed -n 's/^ID=//p' "$OS_RELEASE" | tr -d '"')
        like=$(sed -n 's/^ID_LIKE=//p' "$OS_RELEASE" | tr -d '"')
    fi
    case " $id $like " in
        *" debian "*|*" ubuntu "*) echo apt ;;
        *" fedora "*|*" rhel "*|*" centos "*) echo dnf ;;
        *" arch "*) echo pacman ;;
        *" opensuse "*|*" suse "*|*" opensuse-tumbleweed "*|*" opensuse-leap "*) echo zypper ;;
        *" alpine "*) echo apk ;;
    esac
}

# linux_pkg_for TOOL PM - the package that provides TOOL.
linux_pkg_for() {
    case $1:$2 in
        gpg:apt|gpg:pacman|gpg:apk) echo gnupg ;;
        gpg:dnf) echo gnupg2 ;;
        gpg:zypper) echo gpg2 ;;
        sqlite3:apt|sqlite3:zypper) echo sqlite3 ;;
        sqlite3:*) echo sqlite ;;
        xz:apt) echo xz-utils ;;
        xz:*) echo xz ;;
        setsid:apk) echo util-linux-misc ;;
        setsid:*) echo util-linux ;;
        sha512sum:*|sha256sum:*|tee:*|mkfifo:*) echo coreutils ;;
        awk:apt) echo mawk ;;
        awk:*) echo gawk ;;
        *) echo "$1" ;;
    esac
}

# Mozilla's download directory for this machine, or nothing if Mozilla has
# no Linux build for it. getconf catches a 32-bit system on a 64-bit kernel
# (e.g. 32-bit Raspberry Pi OS), where uname -m still says aarch64.
linux_firefox_platform() {
    [[ $LONG_BIT == 64 ]] || return 0
    case $MACHINE in
        x86_64|amd64) echo linux-x86_64 ;;
        aarch64|arm64) echo linux-aarch64 ;;
    esac
}

# plat_deps MODE - checks what MODE needs; lists anything missing and exits.
# Installs nothing and suggests no install command: the person installs
# the packages their own way.
plat_deps() {
    local tools tool missing="" pm pkgs="" p
    case $1 in
        browser|list|site) return 0 ;;
        firefox) tools="curl jq gpg sha512sum tar xz sqlite3 perl tee mkfifo setsid awk" ;;
        extension) tools="curl jq gpg sha512sum sha256sum tar xz perl tee mkfifo setsid awk" ;;
    esac
    if [[ -z $FF_PLATFORM ]]; then
        say "a separate Firefox needs a 64-bit Intel/AMD or ARM system; this one is $MACHINE, $LONG_BIT-bit."
        say "Nothing was changed on your computer. Run without --firefox/--extension to use your own browser."
        exit 1
    fi
    detail "Firefox build: $FF_PLATFORM"
    for tool in $tools; do
        command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"
    done
    [[ -n $missing ]] || return 0
    pm=$(linux_pkg_manager)
    for tool in $missing; do
        p=$(linux_pkg_for "$tool" "$pm")
        case " $pkgs " in *" $p "*) ;; *) pkgs="$pkgs $p" ;; esac
    done
    say "a separate Firefox needs some programs that aren't installed:$missing"
    if [[ -n $pm ]]; then
        say "On this system they come in these packages:$pkgs"
    else
        say "Look for these packages in your system's software manager:$pkgs"
    fi
    say "Install them, then run this again. Nothing was changed on your computer."
    say "(Or run without --firefox/--extension to use your own browser, which needs none of this.)"
    exit 1
}

plat_policy_check() {
    # A system-wide policies.json replaces the bundled one entirely on Linux,
    # which would drop the lockdown (doc/FINDINGS.md, "Enterprise policies").
    [[ ! -e $SYSTEM_POLICY ]] || die "$SYSTEM_POLICY exists and would override this launcher's Firefox settings; refusing to run. Remove it, or run without --firefox to use your own browser."
    [[ -r $KEY_FILE ]] || die "signing key not found: $KEY_FILE"
}

# --- Firefox download and verification -------------------------------------------------------

plat_firefox_bin() { printf '%s\n' "$CACHE_DIR/firefox/$1/firefox/firefox"; }
plat_dist_dir() { printf '%s\n' "$CACHE_DIR/firefox/$1/firefox/distribution"; }

# primary_fprs HOMEDIR - prints the fingerprint of each primary key.
primary_fprs() {
    gpg --homedir "$1" --batch --with-colons --list-keys 2>/dev/null \
        | awk -F: '$1=="pub"{p=1; next} $1=="fpr" && p {print $10; p=0}'
}

# verify_release DIR VERSION
# DIR holds firefox-VERSION.tar.xz, SHA512SUMS and SHA512SUMS.asc, and
# optionally KEY, Mozilla's current copy of the release key. Succeeds only
# if SHA512SUMS carries a good signature made by the pinned primary key (or
# one of its subkeys) and the tarball hash matches it.
# KEY is merged into the bundled key, so a signing subkey added since the
# bundled copy was made is accepted. That is safe because gpg only accepts
# a subkey bound by the pinned primary key, and a merge can't remove the
# revocations the bundled copy has (doc/FINDINGS.md, "Release tarball
# signing"). Of KEY, only the pinned key is used.
# Runs in a subshell so its EXIT trap cleans up the temporary keyrings.
verify_release() (
    dir=$1 ver=$2
    tarball="firefox-${ver}.tar.xz"
    relpath="$FF_PLATFORM/en-US/${tarball}"

    gnupg=$(mktemp -d "${TMPDIR:-/tmp}/sfb-gnupg.XXXXXXXX")
    fresh=$gnupg/fresh
    # shellcheck disable=SC2064  # expand now: the trap must remove this dir
    trap "gpgconf --homedir '$fresh' --kill all 2>/dev/null; gpgconf --homedir '$gnupg' --kill all 2>/dev/null; rm -rf -- '$gnupg'" EXIT
    gpg --homedir "$gnupg" --batch --quiet --import "$KEY_FILE" 2>/dev/null \
        || { warn "could not import signing key $KEY_FILE"; return 1; }
    imported=$(primary_fprs "$gnupg")
    [[ $imported == "$KEY_FPR" ]] \
        || { warn "key file $KEY_FILE must hold exactly the pinned key $KEY_FPR; it holds: ${imported:-nothing}"; return 1; }

    if [[ -s $dir/KEY ]]; then
        mkdir -m 700 "$fresh"
        # A partial import is fine: what counts is whether the pinned key is in.
        gpg --homedir "$fresh" --batch --quiet --import "$dir/KEY" 2>/dev/null || :
        if primary_fprs "$fresh" | grep -qxF -- "$KEY_FPR"; then
            gpg --homedir "$fresh" --batch --export "$KEY_FPR" 2>/dev/null \
                | gpg --homedir "$gnupg" --batch --quiet --import 2>/dev/null \
                || warn "could not merge Mozilla's current release key; using the bundled copy"
            [[ $(primary_fprs "$gnupg") == "$KEY_FPR" ]] \
                || { warn "keyring holds keys other than the pinned $KEY_FPR after the merge"; return 1; }
        else
            warn "downloaded KEY doesn't hold the pinned key $KEY_FPR; using the bundled copy"
        fi
    fi

    status=$(gpg --homedir "$gnupg" --batch --status-fd 1 \
        --verify "$dir/SHA512SUMS.asc" "$dir/SHA512SUMS" 2>/dev/null) \
        || { warn "SHA512SUMS signature did not verify"; return 1; }
    # GOODSIG is absent for expired/revoked keys; VALIDSIG's last field is the
    # primary key fingerprint, so subkey rotation keeps working.
    grep -q '^\[GNUPG:\] GOODSIG ' <<<"$status" \
        || { warn "no GOODSIG for SHA512SUMS"; return 1; }
    grep -qE "^\[GNUPG:\] VALIDSIG .* ${KEY_FPR}\$" <<<"$status" \
        || { warn "SHA512SUMS not signed by pinned key $KEY_FPR"; return 1; }

    lines=$(awk -v p="$relpath" '$2==p' "$dir/SHA512SUMS")
    [[ $(wc -l <<<"$lines") -eq 1 && $lines =~ ^([0-9a-f]{128})\ \  ]] \
        || { warn "SHA512SUMS has no single valid entry for $relpath"; return 1; }
    expected=${BASH_REMATCH[1]}
    actual=$(sha512sum "$dir/$tarball" | awk '{print $1}')
    [[ $actual == "$expected" ]] || { warn "SHA512 mismatch for $tarball"; return 1; }
)

# Runs in a subshell so its EXIT trap removes the download directory.
plat_install_firefox() (
    ver=$1 base="$RELEASES_URL/$1"
    mkdir -p "$CACHE_DIR/firefox"
    tmp=$(mktemp -d "$CACHE_DIR/firefox/.download.XXXXXXXX")
    # shellcheck disable=SC2064  # expand now: the trap must remove this dir
    trap "chmod -R u+w -- '$tmp' 2>/dev/null; rm -rf -- '$tmp'" EXIT

    fetch --max-time 60 -o "$tmp/SHA512SUMS" "$base/SHA512SUMS" || { warn "download failed: SHA512SUMS"; return 1; }
    fetch --max-time 60 -o "$tmp/SHA512SUMS.asc" "$base/SHA512SUMS.asc" || { warn "download failed: SHA512SUMS.asc"; return 1; }
    fetch --max-time 1800 -o "$tmp/firefox-$ver.tar.xz" "$base/$FF_PLATFORM/en-US/firefox-$ver.tar.xz" \
        || { warn "download failed: firefox-$ver.tar.xz"; return 1; }
    # Optional: lets a signing subkey newer than keys/ verify (verify_release).
    fetch --max-time 60 -o "$tmp/KEY" "$base/KEY" 2>/dev/null \
        || { rm -f -- "$tmp/KEY"; detail "could not download Mozilla's current release key; using the bundled copy"; }

    verify_release "$tmp" "$ver" || { warn "verification FAILED for Firefox $ver; download discarded"; return 1; }
    detail "verified Firefox $ver (signature by $KEY_FPR, SHA512 match)"

    mkdir "$tmp/root"
    tar -xJf "$tmp/firefox-$ver.tar.xz" -C "$tmp/root" || { warn "extracting Firefox $ver failed"; return 1; }
    [[ -x $tmp/root/firefox/firefox ]] || { warn "tarball has no firefox/firefox"; return 1; }
    install_policies "$tmp/root/firefox/distribution"
    # Read-only install. The top directory stays writable until after the
    # move: renaming a directory to a new parent needs write access to it.
    chmod -R a-w "$tmp/root"
    chmod u+w "$tmp/root"
    # Same filesystem, so this rename is atomic. If a concurrent run won the
    # race, the target already exists and we keep its copy.
    if mv -T -- "$tmp/root" "$CACHE_DIR/firefox/$ver" 2>/dev/null; then
        chmod a-w "$CACHE_DIR/firefox/$ver"
    else
        [[ -x $(plat_firefox_bin "$ver") ]] || { warn "could not move Firefox $ver into the cache"; return 1; }
    fi
)

# plat_launch_firefox OUT URL... - starts Firefox with a tab per non-empty
# URL, writing its output to OUT; sets FF_PID.
plat_launch_firefox() {
    # The console MOZ_LOG module carries the page's console.log output,
    # timestamped (doc/FINDINGS.md, "Logs").
    # setsid: own process group, so cleanup can stop every Firefox process.
    # (A background job of a non-interactive shell is not a group leader, so
    # setsid execs in place and $! is Firefox's PID and process group ID.)
    # MOZ_CRASHREPORTER_DISABLE: otherwise Firefox's crash helper keeps Glean
    # state in the shared ~/.mozilla/firefox/Crash Reports (outside the
    # profile) and sends crash pings (doc/FINDINGS.md, "Crash reporter").
    MOZ_CRASHREPORTER_DISABLE=1 MOZ_LOG="timestamp,console:4" setsid "$FIREFOX" --no-remote --new-instance \
        --profile "$PROFILE_DIR" "${@:2}" >"$1" 2>&1 &
    FF_PID=$!
}

# --- browsers -------------------------------------------------------------------------------

# id|Name|binaries|desktop file ids. Tor Browser (no WebRTC) and Microsoft Edge
# (not used, by project decision) are listed only so they can be recognised
# as a default that won't be used.
linux_browser_table() {
    cat <<'EOF'
firefox|Firefox|firefox firefox-esr|firefox.desktop firefox-esr.desktop org.mozilla.firefox.desktop firefox_firefox.desktop
chrome|Google Chrome|google-chrome google-chrome-stable|google-chrome.desktop com.google.Chrome.desktop
edge|Microsoft Edge|microsoft-edge microsoft-edge-stable|microsoft-edge.desktop com.microsoft.Edge.desktop
brave|Brave|brave-browser brave|brave-browser.desktop com.brave.Browser.desktop brave_brave.desktop
vivaldi|Vivaldi|vivaldi vivaldi-stable|vivaldi-stable.desktop com.vivaldi.Vivaldi.desktop
opera|Opera|opera|opera.desktop com.opera.Opera.desktop opera_opera.desktop
chromium|Chromium|chromium chromium-browser|chromium.desktop chromium-browser.desktop org.chromium.Chromium.desktop chromium_chromium.desktop
tor|Tor Browser|torbrowser-launcher|torbrowser.desktop org.torproject.torbrowser-launcher.desktop torbrowser-launcher.desktop
EOF
}

# Names --browser accepts. Tor Browser (can't run Snowflake) and Microsoft
# Edge (not used, by project decision) are detected only to say so.
plat_browser_ids() { linux_browser_table | cut -d'|' -f1 | grep -vxE 'tor|edge'; }

# Prints the full path of a .desktop file id, searching the XDG data dirs.
linux_find_desktop() {
    local d IFS=:
    for d in "${XDG_DATA_HOME:-$HOME/.local/share}" ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
        if [[ -f $d/applications/$1 ]]; then
            printf '%s\n' "$d/applications/$1"
            return 0
        fi
    done
    return 1
}

plat_detect_browsers() {
    local id name bins desktops b f target
    while IFS='|' read -r id name bins desktops; do
        [[ $id == tor || $id == edge ]] && continue
        target=""
        for b in $bins; do
            if b=$(command -v "$b" 2>/dev/null); then target="bin:$b"; break; fi
        done
        if [[ -z $target ]]; then
            for f in $desktops; do
                if f=$(linux_find_desktop "$f"); then target="desktop:$f"; break; fi
            done
        fi
        [[ -z $target ]] || printf '%s|%s|%s\n' "$id" "$name" "$target"
    done < <(linux_browser_table)
}

# Maps a .desktop id or binary name to a browser id (or unsupported:Name).
linux_browser_id_for() {
    local key=$1 id name bins desktops w
    while IFS='|' read -r id name bins desktops; do
        for w in $bins $desktops; do
            if [[ $w == "$key" ]]; then
                if [[ $id == tor || $id == edge ]]; then echo "unsupported:$name"; else echo "$id"; fi
                return 0
            fi
        done
    done < <(linux_browser_table)
    return 1
}

plat_default_browser() {
    local desk bin
    command -v xdg-settings >/dev/null 2>&1 || return 0
    desk=$(xdg-settings get default-web-browser 2>/dev/null) || return 0
    [[ -n $desk ]] || return 0
    linux_browser_id_for "$desk" && return 0
    # e.g. Debian's debian-sensible-browser.desktop: follow x-www-browser.
    if bin=$(command -v x-www-browser 2>/dev/null); then
        bin=$(readlink -f -- "$bin" 2>/dev/null) && linux_browser_id_for "${bin##*/}" && return 0
    fi
    return 0
}

# plat_open_browser ID TARGET URL - opens URL, detached from this terminal.
plat_open_browser() {
    local target=$2 url=$3 f
    case $target in
        bin:*)
            detached "${target#bin:}" "$url" ;;
        desktop:*)
            f=${target#desktop:}
            if command -v gio >/dev/null 2>&1; then detached gio launch "$f" "$url"
            elif command -v gtk-launch >/dev/null 2>&1; then detached gtk-launch "$(basename -- "$f")" "$url"
            elif command -v xdg-open >/dev/null 2>&1; then detached xdg-open "$url"
            else return 1; fi ;;
        *) return 1 ;;
    esac
}

# Runs a command in its own session with no terminal, so closing the
# terminal doesn't close the browser.
detached() {
    if command -v setsid >/dev/null 2>&1; then
        setsid "$@" </dev/null >/dev/null 2>&1 &
    else
        nohup "$@" </dev/null >/dev/null 2>&1 &
    fi
}
