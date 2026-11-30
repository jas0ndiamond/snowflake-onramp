# lib/firefox.ps1 - the separate Firefox: latest version, asking before a download,
# install, policies and pruning (platform/windows.ps1 downloads and verifies).
# Dot-sourced by lib/common.ps1; mirrors lib/firefox.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

# --- separate Firefox --------------------------------------------------------------------------

function Get-PolicyNames {
    $p = [IO.File]::ReadAllText((Join-Path (Join-Path $script:Root 'lib') 'policies.json')) | ConvertFrom-Json
    @($p.policies.PSObject.Properties | ForEach-Object { $_.Name } | Sort-Object)
}

function Get-LatestFirefoxVersion {
    try { $v = (Invoke-SfbJson $script:VersionsUrl).LATEST_FIREFOX_VERSION } catch { return $null }
    if ("$v" -notmatch $script:VersionRe) { Warn "unexpected version string from Mozilla: '$v'"; return $null }
    return "$v"
}

function Compare-VersionKey([string]$v) {
    $parts = $v.Split('.') | ForEach-Object { '{0:D6}' -f [int]$_ }
    ($parts + @('000000', '000000', '000000'))[0..3] -join '.'
}

function Get-NewestCachedVersion {
    $d = Join-Path $script:CacheDir 'firefox'
    if (-not (Test-Path -LiteralPath $d)) { return $null }
    $vs = Get-ChildItem -LiteralPath $d -Directory | Where-Object { $_.Name -match $script:VersionRe -and (Test-Path -LiteralPath (Plat-FirefoxBin $_.Name)) } |
        ForEach-Object { $_.Name } | Sort-Object { Compare-VersionKey $_ }
    if (-not $vs) { return $null }
    return @($vs)[-1]
}

function Install-Policies([string]$dist) {
    $src = Join-Path (Join-Path $script:Root 'lib') 'policies.json'
    $dst = Join-Path $dist 'policies.json'
    if ((Test-Path -LiteralPath $dst) -and ([IO.File]::ReadAllText($src) -ceq [IO.File]::ReadAllText($dst))) {
        Detail "policies: up to date ($((Get-PolicyNames) -join ', '))"
        return
    }
    New-Item -ItemType Directory -Path $dist -Force | Out-Null
    if (Test-Path -LiteralPath $dst) { Set-ItemProperty -LiteralPath $dst -Name IsReadOnly -Value $false }
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Set-ItemProperty -LiteralPath $dst -Name IsReadOnly -Value $true
    Detail "policies: installed into $dist ($((Get-PolicyNames) -join ', '))"
}

# Remove-OldFirefox - keeps the newest $KeepFirefoxVersions cached versions
# and removes older ones; mirrors prune_firefox_cache in lib/firefox.sh. Run
# only after a download succeeds. Remove-Tree warns if a folder is in use.
function Remove-OldFirefox {
    $d = Join-Path $script:CacheDir 'firefox'
    $all = @(Get-ChildItem -LiteralPath $d -Directory | Where-Object { $_.Name -match $script:VersionRe } | Sort-Object { Compare-VersionKey $_.Name })
    if ($all.Count -le $script:KeepFirefoxVersions) { return }
    foreach ($old in $all[0..($all.Count - $script:KeepFirefoxVersions - 1)]) {
        Say "removing the oldest downloaded Firefox, $($old.Name) (keeping $($script:KeepFirefoxVersions))"
        Remove-Tree $old.FullName
    }
}

# Test-CanAsk / Read-Answer: the terminal, kept apart so tests can replace
# them. SFB_ASSUME_TTY is a test hook (asks even with input redirected).
function Test-CanAsk { (-not [Console]::IsInputRedirected) -or [bool]$env:SFB_ASSUME_TTY }
function Read-Answer { [Console]::In.ReadLine() }

# Asks a yes/no question. Returns 0 for yes (-q/--quiet answers yes), 1 for
# no (or end of input), 2 if there is no terminal to ask in.
function Confirm-YesNo([string]$q) {
    if ($script:Opt.AssumeYes) { Detail "$q yes (-q)"; return 0 }
    if (-not (Test-CanAsk)) { return 2 }
    while ($true) {
        [Console]::Error.Write("Snowflake: $q [y/n] ")
        $a = Read-Answer
        if ($null -eq $a) { [Console]::Error.WriteLine(''); return 1 }
        $a = $a.Trim()
        if ($a -match '^(?i)y(es)?$') { return 0 }
        if ($a -match '^(?i)no?$') { return 1 }
        Say 'Please type y (yes) or n (no), then press Enter.'
    }
}

# Asks, then downloads and installs $ver. $cached is the newest cached
# version, or $null. Returns the version to use: $ver, or $cached if the
# answer is no or the install fails. Ends the run if there is nothing to use.
function Request-FirefoxDownload([string]$ver, [string]$cached) {
    if ($cached) { $q = "Firefox $ver is out (you have $cached). Download it now (about 90 MB)?" }
    else { $q = "This needs its own copy of Firefox $ver, downloaded from Mozilla (about 90 MB). Download it now?" }
    $rc = Confirm-YesNo $q
    if ($rc -eq 0) {
        Say "downloading Firefox $ver..."
        if (Plat-InstallFirefox $ver) { Remove-OldFirefox; return $ver }
        if (-not $cached) { Die "could not download Firefox $ver, and none is cached. Check your internet connection and try again." }
        Warn "could not install Firefox $ver; using the cached Firefox $cached"
        return $cached
    }
    if ($cached) {
        if ($rc -eq 2) { Say "Firefox $ver is out; not downloading it without asking (no terminal to ask in; -q downloads without asking)." }
        Say "Using the Firefox already downloaded, $cached."
        return $cached
    }
    if ($rc -eq 2) {
        Say 'Firefox needs downloading (about 90 MB), and there is no terminal to ask in.'
        Say 'Run this in a terminal, or add -q to download without asking.'
    } else {
        Say "Nothing was downloaded, and there is no Firefox downloaded earlier to use instead, so this can't start."
        Say 'To go ahead, run this again and answer y.'
        Say 'Or run it without --firefox and --extension to use your own browser, which needs no download.'
    }
    Say 'Nothing was changed on your computer.'
    throw [SfbExit]::new('download declined', 1)
}

function Resolve-Firefox {
    $ver = $null
    if ($script:Opt.Offline) {
        $ver = Get-NewestCachedVersion
        if (-not $ver) { Die "--offline: no cached Firefox in $(Join-Path $script:CacheDir 'firefox')" }
        Detail "--offline: using cached Firefox $ver"
    } else {
        Detail 'checking the latest Firefox release'
        $ver = Get-LatestFirefoxVersion
        if ($ver) {
            if (Test-Path -LiteralPath (Plat-FirefoxBin $ver)) {
                Detail "latest Firefox is $ver (already downloaded and verified)"
            } else {
                $ver = Request-FirefoxDownload $ver (Get-NewestCachedVersion)
            }
        } else {
            Warn 'could not check the latest Firefox version; using the newest cached version'
            $ver = Get-NewestCachedVersion
            if (-not $ver) { Die 'could not reach Mozilla to download Firefox, and none is cached. Check your internet connection and try again.' }
        }
    }
    Install-Policies (Plat-DistDir $ver)
    $script:Firefox = Plat-FirefoxBin $ver
    $script:FirefoxVersion = $ver
}
