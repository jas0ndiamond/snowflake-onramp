# shellcheck shell=bash
# Variables shared between lib/*.sh and platform/*.sh are set in one file,
# used in another.
# shellcheck disable=SC2034
# lib/launch.sh - logging, redaction, watchdog, launch, cleanup and --firefox mode.
# Sourced by lib/common.sh; bash 3.2-safe like the rest (see there).

# --- logging --------------------------------------------------------------------------------

prune_logs() {
    [[ -d $LOG_DIR ]] || return 0
    find "$LOG_DIR" -maxdepth 1 -type f -name 'snowflake-*.log' -mtime "+$OPT_LOG_KEEP_DAYS" -delete
}

# Applies lib/redact.rules to stdin, line-buffered.
redact_stream() {
    perl -e '
        $| = 1;
        my @rules;
        open my $r, "<", $ARGV[0] or die "cannot read $ARGV[0]\n";
        while (<$r>) {
            chomp;
            next if /^\s*(#|$)/;
            my ($re, $rep) = split /\t/, $_, 2;
            push @rules, [qr/$re/, $rep];
        }
        close $r;
        while (my $line = <STDIN>) {
            for my $rule (@rules) {
                my ($re, $rep) = @$rule;
                $line =~ s{$re}{
                    my @c = (undef, $1, $2, $3, $4, $5, $6, $7, $8, $9);
                    (my $o = $rep) =~ s/\$(\d)/defined $c[$1] ? $c[$1] : ""/ge;
                    $o
                }ge;
            }
            print $line;
        }' "$APP_DIR/lib/redact.rules"
}

# Reads Firefox output on stdin, writes the (redacted) log file and shows
# the Snowflake lines on the terminal as "HH:MM:SS message".
log_pipeline() {
    local log=$1
    if ((OPT_UNSAFE_LOGGING)); then cat; else redact_stream; fi \
        | tee -a -- "$log" \
        | perl -ne 'BEGIN { $| = 1 } next unless /Snowflake:|NAT type/;
            s/^\S+ (\d\d:\d\d:\d\d)\.\d+ UTC - .*?console log: "(.*)"\s*$/$1 $2\n/;
            print STDERR $_'
}

watchdog() {
    local log=$1 waited=0
    while ((waited < WATCHDOG_SECS)); do
        sleep 1
        waited=$((waited + 1))
        grep -q 'Snowflake: Starting snowflake' "$log" 2>/dev/null && return 0
        if grep -q 'Snowflake: Currently not active' "$log" 2>/dev/null; then
            warn "the page says 'Currently not active': consent was not picked up. Click the Enabled switch on the page, and see doc/MANUAL.md (Troubleshooting)."
            return 0
        fi
    done
    warn "no 'Starting snowflake' after ${WATCHDOG_SECS}s. Check the window and the log; see doc/MANUAL.md (Troubleshooting)."
}

# --- lifecycle ------------------------------------------------------------------------------

cleanup() {
    local rc=$?
    [[ -z $WATCHDOG_PID ]] || kill "$WATCHDOG_PID" 2>/dev/null || true
    # Firefox runs in its own process group (see plat_launch_firefox); stop
    # the whole group so no child keeps the profile or the log FIFO in use.
    if [[ -n $FF_PID ]]; then
        stop_group TERM
        local tries=0
        # Up to 10 s for a clean shutdown before SIGKILL.
        while group_alive && ((tries < 40)); do sleep 0.25; tries=$((tries + 1)); done
        group_alive && stop_group KILL
        wait "$FF_PID" 2>/dev/null || true
    fi
    # The logger ends at EOF on the FIFO once every writer has exited.
    [[ -z $LOGGER_PID ]] || wait "$LOGGER_PID" 2>/dev/null || true
    [[ -z $RUN_TMP || ! -d $RUN_TMP ]] || rm -rf -- "$RUN_TMP"
    if ((PROFILE_IS_TEMP)) && [[ -n $PROFILE_DIR && -d $PROFILE_DIR \
        && $PROFILE_DIR == "$RUNTIME_DIR"/snowflake-ff.* ]]; then
        rm -rf -- "$PROFILE_DIR"
    elif [[ -n $PROFILE_DIR && -d $PROFILE_DIR ]]; then
        say "profile kept: $PROFILE_DIR"
    fi
    return "$rc"
}

stop_group() { kill -s "$1" -- "-$FF_PID" 2>/dev/null || kill -s "$1" "$FF_PID" 2>/dev/null || true; }
group_alive() { kill -0 -- "-$FF_PID" 2>/dev/null; }

on_signal() {
    local sig=$1
    trap - EXIT
    cleanup || true
    trap - "$sig"
    kill -s "$sig" "$$"
}

# launch URL NOTES_URL - opens the notes tab and URL (empty for --extension).
launch() {
    local url=$1 notes=$2 log rc
    log="$LOG_DIR/snowflake-$(date +%Y%m%d-%H%M%S)-$$.log"
    if ((OPT_DRY_RUN)); then
        printf 'firefox: %s (%s)\nprofile: %s\nurl:     %s\nnotes:   %s\nlog:     %s\n' \
            "$FIREFOX" "$FIREFOX_VERSION" "$PROFILE_DIR" "$url" "$notes" "$log"
        return 0
    fi
    mkdir -p "$LOG_DIR"
    prune_logs
    : >"$log"

    RUN_TMP=$(mktemp -d "$RUNTIME_DIR/snowflake-run.XXXXXXXX")
    mkfifo "$RUN_TMP/out"
    log_pipeline "$log" <"$RUN_TMP/out" &
    LOGGER_PID=$!

    if ((OPT_UNSAFE_LOGGING)); then
        warn "--unsafe-logging: log is NOT redacted and will contain users' IP addresses"
    else
        detail "log: $log (users' IPs and SDP redacted; kept $OPT_LOG_KEEP_DAYS days)"
    fi
    if [[ $OPT_MODE == extension ]]; then
        say "starting Firefox $FIREFOX_VERSION with the Snowflake extension $EXT_VERSION (no bandwidth cap)"
        say "Firefox shows the extension's \"Thank you for installing\" page. Snowflake is already"
        say "on (this launcher gave consent for you); the page explains what is shared. No click needed."
    else
        say "starting Firefox $FIREFOX_VERSION: $url"
        if [[ $OPT_RATELIMIT == off ]]; then
            warn "no bandwidth cap (--ratelimit off --allow-uncapped)"
        else
            detail "cap: ratelimit=$OPT_RATELIMIT (upload+download combined)"
        fi
    fi
    detail "crash reporter off, page console logging on"
    say "Keep the Firefox window open; closing it stops your Snowflake."
    say "Keep the computer awake: sleep or hibernation stops it, and it doesn't restart by itself."
    say "Firefox opens a notes tab with the bandwidth figures and how to keep it running."
    # --extension has no page URL: the extension opens its own tab.
    if [[ -n $url ]]; then
        plat_launch_firefox "$RUN_TMP/out" "$notes" "$url"
    else
        plat_launch_firefox "$RUN_TMP/out" "$notes"
    fi

    watchdog "$log" &
    WATCHDOG_PID=$!

    rc=0
    wait "$FF_PID" || rc=$?
    # Firefox's main process has exited; stop any stragglers in its group.
    if group_alive; then stop_group TERM; sleep 1; group_alive && stop_group KILL; fi
    FF_PID=""
    wait "$LOGGER_PID" 2>/dev/null || true
    LOGGER_PID=""
    say "Firefox exited with status $rc"
    return "$rc"
}

mode_firefox() {
    local url
    plat_deps "$OPT_MODE"
    plat_policy_check
    [[ -r $APP_DIR/lib/policies.json && -r $APP_DIR/lib/user.js && -r $APP_DIR/lib/redact.rules ]] \
        || die "lib/ files missing next to the script"
    detail "preflight ok"
    if [[ $OPT_MODE == extension && $OPT_SET_PAGE_FLAGS == 1 ]]; then
        warn "--ratelimit, --debug and --silent are not supported by the extension and are ignored"
    fi
    trap cleanup EXIT
    trap 'on_signal INT' INT
    trap 'on_signal TERM' TERM
    resolve_firefox
    [[ $OPT_MODE != extension ]] || resolve_extension
    make_profile
    write_prefs
    if [[ $OPT_MODE == extension ]]; then
        seed_extension
        url=""
    else
        seed_consent
        if ((OPT_INFO_PAGE)); then url=$(write_info_page); else url=$(badge_url); fi
    fi
    launch "$url" "$(write_notes_page)"
}
