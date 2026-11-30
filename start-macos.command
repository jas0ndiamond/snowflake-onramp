#!/bin/bash
# Double-click in Finder to start Snowflake (macOS). Opens Terminal.
# First time: if macOS says it can't verify the developer, right-click
# (or Control-click) this file, choose Open, then Open again.
cd "$(dirname "$0")" || exit 1
# No options (a double-click): the separate Firefox, which switches
# Snowflake on by itself and back on after the page's daily reload. Options
# given are passed on as they are.
[ $# -gt 0 ] || set -- --firefox
./bin/snowflake.sh "$@"
status=$?
echo
read -r -p "Press Enter to close this window. " _
exit "$status"
