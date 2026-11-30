# lib/common.ps1 - shared code for bin\snowflake.ps1 (Windows): constants,
# messages, shared helpers and Invoke-Main. Loads the other lib\*.ps1 files
# (listed at the end), which mirror lib/*.sh. platform/windows.ps1 provides
# the Plat-* functions.
#
# Must run on Windows PowerShell 5.1 and PowerShell 7: no ?? / ?: / &&,
# Join-Path with two arguments only, files written as UTF-8 without BOM.

$script:BadgeHost = 'embed-snowflake.torproject.org'
$script:BadgeUrl = "https://$($script:BadgeHost)/"
$script:VersionsUrl = 'https://product-details.mozilla.org/1.0/firefox_versions.json'
$script:ReleasesUrl = 'https://ftp.mozilla.org/pub/firefox/releases'
$script:AmoApiUrl = 'https://addons.mozilla.org/api/v5/addons/addon/torproject-snowflake/'
$script:ExtGuid = '{b11bea1f-a888-4332-8d8a-cec2be7d24b9}'
$script:VersionRe = '^[0-9]+\.[0-9]+(\.[0-9]+)?$'
$script:ExtVersionRe = '^[0-9]+(\.[0-9]+){1,3}$'
$script:MinRatelimitBytes = 10 * 1024
$script:DefaultRatelimit = '256k'
$script:KeepFirefoxVersions = 6
# Microsoft Edge is absent by project decision; Tor Browser can't run Snowflake.
$script:BrowserPreference = @('firefox', 'chrome', 'brave', 'safari', 'vivaldi', 'opera', 'chromium', 'ddg')
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding $false
$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture

# Test hook only (the suite shortens it); not a user setting.
$script:WatchdogSecs = 60
if ($env:SFB_WATCHDOG_SECS) { $script:WatchdogSecs = [int]$env:SFB_WATCHDOG_SECS }
# Shortest time between two restarts after the page turns itself off (as
# RESTART_MIN_SECS in lib/common.sh). Test hook only.
$script:RestartMinSecs = 600
if ($env:SFB_RESTART_MIN_SECS) { $script:RestartMinSecs = [int]$env:SFB_RESTART_MIN_SECS }

class SfbExit : System.Exception {
    [int]$Code
    SfbExit([string]$msg, [int]$code) : base($msg) { $this.Code = $code }
}

# --- messages ----------------------------------------------------------------------------

function Say([string]$m) { [Console]::Error.WriteLine("Snowflake: $m") }
function Detail([string]$m) { if ($script:Opt.Verbose) { [Console]::Error.WriteLine("Snowflake:   $m") } }
function Warn([string]$m) { [Console]::Error.WriteLine("Snowflake: WARNING: $m") }
function Die([string]$m) {
    [Console]::Error.WriteLine("Snowflake: ERROR: $m")
    throw [SfbExit]::new($m, 1)
}

# --- shared helpers --------------------------------------------------------------------------

# Set-TreeReadOnly PATH - marks every file under PATH read-only, Windows'
# counterpart of the read-only installs on Linux and macOS. It protects the
# files themselves; folders ignore the attribute, so new files can still be
# added. Remove-Tree clears it again.
function Set-TreeReadOnly([string]$path) {
    Get-ChildItem -LiteralPath $path -Recurse -Force -File | ForEach-Object { $_.IsReadOnly = $true }
}

function Remove-Tree([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return }
    Get-ChildItem -LiteralPath $path -Recurse -Force -File | ForEach-Object { $_.IsReadOnly = $false }
    for ($try = 0; $try -lt 20; $try++) {
        try { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop; return } catch { Start-Sleep -Milliseconds 500 }
    }
    Warn "could not remove $path"
}

# Hex digest of a file with .NET directly. Get-FileHash is a module function
# in Windows PowerShell 5.1 and goes missing when 5.1 inherits PowerShell 7's
# PSModulePath (doc/FINDINGS.md, "Windows").
function Get-FileDigest([string]$path, [string]$algorithm) {
    $h = [Security.Cryptography.HashAlgorithm]::Create($algorithm)
    $f = [IO.File]::OpenRead($path)
    try { return ([BitConverter]::ToString($h.ComputeHash($f)) -replace '-', '').ToLowerInvariant() }
    finally { $f.Dispose(); $h.Dispose() }
}
function Get-Sha256([string]$path) { Get-FileDigest $path 'SHA256' }

# --- entry ---------------------------------------------------------------------------------

function Invoke-Main([string[]]$argv) {
    try {
        Read-Arguments $argv
        switch ($script:Opt.Mode) {
            'browser' { Invoke-BrowserMode; return 0 }
            'list' { Invoke-ListBrowsers; return 0 }
            'cache' { Move-OldFolders; Invoke-CacheMode; return 0 }
            'site' { Invoke-SiteMode; return 0 }
            default { Move-OldFolders; return (Invoke-FirefoxMode) }
        }
    } catch [SfbExit] {
        return $_.Exception.Code
    } catch {
        [Console]::Error.WriteLine("Snowflake: ERROR: unexpected problem: $($_.Exception.Message)")
        [Console]::Error.WriteLine("Snowflake: (at $($_.InvocationInfo.ScriptName):$($_.InvocationInfo.ScriptLineNumber)) Please report this.")
        return 1
    }
}

# --- the other shared files ---------------------------------------------------------------

# Each holds functions only, so the order doesn't matter. Dot-sourced here,
# so their functions land in the same scope as this file's. A missing file
# sets $script:SfbLoadError for bin\snowflake.ps1 to report: "exit" in a
# dot-sourced file only leaves that file, and the run would go on.
$script:SfbLoadError = $null
foreach ($sfbPart in @('options', 'page', 'browser', 'firefox', 'cache', 'extension', 'profile', 'launch')) {
    $sfbFile = Join-Path $PSScriptRoot "$sfbPart.ps1"
    if (-not (Test-Path -LiteralPath $sfbFile)) {
        $script:SfbLoadError = "lib\$sfbPart.ps1 is missing. Download the whole Snowflake folder again."
        break
    }
    . $sfbFile
}
