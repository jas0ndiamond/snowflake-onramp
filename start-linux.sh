#!/usr/bin/env bash
# Double-click to start Snowflake (Linux). If your file manager asks, choose
# "Run" (or "Run in Terminal"). Started without a terminal, this reopens
# itself in one so you can read the messages.
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
self="$here/${BASH_SOURCE[0]##*/}"

if [[ ! -t 1 && -z ${SFB_IN_TERMINAL:-} ]]; then
    export SFB_IN_TERMINAL=1
    for t in x-terminal-emulator gnome-terminal ptyxis kgx konsole xfce4-terminal mate-terminal tilix lxterminal xterm; do
        command -v "$t" >/dev/null 2>&1 || continue
        case $t in
            gnome-terminal|ptyxis|kgx) exec "$t" -- "$self" "$@" ;;
            xfce4-terminal|mate-terminal) exec "$t" -x "$self" "$@" ;;
            # These take one command string, so quote it (paths may have spaces).
            lxterminal|tilix) exec "$t" -e "$(printf '%q ' "$self" "$@")" ;;
            *) exec "$t" -e "$self" "$@" ;;
        esac
    done
    # No terminal program found: run anyway (messages are not visible).
fi

# opened_for_us - true if this script's terminal window was opened just to
# run it (it closes when we exit): we reopened ourselves in a terminal, or
# our parent isn't a shell (a file manager's "Run in Terminal"). Typed in a
# shell, the window stays, so there's no need to pause. If the parent can't
# be read, pause: an extra prompt is harmless, a vanishing window isn't.
opened_for_us() {
    local parent
    [[ -n ${SFB_IN_TERMINAL:-} ]] && return 0
    parent=$(cat "/proc/$PPID/comm" 2>/dev/null || ps -o comm= -p "$PPID" 2>/dev/null) || return 0
    parent=${parent##*/}
    case ${parent#-} in
        bash|zsh|fish|dash|sh|ksh|mksh|yash|tcsh|csh|nu|elvish|xonsh) return 1 ;;
        *) return 0 ;;
    esac
}

# No options (a double-click): the separate Firefox, which switches
# Snowflake on by itself and back on after the page's daily reload. Options
# given are passed on as they are.
(($#)) || set -- --firefox
"$here/bin/snowflake.sh" "$@"
status=$?
if [[ -t 0 ]] && opened_for_us; then
    echo
    read -r -p "Press Enter to close this window. " _
fi
exit "$status"
