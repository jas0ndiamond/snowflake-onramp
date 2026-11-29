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

"$here/bin/snowflake.sh" "$@"
status=$?
if [[ -t 0 ]]; then
    echo
    read -r -p "Press Enter to close this window. " _
fi
exit "$status"
