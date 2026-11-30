# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/browser.sh - the default-browser mode and --list-browsers.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- mode: default browser ------------------------------------------------------------------

# Detected browsers come from plat_detect_browsers as lines "id|Name|target".
browser_field() { awk -F'|' -v id="$2" -v f="$3" '$1 == id { print $f; exit }' <<<"$1"; }

mode_list_browsers() {
    local list def
    list=$(plat_detect_browsers)
    def=$(plat_default_browser)
    if [[ -z $list ]]; then
        say "no supported browser found. Use --firefox to download a separate Firefox."
        return 0
    fi
    say "browsers found (id, name):"
    awk -F'|' -v def="$def" '{ printf "  %-9s %s%s\n", $1, $2, ($1 == def ? "  (default)" : "") }' <<<"$list" >&2
    case $def in
        unsupported:*) say "your default browser, ${def#unsupported:}, isn't used for Snowflake." ;;
        "") say "your default browser could not be determined." ;;
    esac
}

# Prints the id to use, following --browser, the default, then preference.
choose_browser() {
    local list=$1 def=$2 id
    if [[ -n $OPT_BROWSER ]]; then
        [[ -n $(browser_field "$list" "$OPT_BROWSER" 1) ]] \
            || die "browser '$OPT_BROWSER' was not found. Run with --list-browsers to see what is installed."
        printf '%s\n' "$OPT_BROWSER"
        return 0
    fi
    if [[ -n $def && $def != unsupported:* && -n $(browser_field "$list" "$def" 1) ]]; then
        printf '%s\n' "$def"
        return 0
    fi
    for id in $BROWSER_PREFERENCE; do
        if [[ -n $(browser_field "$list" "$id" 1) ]]; then
            printf '%s\n' "$id"
            return 0
        fi
    done
    return 1
}

mode_browser() {
    local list def id name url why
    plat_deps browser
    url=$(badge_url)
    list=$(plat_detect_browsers)
    def=$(plat_default_browser)
    id=$(choose_browser "$list" "$def") \
        || die "no browser that can run Snowflake was found. Install Firefox or Chrome, or run again with --firefox to use a separate Firefox."
    name=$(browser_field "$list" "$id" 2)
    if [[ -n $OPT_BROWSER ]]; then
        why="(you chose it)"
    elif [[ $id == "$def" ]]; then
        why="(your default browser)"
    elif [[ $def == unsupported:* ]]; then
        why="(your default browser, ${def#unsupported:}, isn't used for Snowflake)"
    elif [[ -z $def ]]; then
        why="(couldn't tell which browser is your default)"
    else
        why="(your default browser couldn't be used)"
    fi
    say "opening the Snowflake page in $name $why:"
    say "  $url"
    if ((OPT_DRY_RUN)); then
        printf 'browser: %s\nurl:     %s\n' "$id" "$url"
        return 0
    fi
    plat_open_browser "$id" "$(browser_field "$list" "$id" 3)" "$url" \
        || die "could not open $name. Open this address in a browser yourself: $url"
    say ""
    say "- Click the \"Enabled\" switch on the page to start helping. A bug in Tor's page makes"
    say "  it forget this whenever the page loads: switch it on again after each reload."
    say "- Keep that tab open, in its own window, not minimised. Closing it stops your Snowflake."
    say "- Keep the computer awake. Sleep, hibernation or shutting down stops your Snowflake,"
    say "  and it doesn't start again by itself: open the page again afterwards."
    if [[ $OPT_RATELIMIT == off ]]; then
        warn "no bandwidth cap (--ratelimit off)."
    else
        say "- Bandwidth: $(cap_text)"
    fi
    say "- The page reloads itself every 24 hours to get updates, and that turns it off (the"
    say "  same bug): check the switch daily and turn it on again. For a Snowflake that turns"
    say "  itself back on, use --firefox."
    say "You can close this window now; the browser keeps running Snowflake."
}
