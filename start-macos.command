#!/bin/bash
# Double-click in Finder to start Snowflake (macOS). Opens Terminal.
# First time: if macOS says it can't verify the developer, right-click
# (or Control-click) this file, choose Open, then Open again.
cd "$(dirname "$0")" || exit 1
./bin/snowflake.sh "$@"
status=$?
echo
read -r -p "Press Enter to close this window. " _
exit "$status"
