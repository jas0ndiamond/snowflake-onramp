#!/usr/bin/env bash
# snowflake.sh - help people in censored countries reach Tor by running a
# Snowflake proxy. Entry point for Linux and macOS (Windows: bin\snowflake.ps1,
# or double-click "start-windows.cmd").
#
# Detects the platform, loads the shared code (lib/common.sh) and the
# platform code (platform/<os>.sh), then runs. See README.md and doc/MANUAL.md.
set -euo pipefail
umask 077

# The folder holding bin/, lib/, platform/, keys/ and page/.
APP_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
readonly APP_DIR
SFB_PROG=${SFB_PROG:-bin/${0##*/}}

case ${SFB_OS:-$(uname -s)} in
    Linux) SFB_PLATFORM=linux ;;
    Darwin) SFB_PLATFORM=macos ;;
    MINGW*|MSYS*|CYGWIN*)
        echo "Snowflake: on Windows, double-click \"start-windows.cmd\" instead." >&2
        exit 1 ;;
    *)
        echo "Snowflake: ERROR: unsupported system '$(uname -s)'. Linux, macOS and Windows are supported." >&2
        exit 1 ;;
esac

# shellcheck source=lib/common.sh
. "$APP_DIR/lib/common.sh"
# shellcheck source=platform/linux.sh
. "$APP_DIR/platform/$SFB_PLATFORM.sh"
plat_init

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi
