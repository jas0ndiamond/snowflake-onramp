#!/usr/bin/env bash
# tools/create_site_dist.sh - builds the deployable static site: index.html
# (rendered by "snowflake.sh --generate-site", so the page has one source)
# plus a QR code of the site's URL, for posters and handouts (the page links
# qr.png for download), and optionally an Apache vhost for serving it.
#
# Usage: tools/create_site_dist.sh --url URL [--out DIR | --archive FILE]
#                  [PAGE OPTIONS] [--apache-vhost FILE [VHOST OPTIONS]]
#   --url URL      https:// address the site will be served at. A trailing
#                  "/" is added if missing, so the QR code needs no redirect.
#   --out DIR      Output directory (default: dist/ in the repository).
#                  index.html, qr.svg and qr.png in it are replaced; nothing
#                  else there is touched.
#   --archive FILE Write the three files to FILE instead of a directory,
#                  at the archive's top level, for unpacking into a docroot.
#                  The format follows the name: .tar.gz or .tgz (files owned
#                  by root, 0:0; tar -xzf FILE -C DOCROOT) or .zip (no owner
#                  stored; unzip FILE -d DOCROOT). FILE is replaced.
#   PAGE OPTIONS   --ratelimit N, --allow-uncapped, --debug, --no-debug,
#                  --silent, --no-silent, as for snowflake.sh. Unlike
#                  snowflake.sh, debug is off by default: a public page
#                  shouldn't fill visitors' consoles.
#   --apache-vhost FILE  Also write an Apache vhost for URL's host to FILE
#                  (from tools/apache-vhost.conf.in). URL must be the site
#                  root (https://HOST/), and FILE must not be inside DIR,
#                  which gets published. It is never put in the archive.
#   VHOST OPTIONS  --docroot DIR (default /var/www/HOST),
#                  --cert FILE (default /etc/ssl/cloudflare/HOST.pem),
#                  --key FILE (default /etc/ssl/cloudflare/HOST.key):
#                  absolute paths on the web server.
#
# Needs qrencode. Used by .github/workflows/pages.yml; see doc/MANUAL.md
# (Static site).
set -euo pipefail
umask 022

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly ROOT
readonly URL_RE='^https://([A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?)(:[0-9]{1,5})?(/[A-Za-z0-9._~/-]*)?$'
readonly SERVER_PATH_RE='^/[A-Za-z0-9._/-]+$'
# The line in the site page (page/index.html.in) replaced by the QR link.
readonly QR_MARKER='<!--qr-link: tools/create_site_dist.sh puts the QR code download link here-->'
readonly QR_LINK='<p class="muted share">Share this page: <a href="qr.png" download="snowflake-qr.png">download a QR code of its address (PNG)</a>, for a poster or a message.</p>'

die() { printf 'create_site_dist: ERROR: %s\n' "$*" >&2; exit 1; }
say() { printf 'create_site_dist: %s\n' "$*" >&2; }
usage() { sed -n '2,33s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; }

url="" out="" archive="" vhost="" docroot="" cert="" key=""
page_args=(--no-debug)
while (($#)); do
    case $1 in
        --url) [[ $# -ge 2 && -n $2 ]] || die "--url needs a value"; url=$2; shift ;;
        --out) [[ $# -ge 2 && -n $2 ]] || die "--out needs a value"; out=$2; shift ;;
        --archive) [[ $# -ge 2 && -n $2 ]] || die "--archive needs a value"; archive=$2; shift ;;
        --ratelimit) [[ $# -ge 2 && -n $2 ]] || die "--ratelimit needs a value"; page_args+=("$1" "$2"); shift ;;
        --allow-uncapped|--debug|--no-debug|--silent|--no-silent) page_args+=("$1") ;;
        --apache-vhost) [[ $# -ge 2 && -n $2 ]] || die "--apache-vhost needs a value"; vhost=$2; shift ;;
        --docroot) [[ $# -ge 2 && -n $2 ]] || die "--docroot needs a value"; docroot=$2; shift ;;
        --cert) [[ $# -ge 2 && -n $2 ]] || die "--cert needs a value"; cert=$2; shift ;;
        --key) [[ $# -ge 2 && -n $2 ]] || die "--key needs a value"; key=$2; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option '$1' (see --help)" ;;
    esac
    shift
done

[[ -n $url ]] || die "--url is required, e.g. --url https://USER.github.io/REPO/"
[[ $url =~ $URL_RE ]] || die "invalid --url '$url' (expected https://HOST[/PATH], letters, digits and . _ ~ / - only)"
host=${BASH_REMATCH[1]}
[[ $url == */ ]] || url+=/
format=""
if [[ -n $archive ]]; then
    [[ -z $out ]] || die "--out and --archive can't be used together"
    case $archive in
        *.tar.gz|*.tgz) format=tgz ;;
        *.zip) format=zip ;;
        *) die "--archive $archive must end in .tar.gz, .tgz or .zip" ;;
    esac
    [[ ! -d $archive ]] || die "--archive $archive is a directory"
    adir=$(cd -P -- "$(dirname -- "$archive")" 2>/dev/null && pwd) || die "directory for $archive doesn't exist"
    archive=$adir/${archive##*/}
fi
out=${out:-$ROOT/dist}
if [[ -n $vhost ]]; then
    [[ $url == "https://$host/" ]] || die "--apache-vhost needs --url to be the site root, https://$host/ (no port or path)"
    docroot=${docroot:-/var/www/$host}
    cert=${cert:-/etc/ssl/cloudflare/$host.pem}
    key=${key:-/etc/ssl/cloudflare/$host.key}
    for p in "$docroot" "$cert" "$key"; do
        [[ $p =~ $SERVER_PATH_RE && /$p/ != */../* ]] \
            || die "invalid server path '$p' (absolute, letters, digits and . _ / - only, no ..)"
    done
    docroot=${docroot%/}
elif [[ -n $docroot$cert$key ]]; then
    die "--docroot, --cert and --key only work with --apache-vhost"
fi
command -v qrencode >/dev/null 2>&1 \
    || die "qrencode isn't installed (package 'qrencode' on Debian, Ubuntu, Fedora and Homebrew). Install it, then run this again."

case $format in
    tgz) for t in tar gzip; do
            command -v "$t" >/dev/null 2>&1 || die "$t isn't installed; a .tar.gz archive needs it"
         done ;;
    zip) command -v zip >/dev/null 2>&1 \
            || die "zip isn't installed (package 'zip' on Debian, Ubuntu and Fedora). Install it, or use a .tar.gz name, then run this again." ;;
esac

if [[ -n $archive ]]; then
    # Built in a private directory, then archived; nothing else is written.
    work=$(mktemp -d) || die "could not create a temporary directory"
    trap 'rm -rf -- "$work"' EXIT
    out=$work/site
    mkdir -- "$out" || die "could not create $out"
else
    mkdir -p -- "$out" || die "could not create $out"
fi
if [[ -n $vhost && -z $archive ]]; then
    vdir=$(cd -P -- "$(dirname -- "$vhost")" 2>/dev/null && pwd) || die "directory for $vhost doesn't exist"
    odir=$(cd -P -- "$out" && pwd)
    [[ $vdir/ != "$odir"/* ]] || die "--apache-vhost $vhost is inside $out, which gets published; write it elsewhere"
    vhost=$vdir/${vhost##*/}
elif [[ -n $vhost ]]; then
    vdir=$(cd -P -- "$(dirname -- "$vhost")" 2>/dev/null && pwd) || die "directory for $vhost doesn't exist"
    vhost=$vdir/${vhost##*/}
    [[ $vhost != "$archive" ]] || die "--apache-vhost and --archive are the same file"
fi

# The page: snowflake.sh validates the options and renders it. Its own
# messages are shown only if it fails.
if ! msg=$("$ROOT/bin/snowflake.sh" --generate-site "$out" --force "${page_args[@]}" 2>&1); then
    printf '%s\n' "$msg" >&2
    die "could not generate the page"
fi

# qr_write TYPE NAME [QRENCODE ARGS] - writes $out/NAME atomically.
qr_write() {
    local type=$1 name=$2 tmp
    shift 2
    tmp=$(mktemp "$out/.$name.XXXXXXXX") || die "could not write to $out"
    if ! qrencode -l M -m 4 -t "$type" "$@" -o "$tmp" "$url"; then
        rm -f -- "$tmp"
        die "qrencode could not write $name"
    fi
    chmod 644 "$tmp"
    mv -f -- "$tmp" "$out/$name"
}
qr_write SVG qr.svg --svg-path
qr_write PNG qr.png -s 10

# add_qr_link - replaces the template's marker line with the link to qr.png,
# written atomically. Exactly one marker, or the template changed.
add_qr_link() {
    local page=$out/index.html tmp n
    n=$(grep -cxF -- "$QR_MARKER" "$page") || n=0
    [[ $n == 1 ]] || die "page/index.html.in should have exactly one QR link marker (found $n)"
    tmp=$(mktemp "$out/.index.html.XXXXXXXX") || die "could not write to $out"
    if ! { awk -v m="$QR_MARKER" -v l="$QR_LINK" '$0 == m { print l; next } { print }' "$page" >"$tmp" \
            && chmod 644 "$tmp" && mv -f -- "$tmp" "$page"; }; then
        rm -f -- "$tmp"
        die "could not add the QR link to $page"
    fi
}
add_qr_link

# write_vhost - fills the template; every value was validated above, so
# none contains a quote or other character special to Apache.
write_vhost() {
    local tpl tmp
    tpl=$(<"$ROOT/tools/apache-vhost.conf.in") || die "could not read tools/apache-vhost.conf.in"
    tpl=${tpl//@@HOST@@/$host}
    tpl=${tpl//@@DOCROOT@@/$docroot}
    tpl=${tpl//@@CERT@@/$cert}
    tpl=${tpl//@@KEY@@/$key}
    [[ $tpl != *@@* ]] || die "tools/apache-vhost.conf.in has an unknown @@ placeholder"
    tmp=$(mktemp "$vhost.XXXXXXXX") || die "could not write $vhost"
    if ! { printf '%s\n' "$tpl" >"$tmp" && chmod 644 "$tmp" && mv -f -- "$tmp" "$vhost"; }; then
        rm -f -- "$tmp"
        die "could not write $vhost"
    fi
}

# write_archive - archives the three files into $archive atomically (built
# in $work, then copied next to $archive and renamed). GNU tar and bsdtar
# (macOS) spell "owned by root" differently; COPYFILE_DISABLE stops macOS
# adding ._ metadata files; zip -X leaves out owners and other extras.
write_archive() {
    local built=$work/archive.$format tmp owner
    case $format in
        tgz)
            if tar --version 2>/dev/null | grep -q 'GNU tar'; then
                owner=(--owner=0 --group=0 --numeric-owner)
            else
                owner=(--uid 0 --gid 0)
            fi
            COPYFILE_DISABLE=1 tar -C "$out" "${owner[@]}" -czf "$built" index.html qr.svg qr.png \
                || die "tar could not write $archive" ;;
        zip)
            (cd -- "$out" && zip -q -X -D "$built" index.html qr.svg qr.png) \
                || die "zip could not write $archive" ;;
    esac
    tmp=$(mktemp "$archive.XXXXXXXX") || die "could not write $archive"
    if ! { cp -- "$built" "$tmp" && chmod 644 "$tmp" && mv -f -- "$tmp" "$archive"; }; then
        rm -f -- "$tmp"
        die "could not write $archive"
    fi
}

if [[ -n $archive ]]; then
    write_archive
    say "wrote $archive (index.html, qr.svg, qr.png)"
    if [[ $format == zip ]]; then
        say "  unpack with: unzip -o $archive -d DOCROOT"
    else
        say "  unpack with: tar -xzf $archive -C DOCROOT"
    fi
else
    say "wrote $out/index.html, qr.svg, qr.png"
fi
say "  QR code: $url"
if [[ -n $vhost ]]; then
    write_vhost
    say "wrote $vhost"
    say "  serves $docroot over HTTPS with $cert"
fi
