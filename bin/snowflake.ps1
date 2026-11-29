# snowflake.ps1 - help people in censored countries reach Tor by running a
# Snowflake proxy. Entry point for Windows (double-click
# "start-windows.cmd"). Linux and macOS: bin/snowflake.sh.
#
# Detects the platform, loads the shared code (lib/common.ps1) and the
# Windows code (platform/windows.ps1), then runs. See README.md and doc/MANUAL.md.
# Takes the same --options as snowflake.sh.
#Requires -Version 5.1
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$onWindows = ($PSVersionTable.PSVersion.Major -lt 6) -or $IsWindows
if (-not $onWindows) {
    [Console]::Error.WriteLine('Snowflake: on Linux and macOS, run ./snowflake.sh instead.')
    exit 1
}

# The folder holding bin\, lib\, platform\ and page\.
$script:Root = Split-Path -Parent $PSScriptRoot
. (Join-Path (Join-Path $script:Root 'lib') 'common.ps1')
if ($script:SfbLoadError) {
    [Console]::Error.WriteLine("Snowflake: ERROR: $($script:SfbLoadError)")
    exit 1
}
. (Join-Path (Join-Path $script:Root 'platform') 'windows.ps1')
Plat-Init

# Sourced by tests/run.ps1 with SFB_NO_MAIN set, to call functions directly.
if (-not $env:SFB_NO_MAIN) {
    $rc = Invoke-Main $args
    exit ([int](@($rc)[-1]))
}
