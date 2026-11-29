#!/usr/bin/env bash
# tools/search-engines.sh - lists every built-in search engine name in a
# Firefox install (from its bundled search-config-v2.json), and compares it
# with the "Remove" list in lib/policies.json. Run after a Firefox major
# update: new engines must be added to the list or they appear next to
# DuckDuckGo (doc/FINDINGS.md, "Search engines").
#
# Usage: tools/search-engines.sh [FIREFOX_DIR [--print]]
#   FIREFOX_DIR defaults to the newest cached Linux install.
# Exit status: 0 if the policy removes every engine except DuckDuckGo.
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
dir=${1:-}
if [[ -z $dir ]]; then
    for d in "${XDG_CACHE_HOME:-$HOME/.cache}"/snowflake-onramp/firefox/*/firefox; do
        [[ -d $d ]] && printf '%s\n' "$d"
    done | sort -t/ -k1,1 >"${TMPDIR:-/tmp}/sfb-ff-dirs.$$" || true
    dir=$(awk -F/ '{ v = $(NF-1); split(v, p, "."); printf "%06d%06d%06d %s\n", p[1], p[2], p[3], $0 }' \
        "${TMPDIR:-/tmp}/sfb-ff-dirs.$$" | sort | tail -n 1 | cut -d' ' -f2-)
    rm -f -- "${TMPDIR:-/tmp}/sfb-ff-dirs.$$"
fi
[[ -f $dir/omni.ja ]] || { echo "no Firefox install at '$dir' (need .../firefox with omni.ja)" >&2; exit 2; }
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
# The config is in browser/omni.ja (defaults/settings/main/). unzip warns
# about Mozilla's jar layout ("extra bytes") and exits non-zero, but
# extracts the file, so judge by the output instead.
unzip -p "$dir/browser/omni.ja" defaults/settings/main/search-config-v2.json >"$tmp/config.json" 2>/dev/null || true
jq -e '(.data // .) | length > 0' "$tmp/config.json" >/dev/null 2>&1 \
    || { echo "could not read search-config-v2.json from $dir/browser/omni.ja" >&2; exit 2; }
jq -r '(.data // .)[] | select(.recordType == "engine")
    | (.base.name, (.variants[]? | .name?, (.subVariants[]? | .name?)))
    | select(. != null)' "$tmp/config.json" | sort -u >"$tmp/firefox"
jq -r '.policies.SearchEngines.Remove[]' "$ROOT/lib/policies.json" | sort -u >"$tmp/policy"
[[ $(wc -l <"$tmp/firefox") -gt 10 ]] || { echo "found too few engines; config format changed?" >&2; exit 2; }
grep -vx 'DuckDuckGo' "$tmp/firefox" >"$tmp/want"
# --print: just list them (used to regenerate the policy).
if [[ ${2:-} == --print ]]; then cat "$tmp/want"; exit 0; fi
echo "Firefox engines: $(wc -l <"$tmp/firefox"); removed by policy: $(wc -l <"$tmp/policy")"
if grep -qx 'DuckDuckGo' "$tmp/policy"; then echo "ERROR: the policy removes DuckDuckGo"; exit 1; fi
missing=$(comm -23 "$tmp/want" "$tmp/policy")
if [[ -n $missing ]]; then
    echo "Not removed by the policy (add these to SearchEngines.Remove):"
    printf '  %s\n' "$missing"
    exit 1
fi
extra=$(comm -13 "$tmp/want" "$tmp/policy")
[[ -z $extra ]] || { echo "In the policy but no longer in Firefox (harmless):"; printf '  %s\n' "$extra"; }
echo "OK: every built-in engine except DuckDuckGo is removed."
