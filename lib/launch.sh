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
# the Snowflake lines on the terminal as "HH:MM:SS message". When the NAT
# type becomes restricted or unrestricted (or changes), adds one line saying
# what that means; "unknown" is the value before the check finishes, so it
# isn't explained. Same text as Write-NatMeaning in lib/launch.ps1 and the
# notes page (page/notes.html.in). doc/FINDINGS.md, "NAT types a browser
# Snowflake reports".
log_pipeline() {
    local log=$1
    if ((OPT_UNSAFE_LOGGING)); then cat; else redact_stream; fi \
        | tee -a -- "$log" \
        | perl -ne 'BEGIN { $| = 1; our $last = "";
              our %meaning = (
                restricted => "Snowflake: NAT type restricted: normal for home networks. Tor only sends you users whose own network is open, so long gaps with nobody connected are expected.",
                unrestricted => "Snowflake: NAT type unrestricted: your Snowflake can help any user, including those on the strictest networks, and up to 2 at once.") }
            next unless /Snowflake:|NAT type/;
            s/^\S+ (\d\d:\d\d:\d\d)\.\d+ UTC - .*?console log: "(.*)"\s*$/$1 $2\n/;
            print STDERR $_;
            if (/NAT type: (\w+)/ && exists $meaning{$1} && $1 ne $last) {
                $last = $1;
                print STDERR "$meaning{$1}\n";
            }'
}

# watchdog LOG FROM - warns if Snowflake doesn't start within WATCHDOG_SECS,
# looking only at LOG's lines after line FROM (this Firefox start).
watchdog() {
    local log=$1 from=$2 waited=0
    while ((waited < WATCHDOG_SECS)); do
        sleep 1
        waited=$((waited + 1))
        tail -n +"$((from + 1))" -- "$log" 2>/dev/null | grep -q 'Snowflake: Starting snowflake' && return 0
        if tail -n +"$((from + 1))" -- "$log" 2>/dev/null | grep -q 'Snowflake: Currently not active'; then
            warn "the page says 'Currently not active': consent was not picked up. Click the Enabled switch on the page, and see doc/MANUAL.md (Troubleshooting)."
            return 0
        fi
    done
    warn "no 'Starting snowflake' after ${WATCHDOG_SECS}s. Check the window and the log; see doc/MANUAL.md (Troubleshooting)."
}

# turned_itself_off LOG FROM - succeeds if, after line FROM of LOG, Snowflake
# started and the page then reloaded and came back off. Tor's badge deletes
# its stored consent on every load (doc/FINDINGS.md, "The badge forgets
# consent on every load"), so its own 24 h reload turns it off. A reload
# logs "== snowflake proxy ==" and at once "Currently not active."; a user
# switching it off logs only the second, and is left alone.
turned_itself_off() {
    tail -n +"$(($2 + 1))" -- "$1" 2>/dev/null | awk '
        /Snowflake: Starting snowflake/ { started = 1 }
        /Snowflake: Currently not active/ && started && prev ~ /Snowflake: == snowflake proxy ==/ { found = 1; exit }
        /Snowflake: / { prev = $0 }
        END { exit !found }'
}

# stop_monitor LOG FROM NOT_BEFORE - while Firefox runs, checks every
# STOP_POLL_SECS whether the page turned itself off; if so, marks a restart
# ($RUN_TMP/restart) and stops Firefox, so launch() can start it again with
# consent seeded. Not before the epoch second NOT_BEFORE (RESTART_MIN_SECS
# after the previous restart), so something that keeps reloading the page
# can't make Firefox restart over and over: then it only warns.
stop_monitor() {
    local log=$1 from=$2 not_before=$3 tries=0
    while sleep "$STOP_POLL_SECS"; do
        turned_itself_off "$log" "$from" || continue
        if (($(date +%s) < not_before)); then
            warn "Snowflake turned itself off again less than $((RESTART_MIN_SECS / 60)) minutes after the last restart, so it isn't restarted again. Click the Enabled switch on the page, or close Firefox and start Snowflake again."
            return 0
        fi
        say "The Snowflake page reloaded and turned itself off (a bug in Tor's page: it forgets the Enabled switch). Restarting Firefox to turn it back on."
        : >"$RUN_TMP/restart"
        stop_group TERM
        while group_alive && ((tries < 40)); do sleep 0.25; tries=$((tries + 1)); done
        group_alive && stop_group KILL
        return 0
    done
}

# --- lifecycle ------------------------------------------------------------------------------

cleanup() {
    local rc=$?
    [[ -z $WATCHDOG_PID ]] || kill "$WATCHDOG_PID" 2>/dev/null || true
    [[ -z $MONITOR_PID ]] || kill "$MONITOR_PID" 2>/dev/null || true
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
# For the page modes, starts Firefox again when the page turns itself off
# (stop_monitor), with consent seeded again.
launch() {
    local url=$1 notes=$2 log rc from not_before=0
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
    while :; do
        from=$(wc -l <"$log")
        rm -f -- "$RUN_TMP/out" "$RUN_TMP/restart"
        mkfifo "$RUN_TMP/out"
        log_pipeline "$log" <"$RUN_TMP/out" &
        LOGGER_PID=$!
        # --extension has no page URL: the extension opens its own tab.
        if [[ -n $url ]]; then
            plat_launch_firefox "$RUN_TMP/out" "$notes" "$url"
        else
            plat_launch_firefox "$RUN_TMP/out" "$notes"
        fi

        watchdog "$log" "$from" &
        WATCHDOG_PID=$!
        # The extension keeps its consent; only the page forgets it.
        if [[ $OPT_MODE != extension ]]; then
            stop_monitor "$log" "$from" "$not_before" &
            MONITOR_PID=$!
        fi

        rc=0
        wait "$FF_PID" || rc=$?
        # Their exit status is that of being killed; set -e must not see it.
        if [[ -n $MONITOR_PID ]]; then
            kill "$MONITOR_PID" 2>/dev/null || true
            wait "$MONITOR_PID" 2>/dev/null || true
            MONITOR_PID=""
        fi
        kill "$WATCHDOG_PID" 2>/dev/null || true
        wait "$WATCHDOG_PID" 2>/dev/null || true
        WATCHDOG_PID=""
        # Firefox's main process has exited; stop any stragglers in its group.
        if group_alive; then stop_group TERM; sleep 1; group_alive && stop_group KILL; fi
        FF_PID=""
        wait "$LOGGER_PID" 2>/dev/null || true
        LOGGER_PID=""
        [[ -e $RUN_TMP/restart ]] || break
        not_before=$(($(date +%s) + RESTART_MIN_SECS))
        seed_consent
        say "starting Firefox again"
    done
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
