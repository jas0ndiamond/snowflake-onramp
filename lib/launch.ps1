# lib/launch.ps1 - redaction, logging, launch, cleanup and --firefox mode.
# Dot-sourced by lib/common.ps1; mirrors lib/launch.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

# --- redaction ---------------------------------------------------------------------------------

function Get-RedactRules {
    $rules = @()
    foreach ($l in [IO.File]::ReadAllLines((Join-Path (Join-Path $script:Root 'lib') 'redact.rules'), $script:Utf8NoBom)) {
        if ($l -match '^\s*(#|$)') { continue }
        $parts = $l.Split("`t", 2)
        $rules += , @([regex]::new($parts[0]), $parts[1])
    }
    return , $rules
}

function Invoke-Redact([string]$line, $rules) {
    foreach ($r in $rules) { $line = $r[0].Replace($line, $r[1]) }
    return $line
}

function Remove-OldLogs {
    if (-not (Test-Path -LiteralPath $script:LogDir)) { return }
    $cut = (Get-Date).AddDays(-$script:Opt.LogKeepDays)
    Get-ChildItem -LiteralPath $script:LogDir -Filter 'snowflake-*.log' -File | Where-Object { $_.LastWriteTime -lt $cut } | Remove-Item -Force
}

# Reads new complete lines from Firefox's MOZ_LOG files (one per process),
# redacts them, appends them to the log and shows the Snowflake lines.
function Read-MozLogs($state, [string]$log, $rules, [bool]$final) {
    foreach ($f in Get-ChildItem -LiteralPath $script:ProfileDir -Filter 'moz*.moz_log' -File -ErrorAction SilentlyContinue) {
        $key = $f.FullName
        if (-not $state.ContainsKey($key)) { $state[$key] = @{ Pos = [long]0; Rest = '' } }
        $s = $state[$key]
        try {
            $fs = [IO.File]::Open($key, 'Open', 'Read', 'ReadWrite, Delete')
        } catch { continue }
        try {
            if ($fs.Length -le $s.Pos) { continue }
            $fs.Position = $s.Pos
            $buf = New-Object byte[] ($fs.Length - $s.Pos)
            $n = $fs.Read($buf, 0, $buf.Length)
            $s.Pos += $n
            $text = $s.Rest + [Text.Encoding]::UTF8.GetString($buf, 0, $n)
        } finally { $fs.Dispose() }
        $parts = $text -split "`r?`n"
        if ($final) {
            $s.Rest = ''
        } else {
            # Keep the unfinished last line for next time. (0..-1 would count
            # down, not be empty, so handle a single part separately.)
            $s.Rest = $parts[-1]
            if ($parts.Count -gt 1) { $parts = $parts[0..($parts.Count - 2)] } else { $parts = @() }
        }
        $out = New-Object System.Collections.Generic.List[string]
        foreach ($line in $parts) {
            if ($line -eq '') { continue }
            if (-not $script:Opt.UnsafeLogging) { $line = Invoke-Redact $line $rules }
            $out.Add($line)
            if ($line -match 'Snowflake:|NAT type') {
                if ($line -match '^\S+ (\d\d:\d\d:\d\d)\.\d+ UTC - .*?console log: "(.*)"\s*$') { $show = "$($Matches[1]) $($Matches[2])" } else { $show = $line }
                [Console]::Error.WriteLine($show)
            }
            if ($line -match 'Snowflake: Starting snowflake') { $script:SawStart = $true }
            if ($line -match 'Snowflake: Currently not active') { $script:SawInactive = $true }
        }
        if ($out.Count -gt 0) { [IO.File]::AppendAllText($log, (($out -join "`n") + "`n"), $script:Utf8NoBom) }
    }
}

function Invoke-FirefoxMode {
    Plat-Deps $script:Opt.Mode
    Plat-PolicyCheck
    Detail 'preflight ok'
    if ($script:Opt.Mode -eq 'extension' -and $script:Opt.SetPageFlags) {
        Warn '--ratelimit, --debug and --silent are not supported by the extension and are ignored'
    }
    $script:ProfileDir = $null; $script:ProfileIsTemp = $false; $script:FfProc = $null
    try {
        Resolve-Firefox
        if ($script:Opt.Mode -eq 'extension') { Resolve-Extension }
        New-Profile
        Write-Prefs
        if ($script:Opt.Mode -eq 'extension') {
            Set-ExtensionConsent
            $url = ''
        } else {
            Plat-SeedConsent $script:ProfileDir
            if ($script:Opt.InfoPage) { $url = Write-InfoPage } else { $url = Get-BadgeUrl }
        }
        $notes = Write-NotesPage
        $log = Join-Path $script:LogDir ('snowflake-{0}-{1}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $PID)
        if ($script:Opt.DryRun) {
            [Console]::Out.WriteLine("firefox: $($script:Firefox) ($($script:FirefoxVersion))")
            [Console]::Out.WriteLine("profile: $($script:ProfileDir)")
            [Console]::Out.WriteLine("url:     $url")
            [Console]::Out.WriteLine("notes:   $notes")
            [Console]::Out.WriteLine("log:     $log")
            return 0
        }
        New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null
        Remove-OldLogs
        Write-Utf8 $log ''
        if ($script:Opt.UnsafeLogging) { Warn "--unsafe-logging: log is NOT redacted and will contain users' IP addresses" }
        else { Detail "log: $log (users' IPs and SDP redacted; kept $($script:Opt.LogKeepDays) days)" }
        if ($script:Opt.Mode -eq 'extension') {
            Say "starting Firefox $($script:FirefoxVersion) with the Snowflake extension $($script:ExtVersion) (no bandwidth cap)"
            Say 'Firefox shows the extension''s "Thank you for installing" page. Snowflake is already'
            Say 'on (this launcher gave consent for you); the page explains what is shared. No click needed.'
        } else {
            Say "starting Firefox $($script:FirefoxVersion): $url"
            if ($script:Opt.Ratelimit -ceq 'off') { Warn 'no bandwidth cap (--ratelimit off --allow-uncapped)' }
            else { Detail "cap: ratelimit=$($script:Opt.Ratelimit) (upload+download combined)" }
        }
        Detail 'crash reporter off, page console logging on'
        Say 'Keep the Firefox window open; closing it stops your Snowflake. (Ctrl+C here also stops it.)'
        Say "Keep the computer awake: sleep or hibernation stops it, and it doesn't restart by itself."
        Say 'Firefox opens a notes tab with the bandwidth figures and how to keep it running.'
        $rules = Get-RedactRules
        $script:SawStart = $false; $script:SawInactive = $false
        # --extension has no page URL: the extension opens its own tab.
        $urls = @($notes)
        if ($url) { $urls += $url }
        $script:FfProc = Plat-LaunchFirefox $urls
        $state = @{}
        $started = Get-Date
        $warned = $false
        while (-not $script:FfProc.HasExited) {
            Start-Sleep -Milliseconds 500
            Plat-TrackProcesses
            Read-MozLogs $state $log $rules $false
            if (-not $warned) {
                if ($script:SawStart) { $warned = $true }
                elseif ($script:SawInactive) {
                    Warn "the page says 'Currently not active': consent was not picked up. Click the Enabled switch on the page, and see doc/MANUAL.md (Troubleshooting)."
                    $warned = $true
                } elseif (((Get-Date) - $started).TotalSeconds -ge $script:WatchdogSecs) {
                    Warn "no 'Starting snowflake' after $($script:WatchdogSecs)s. Check the window and the log; see doc/MANUAL.md (Troubleshooting)."
                    $warned = $true
                }
            }
        }
        $rc = $script:FfProc.ExitCode
        Plat-StopFirefox
        Read-MozLogs $state $log $rules $true
        Say "Firefox exited with status $rc"
        return $rc
    } finally {
        if ($script:FfProc) { Plat-StopFirefox }
        if ($script:ProfileDir -and (Test-Path -LiteralPath $script:ProfileDir)) {
            # Raw MOZ_LOG files hold unredacted SDP: never keep them.
            Get-ChildItem -LiteralPath $script:ProfileDir -Filter 'moz*.moz_log' -File -ErrorAction SilentlyContinue |
                ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop } catch { } }
            if ($script:ProfileIsTemp -and (Split-Path -Leaf $script:ProfileDir).StartsWith('snowflake-ff.')) {
                Remove-Tree $script:ProfileDir
            } else {
                Say "profile kept: $($script:ProfileDir)"
            }
        }
    }
}
