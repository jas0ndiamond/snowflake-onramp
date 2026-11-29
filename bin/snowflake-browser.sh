#!/usr/bin/env bash
# snowflake-browser.sh - kept for compatibility. Same as
# "snowflake.sh --firefox": the Snowflake page in a separate, locked-down,
# signature-verified Firefox. See README.md.
exec "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/snowflake.sh" --firefox "$@"
