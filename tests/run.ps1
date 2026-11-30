# Offline tests for snowflake.ps1 (Windows). No network, no real Firefox.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tests\run.ps1
#        pwsh -NoProfile -File tests\run.ps1
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$Script = Join-Path (Join-Path $Root 'bin') 'snowflake.ps1'
$Host_ = (Get-Process -Id $PID).Path
$T = Join-Path ([IO.Path]::GetTempPath()) ('sfb-test.' + [IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $T | Out-Null
$RegTest = 'HKCU:\Software\SfbTest'

$script:Pass = 0; $script:Fail = 0
function Check([string]$name, [scriptblock]$test) {
    $ok = $false
    try { $ok = [bool](& $test) } catch { $ok = $false; $err = "$_" }
    if ($ok) { $script:Pass++; Write-Output "ok   $name" }
    else { $script:Fail++; Write-Output "FAIL $name"; if (Get-Variable err -Scope 0 -ErrorAction SilentlyContinue) { Write-Output "     $err" } }
}

# --- isolated environment -------------------------------------------------------------
$env:SFB_CACHE_DIR = Join-Path $T 'cache'
$env:SFB_DATA_DIR = Join-Path $T 'data'
$env:SFB_LOG_DIR = Join-Path $T 'logs'
$env:SFB_RUNTIME_DIR = Join-Path $T 'run'
$env:SFB_POLICY_REG = "$RegTest\Policies"
$env:SFB_BROWSER_REG = "$RegTest\StartMenuInternet"
$env:SFB_USERCHOICE_REG = "$RegTest\UserChoice"
New-Item -ItemType Directory -Path $env:SFB_RUNTIME_DIR | Out-Null
$core = Join-Path (Join-Path (Join-Path $env:SFB_CACHE_DIR 'firefox') '160.0') 'core'
New-Item -ItemType Directory -Path $core -Force | Out-Null
Set-Content -LiteralPath (Join-Path $core 'firefox.exe') -Value 'stub'

# Runs snowflake.ps1 in a child process; returns @{ Code; Out; Err }.
function Run([string[]]$a) {
    $o = Join-Path $T 'out.txt'; $e = Join-Path $T 'err.txt'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Script`"") + ($a | ForEach-Object { "`"$_`"" })
    $p = Start-Process -FilePath $Host_ -ArgumentList $argList -NoNewWindow -Wait -PassThru -RedirectStandardOutput $o -RedirectStandardError $e
    @{ Code = $p.ExitCode; Out = [IO.File]::ReadAllText($o); Err = [IO.File]::ReadAllText($e) }
}

# Load the functions into this session.
$env:SFB_NO_MAIN = '1'
. $Script
Remove-Item Env:SFB_NO_MAIN
function Parses([string[]]$a) { try { Read-Arguments $a; $true } catch { $false } }
function Rejects([string[]]$a) { -not (Parses $a) }

try {
    # --- arguments ---------------------------------------------------------------------------
    Check 'default args parse' { Parses @() }
    Check 'ratelimit 256k' { Parses @('--ratelimit', '256k') }
    Check 'ratelimit off + allow' { Parses @('--ratelimit', 'off', '--allow-uncapped') }
    Check 'reject ratelimit off alone' { Rejects @('--ratelimit', 'off') }
    Check 'reject ratelimit below 10k' { Rejects @('--ratelimit', '5k') }
    Check 'reject ratelimit injection' { Rejects @('--ratelimit', '256k&debug=1') }
    Check 'reject unknown option' { Rejects @('--bogus') }
    Check 'reject missing value' { Rejects @('--ratelimit') }
    Check 'proxy socks5' { Parses @('--firefox', '--proxy', 'socks5://proxy.lan:1080') }
    Check 'reject proxy port 0' { Rejects @('--firefox', '--proxy', 'http://h:0') }
    Check 'reject --keep without --firefox' { Rejects @('--keep') }
    Check 'reject two modes' { Rejects @('--firefox', '--extension') }
    Check 'reject --info-page without --firefox' { Rejects @('--info-page') }
    Check 'reject --browser with --firefox' { Rejects @('--firefox', '--browser', 'chrome') }
    Check '256k = 262144 bytes' { (Get-RatelimitBytes '256k') -eq 262144 }
    Check 'debug on, silent off by default' { Read-Arguments @(); $script:Opt.Debug -eq 1 -and $script:Opt.Silent -eq 0 }
    Check 'default URL' { Read-Arguments @(); (Get-BadgeUrl) -ceq 'https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1' }
    Check '--no-debug --silent URL' { Read-Arguments @('--no-debug', '--silent'); (Get-BadgeUrl) -ceq 'https://embed-snowflake.torproject.org/?ratelimit=256k&silent=1&debug=0' }

    # --- redaction (same cases as tests/run.sh) -------------------------------------------------
    $rules = Get-RedactRules
    function Red([string]$s) { Invoke-Redact $s $rules }
    Check 'redact IPv4' { (Red 'from 10.1.2.3 ok') -ceq 'from <ip4> ok' }
    Check 'redact IPv6 compressed' { (Red 'peer fe80::1ff:fe23:4567:890a%eth0') -ceq 'peer <ip6>%eth0' }
    Check 'redact IPv6 full' { (Red '2001:0db8:0000:0000:0000:ff00:0042:8329') -ceq '<ip6>' }
    Check 'keep timestamps' { (Red '12:04:44.127411 UTC') -ceq '12:04:44.127411 UTC' }
    Check 'keep C++ names' { (Red 'ServiceManager::GetService') -ceq 'ServiceManager::GetService' }
    Check 'redact bare candidate line' { (Red 'a=candidate:1 1 udp 1 192.0.2.5 9 typ host') -ceq '[SDP redacted]' }
    Check 'redact SDP console message, keep prefix' { (Red 'X I/console log: "Snowflake: Received:\n\nv=0\r\no=- 1 2 IN IP4 203.0.113.9\r\n"') -ceq 'X I/console log: "[SDP redacted]"' }

    # --- static site: identical to the bash output ----------------------------------------------
    $site = Join-Path $T 'site'
    $r = Run @('--generate-site', $site)
    Check 'generate-site succeeds' { $r.Code -eq 0 }
    Check 'site page matches the golden file (same bytes as bash)' {
        [IO.File]::ReadAllText((Join-Path $site 'index.html')) -ceq [IO.File]::ReadAllText((Join-Path (Join-Path $Root 'tests\golden') 'site-default.html'))
    }
    $r = Run @('--generate-site', $site, '--ratelimit', '128k')
    Check 'refuse to overwrite a different page' { $r.Code -ne 0 -and $r.Err -match '--force' }
    $r = Run @('--generate-site', $site, '--ratelimit', '128k', '--no-debug', '--force')
    Check '--force overwrites with new settings' { (Get-Content -Raw (Join-Path $site 'index.html')) -match 'ratelimit=128k&amp;silent=0&amp;debug=0' }
    Check 'cap text follows ratelimit' { (Get-Content -Raw (Join-Path $site 'index.html')) -match 'at most 128 KiB/s \(about 1\.0 Mbit/s\)' }
    Check 'no stray temp files in site dir' { @(Get-ChildItem -Force -LiteralPath $site).Count -eq 1 }

    # --- operating-notes tab: identical to the bash output ---------------------------------------
    $golden = Join-Path $Root 'tests\golden'
    $script:FirefoxVersion = '160.0'; $script:LogDir = '/logs'
    function Notes([string]$mode, [string]$rl, [string]$out) {
        $script:Opt = New-Options; $script:Opt.Mode = $mode; $script:Opt.Ratelimit = $rl
        Render-Notes $out
        [IO.File]::ReadAllText($out)
    }
    Check 'notes page matches the golden file (same bytes as bash)' { (Notes 'firefox' '256k' (Join-Path $T 'n1.html')) -ceq [IO.File]::ReadAllText((Join-Path $golden 'notes-default.html')) }
    Check 'extension notes match the golden file' { (Notes 'extension' '256k' (Join-Path $T 'n2.html')) -ceq [IO.File]::ReadAllText((Join-Path $golden 'notes-extension.html')) }
    Check 'uncapped notes say so, without a table' { $n = Notes 'firefox' 'off' (Join-Path $T 'n3.html'); $n.Contains('No cap</strong> (<code>--ratelimit off</code>)') -and -not $n.Contains('<table>') }
    Check 'notes ceilings follow the cap' { (Notes 'firefox' '10k' (Join-Path $T 'n4.html')).Contains('<td>0.9 GB</td>') }
    Check 'ceilings match bash for 1m and 1000000' {
        $script:Opt.Ratelimit = '1m'; $a = Get-Ceilings
        $script:Opt.Ratelimit = '1000000'; $b = Get-Ceilings
        ($a.Rate -ceq '1024 KiB/s (about 8.4 Mbit/s)') -and ($a.Hour -ceq '3775 MB') -and ($a.Day -ceq '90.6 GB') -and ($a.Month -ceq '2718 GB') -and
        ($b.Rate -ceq '976 KiB/s (about 8.0 Mbit/s)') -and ($b.Hour -ceq '3600 MB') -and ($b.Day -ceq '86.4 GB') -and ($b.Month -ceq '2592 GB')
    }
    Plat-Init

    # --- architecture --------------------------------------------------------------------------
    Check 'this machine has a Firefox build' { $script:FfPlatform -eq 'win64' -or $script:FfPlatform -eq 'win64-aarch64' }
    $env:SFB_ARCH = 'ARM64'; Plat-Init
    Check 'ARM64 gets win64-aarch64' { $script:FfPlatform -eq 'win64-aarch64' }
    $env:SFB_ARCH = 'x86'; Plat-Init
    Check '32-bit Windows is refused for --firefox' { try { Plat-Deps 'firefox'; $false } catch { $_.Exception.Code -eq 1 } }
    $r = Run @('--firefox', '--offline', '--dry-run')
    Check '  ...with a message pointing at the own-browser mode' { $r.Code -ne 0 -and $r.Err -match 'use your own browser' }
    Remove-Item Env:SFB_ARCH; Plat-Init

    # --- hashing without Get-FileHash (missing in 5.1 under PowerShell 7's PSModulePath) ---
    $abc = Join-Path $T 'abc.txt'; [IO.File]::WriteAllText($abc, 'abc')
    Check 'SHA-256 digest' { (Get-Sha256 $abc) -ceq 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad' }
    Check 'SHA-512 digest' { (Get-FileDigest $abc 'SHA512') -ceq 'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f' }

    # --- browsers (fake registry) ----------------------------------------------------------------
    $fake = Join-Path $T 'browsers'
    foreach ($b in @(@('Google Chrome', 'chrome.exe'), @('Firefox-308046B0AF4A39CB', 'firefox.exe'))) {
        $dir = Join-Path $fake $b[0]; New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $exe = Join-Path $dir $b[1]; Set-Content -LiteralPath $exe -Value 'stub'
        $k = "$($env:SFB_BROWSER_REG)\$($b[0])\shell\open\command"
        New-Item -Path $k -Force | Out-Null
        Set-ItemProperty -LiteralPath $k -Name '(default)' -Value "`"$exe`""
    }
    New-Item -Path $env:SFB_USERCHOICE_REG -Force | Out-Null
    Set-ItemProperty -LiteralPath $env:SFB_USERCHOICE_REG -Name ProgId -Value 'ChromeHTML'
    Check 'detects Chrome and Firefox from the registry' { $ids = @(Plat-DetectBrowsers | ForEach-Object { $_.Id }); ($ids -contains 'chrome') -and ($ids -contains 'firefox') }
    Check 'default from UserChoice' { (Plat-DefaultBrowser) -eq 'chrome' }
    $r = Run @('--dry-run')
    Check 'default browser chosen' { $r.Out -match 'browser: chrome' }
    Check 'URL printed' { $r.Out -match [regex]::Escape('url:     https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1') }
    Set-ItemProperty -LiteralPath $env:SFB_USERCHOICE_REG -Name ProgId -Value 'TorBrowserURL'
    $r = Run @('--dry-run')
    Check 'Tor Browser default falls back to Firefox' { $r.Out -match 'browser: firefox' -and $r.Err -match "Tor Browser, isn't used for Snowflake" }
    # Microsoft Edge is never used (project decision): not offered, not opened as the default.
    $edir = Join-Path $fake 'Microsoft Edge'; New-Item -ItemType Directory -Path $edir -Force | Out-Null
    $eexe = Join-Path $edir 'msedge.exe'; Set-Content -LiteralPath $eexe -Value 'stub'
    $ek = "$($env:SFB_BROWSER_REG)\Microsoft Edge\shell\open\command"
    New-Item -Path $ek -Force | Out-Null
    Set-ItemProperty -LiteralPath $ek -Name '(default)' -Value "`"$eexe`""
    Set-ItemProperty -LiteralPath $env:SFB_USERCHOICE_REG -Name ProgId -Value 'MSEdgeHTM'
    $r = Run @('--dry-run')
    Check 'Edge default falls back to Firefox' { $r.Out -match 'browser: firefox' -and $r.Err -match "Microsoft Edge, isn't used for Snowflake" }
    Check 'Edge not detected even when installed' { -not (@(Plat-DetectBrowsers) | Where-Object { $_.Id -eq 'edge' }) }
    Check '--browser edge refused' { (Run @('--browser', 'edge', '--dry-run')).Code -ne 0 }
    Remove-Item -Path (Join-Path $env:SFB_BROWSER_REG 'Microsoft Edge') -Recurse -Force
    Set-ItemProperty -LiteralPath $env:SFB_USERCHOICE_REG -Name ProgId -Value 'TorBrowserURL'
    $r = Run @('--browser', 'brave', '--dry-run')
    Check 'missing --browser is an error' { $r.Code -ne 0 -and $r.Err -match '--list-browsers' }
    $r = Run @('--list-browsers')
    Check 'list shows browsers' { $r.Err -match 'chrome\s+Google Chrome' -and $r.Err -match 'firefox\s+Firefox' }

    # --- policy conflicts ------------------------------------------------------------------------
    New-Item -Path "$($env:SFB_POLICY_REG)\Certificates" -Force | Out-Null
    Check 'an unrelated empty policy key is fine' { try { Plat-PolicyCheck; $true } catch { $false } }
    Set-ItemProperty -LiteralPath $env:SFB_POLICY_REG -Name DisableTelemetry -Value 0
    Check 'a conflicting Group Policy is refused' { try { Plat-PolicyCheck; $false } catch { $true } }
    Remove-ItemProperty -LiteralPath $env:SFB_POLICY_REG -Name DisableTelemetry

    # --- separate Firefox dry run ------------------------------------------------------------------
    $r = Run @('--firefox', '--offline', '--dry-run', '--keep')
    Check 'firefox dry-run succeeds' { $r.Code -eq 0 }
    $prof = ([regex]::Match($r.Out, 'profile: (.+)')).Groups[1].Value.Trim()
    Check 'profile created' { Test-Path -LiteralPath $prof }
    Check 'user.js copied' { (Get-Content -Raw (Join-Path $prof 'user.js')) -match 'termsofuse.bypassNotification' }
    Check 'consent cookie written with winsqlite3' { $b = [IO.File]::ReadAllBytes((Join-Path $prof 'cookies.sqlite')); $s = [Text.Encoding]::ASCII.GetString($b); $s.Contains('snowflake-allow') -and $s.Contains('embed-snowflake.torproject.org') }
    # Before a restart: Firefox has made cookies.sqlite (here: a newer schema
    # version, and the page consumed the cookie). Seeding again adds the row
    # and leaves the version alone. user_version: header bytes 60-63.
    $sdb = Join-Path $T 'reseed'; New-Item -ItemType Directory -Path $sdb | Out-Null
    Plat-SeedConsent $sdb 2>$null
    $h = [IntPtr]::Zero; $e = [IntPtr]::Zero
    [void][Sfb.WinSqlite]::sqlite3_open16((Join-Path $sdb 'cookies.sqlite'), [ref]$h)
    [void][Sfb.WinSqlite]::sqlite3_exec($h, [Text.Encoding]::UTF8.GetBytes('PRAGMA user_version = 99; DELETE FROM moz_cookies; VACUUM;' + [char]0), [IntPtr]::Zero, [IntPtr]::Zero, [ref]$e)
    [void][Sfb.WinSqlite]::sqlite3_close($h)
    $dbText = { [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes((Join-Path $sdb 'cookies.sqlite'))) }
    $dbVersion = { $b = [IO.File]::ReadAllBytes((Join-Path $sdb 'cookies.sqlite')); ($b[60] -shl 24) -bor ($b[61] -shl 16) -bor ($b[62] -shl 8) -bor $b[63] }
    Check '  ...(setup: cookie consumed, version 99)' { -not (& $dbText).Contains('snowflake-allow') -and (& $dbVersion) -eq 99 }
    Plat-SeedConsent $sdb 2>$null
    Check 'restart: consent seeded again, Firefox''s cookie DB version left alone' { (& $dbText).Contains('snowflake-allow') -and (& $dbVersion) -eq 99 }
    Check 'policies installed into Firefox' { [IO.File]::ReadAllText((Join-Path (Join-Path $core 'distribution') 'policies.json')) -ceq [IO.File]::ReadAllText((Join-Path $Root 'lib\policies.json')) }
    Check 'URL carries defaults' { $r.Out -match [regex]::Escape('url:     https://embed-snowflake.torproject.org/?ratelimit=256k&silent=0&debug=1') }
    Check 'notes page written and named' { $r.Out -match 'notes:   file:///.+/sfb-page/notes\.html' -and (Test-Path -LiteralPath (Join-Path $prof 'sfb-page\notes.html')) }
    Check 'background-tab prefs present' { $u = Get-Content -Raw (Join-Path $prof 'user.js'); $u.Contains('"browser.tabs.unloadOnLowMemory", false') -and $u.Contains('"dom.timeout.enable_budget_timer_throttling", false') }
    Check 'settings are reported' { $r.Err -match 'consent: seeded cookie' -and $r.Err -match 'prefs: \d+ prefs' }

    $r = Run @('--firefox', '--offline', '--dry-run', '--keep', '--info-page')
    $iprof = ([regex]::Match($r.Out, 'profile: (.+)')).Groups[1].Value.Trim()
    Check 'info page is a file:/// URL' { $r.Out -match 'url:     file:///.+/sfb-page/index\.html' }
    Check 'info page written' { (Get-Content -Raw (Join-Path $iprof 'sfb-page\index.html')) -match 'Your Snowflake is running' }
    Check 'info page profile uses cookieBehavior 4' { (Get-Content -Raw (Join-Path $iprof 'user.js')) -match 'cookieBehavior", 4' }

    $r = Run @('--firefox', '--offline', '--dry-run')
    $tprof = ([regex]::Match($r.Out, 'profile: (.+)')).Groups[1].Value.Trim()
    Check 'temp profile removed on exit' { $tprof -and -not (Test-Path -LiteralPath $tprof) }

    # --- extension dry run -------------------------------------------------------------------------
    $xd = Join-Path $env:SFB_CACHE_DIR 'xpi'; New-Item -ItemType Directory -Path $xd -Force | Out-Null
    $xpi = Join-Path $xd 'snowflake-0.10.2.xpi'
    [IO.File]::WriteAllText($xpi, 'fake xpi')
    [IO.File]::WriteAllText("$xpi.sha256", (Get-Sha256 $xpi) + "`n")
    $r = Run @('--extension', '--offline', '--dry-run', '--keep')
    $eprof = ([regex]::Match($r.Out, 'profile: (.+)')).Groups[1].Value.Trim()
    $g = '{b11bea1f-a888-4332-8d8a-cec2be7d24b9}'
    Check 'extension dry-run succeeds' { $r.Code -eq 0 }
    Check 'XPI installed into the profile' { Test-Path -LiteralPath (Join-Path (Join-Path $eprof 'extensions') "$g.xpi") }
    Check 'extension mode opens only the notes page' { $r.Out -match '(?m)^url: *\r?$' -and $r.Out -match 'notes:   file:///.+/notes\.html' }
    Check 'extension consent pre-seeded' { (Get-Content -Raw (Join-Path (Join-Path (Join-Path $eprof 'browser-extension-data') $g) 'storage.js')) -ceq '{"snowflake-consented":true,"snowflake-enabled":true}' }
    $saved = $env:PSModulePath
    $env:PSModulePath = 'C:\Program Files\PowerShell\7\Modules;' + $saved
    $r = Run @('--extension', '--offline', '--dry-run')
    $env:PSModulePath = $saved
    Check 'extension dry-run works with PowerShell 7 first on PSModulePath' { $r.Code -eq 0 }
    [IO.File]::AppendAllText($xpi, 'tampered')
    $r = Run @('--extension', '--offline', '--dry-run')
    Check 'reject a cached XPI that fails its hash' { $r.Code -ne 0 -and $r.Err -match 'does not match its recorded hash' }

    # --- asking before a Firefox download -----------------------------------------------------
    Check '-q accepted with --firefox' { (Parses @('--firefox', '-q')) -and $script:Opt.AssumeYes }
    Check '--quiet accepted with --extension' { (Parses @('--extension', '--quiet')) -and $script:Opt.AssumeYes }
    Check '-q rejected without --firefox/--extension' { Rejects @('-q') }
    $savedCache = $script:CacheDir
    $savedFns = @{}
    foreach ($f in 'Get-LatestFirefoxVersion', 'Plat-InstallFirefox', 'Test-CanAsk', 'Read-Answer') { $savedFns[$f] = (Get-Item "function:$f").ScriptBlock }
    function Get-LatestFirefoxVersion { '161.0' }
    function Plat-InstallFirefox([string]$ver) {
        $script:Installed += $ver
        if ($script:InstallFails) { return $false }
        $b = Plat-FirefoxBin $ver
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $b) | Out-Null
        Set-Content -LiteralPath $b -Value 'stub'
        return $true
    }
    function Test-CanAsk { $script:CanAsk }
    function Read-Answer { if ($script:Answers.Count -gt 0) { $script:Answers.Dequeue() } else { $null } }
    # AskRun: Resolve-Firefox with Mozilla saying 161.0 is current. R is
    # "using VERSION" or "exit N"; Msg is what it printed.
    # -Versions: cached versions to create, with read-only files like a
    # real install (-Cached is 160.0 alone).
    function AskRun([string]$cache, [string[]]$answers, [switch]$NoTty, [switch]$Yes, [switch]$Fail, [switch]$Cached, [string[]]$Versions = @()) {
        $script:CacheDir = $cache
        New-Item -ItemType Directory -Force -Path (Join-Path $cache 'firefox') | Out-Null
        if ($Cached) { $Versions += '160.0' }
        foreach ($v in $Versions) {
            $b = Plat-FirefoxBin $v
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $b) | Out-Null
            Set-Content -LiteralPath $b -Value 'stub'
            (Get-Item -LiteralPath $b).IsReadOnly = $true
        }
        $script:Answers = New-Object System.Collections.Queue
        foreach ($x in $answers) { $script:Answers.Enqueue($x) }
        $script:CanAsk = -not $NoTty; $script:InstallFails = [bool]$Fail; $script:Installed = @()
        $script:Opt = New-Options; $script:Opt.Mode = 'firefox'; $script:Opt.AssumeYes = [bool]$Yes
        $w = New-Object System.IO.StringWriter; $old = [Console]::Error; [Console]::SetError($w)
        try { Resolve-Firefox; $r = "using $($script:FirefoxVersion)" }
        catch { if ($_.Exception.GetType().Name -eq 'SfbExit') { $r = "exit $($_.Exception.Code)" } else { throw } }
        finally { [Console]::SetError($old) }
        @{ R = $r; Msg = $w.ToString(); Installed = @($script:Installed) }
    }
    $A = Join-Path $T 'ask'
    $a1 = AskRun (Join-Path $A '1') @('y')
    Check 'ask: first download asks' { $a1.Msg -match 'needs its own copy of Firefox 161\.0.*about 90 MB.*Download it now\? \[y/n\]' }
    Check 'ask: y downloads and uses it' { $a1.R -eq 'using 161.0' -and ($a1.Installed -join ',') -eq '161.0' }
    $a2 = AskRun (Join-Path $A '2') @('n')
    Check 'ask: n with nothing cached quits' { $a2.R -eq 'exit 1' -and $a2.Installed.Count -eq 0 }
    Check '  ...saying why and what to do' { $a2.Msg -match 'Nothing was downloaded, and there is no Firefox downloaded earlier' -and $a2.Msg -match 'answer y' -and $a2.Msg -match 'without --firefox' -and $a2.Msg -notmatch 'ERROR' }
    $a3 = AskRun (Join-Path $A '3') @() -NoTty
    Check 'ask: no terminal, nothing cached: quits without asking' { $a3.R -eq 'exit 1' -and $a3.Msg -notmatch '\[y/n\]' -and $a3.Msg -match 'add -q' -and $a3.Installed.Count -eq 0 }
    $a4 = AskRun (Join-Path $A '4') @('n') -Cached
    Check 'ask: upgrade asks, naming both versions' { $a4.Msg -match 'Firefox 161\.0 is out \(you have 160\.0\)' }
    Check 'ask: n to the upgrade runs the cached version' { $a4.R -eq 'using 160.0' -and $a4.Installed.Count -eq 0 }
    $a5 = AskRun (Join-Path $A '5') @(' Yes ') -Cached
    Check 'ask: yes to the upgrade downloads it' { $a5.R -eq 'using 161.0' }
    $a6 = AskRun (Join-Path $A '6') @('maybe', 'N') -Cached
    Check 'ask: other answers ask again' { $a6.Msg -match 'Please type y \(yes\) or n \(no\)' -and $a6.R -eq 'using 160.0' }
    $a7 = AskRun (Join-Path $A '7') @() -Cached
    Check 'ask: end of input counts as no' { $a7.R -eq 'using 160.0' }
    $a8 = AskRun (Join-Path $A '8') @() -Cached -NoTty
    Check 'ask: no terminal, cached: runs it, says how to upgrade' { $a8.R -eq 'using 160.0' -and $a8.Msg -match 'not downloading it without asking' -and $a8.Msg -notmatch '\[y/n\]' }
    $a9 = AskRun (Join-Path $A '9') @() -NoTty -Yes
    Check 'ask: -q downloads without asking' { $a9.R -eq 'using 161.0' -and $a9.Msg -notmatch '\[y/n\]' }
    $a10 = AskRun (Join-Path $A '10') @('y') -Cached -Fail
    Check 'ask: failed upgrade falls back to the cached version' { $a10.R -eq 'using 160.0' }
    $a11 = AskRun (Join-Path $A '11') @('y') -Fail
    Check 'ask: failed first download quits' { $a11.R -eq 'exit 1' -and $a11.Msg -match 'could not download Firefox 161\.0' }
    # Cache limit: 6 versions, pruned only after a successful download.
    function Cached([string]$cache) { (@(Get-ChildItem -LiteralPath (Join-Path $cache 'firefox') -Directory | Sort-Object { Compare-VersionKey $_.Name } | ForEach-Object { $_.Name })) -join ' ' }
    $c1 = AskRun (Join-Path $A 'c1') @() -NoTty -Yes -Versions @('99.0', '155.0', '156.0', '157.0', '158.0', '159.0')
    Check 'cache: a 7th download removes the oldest' { (Cached (Join-Path $A 'c1')) -eq '155.0 156.0 157.0 158.0 159.0 161.0' }
    Check '  ...and says so' { $c1.Msg -match 'removing the oldest downloaded Firefox, 99\.0 \(keeping 6\)' }
    $null = AskRun (Join-Path $A 'c2') @() -NoTty -Yes -Versions @('156.0', '157.0', '158.0', '159.0', '160.0')
    Check 'cache: a 6th download removes nothing' { (Cached (Join-Path $A 'c2')) -eq '156.0 157.0 158.0 159.0 160.0 161.0' }
    $null = AskRun (Join-Path $A 'c3') @() -NoTty -Yes -Versions @('150.0', '155.0', '156.0', '157.0', '158.0', '159.0', '160.0')
    Check 'cache: more than 6 trimmed to the newest 6' { (Cached (Join-Path $A 'c3')) -eq '156.0 157.0 158.0 159.0 160.0 161.0' }
    $null = AskRun (Join-Path $A 'c4') @('n') -Versions @('155.0', '156.0', '157.0', '158.0', '159.0', '160.0')
    Check 'cache: declining the download removes nothing' { (Cached (Join-Path $A 'c4')) -eq '155.0 156.0 157.0 158.0 159.0 160.0' }
    $null = AskRun (Join-Path $A 'c5') @('y') -Fail -Versions @('155.0', '156.0', '157.0', '158.0', '159.0', '160.0')
    Check 'cache: a failed download removes nothing' { (Cached (Join-Path $A 'c5')) -eq '155.0 156.0 157.0 158.0 159.0 160.0' }
    $null = AskRun (Join-Path $A 'c6') @() -NoTty -Versions @('150.0', '155.0', '156.0', '157.0', '158.0', '159.0', '160.0', '161.0')
    Check 'cache: a run with no download removes nothing' { (Cached (Join-Path $A 'c6')) -eq '150.0 155.0 156.0 157.0 158.0 159.0 160.0 161.0' }
    foreach ($f in $savedFns.Keys) { Set-Item "function:$f" $savedFns[$f] }
    $script:CacheDir = $savedCache

    # --- help text ----------------------------------------------------------------------------
    $h = Run @('--help')
    Check 'help: exits 0 on stdout' { $h.Code -eq 0 -and $h.Out -match '^Usage: start-windows\.cmd' }
    Check 'help: Windows browsers only' { $h.Out -match 'chromium,\s+ddg\.' -and $h.Out -notmatch 'safari' }
    Check 'help: describes -q/--quiet' { $h.Out -match '-q, --quiet' }
    # The log folder line holds the user's own path, which can be any length.
    Check 'help: no line over 80 columns (except the log folder path)' { -not ($h.Out -split "`r?`n" | Where-Object { $_.Length -gt 80 -and $_ -notmatch '^\s+[A-Za-z]:\\' }) }
    Check 'help: log folder default on its own line' { $h.Out -match "Log directory\. Default:`r?`n\s+[A-Za-z]:\\\S+\\logs\r?\n" }
    Check 'help: --log-dir before --help keeps the default shown' { (Run @('--log-dir', 'C:\elsewhere', '--help')).Out -notmatch 'elsewhere' }
    $hb = Run @('--bogus')
    Check 'help: unknown option exits 1, usage on stderr' { $hb.Code -eq 1 -and $hb.Out -eq '' -and $hb.Err -match '^Usage:' -and $hb.Err -match 'unknown option: --bogus' }

    $miss = Join-Path $T 'missing-part'
    New-Item -ItemType Directory -Path $miss | Out-Null
    foreach ($d in 'bin', 'lib', 'platform') { Copy-Item -LiteralPath (Join-Path $Root $d) -Destination $miss -Recurse }
    Remove-Item -LiteralPath (Join-Path (Join-Path $miss 'lib') 'cache.ps1')
    $savedScript = $Script; $Script = Join-Path (Join-Path $miss 'bin') 'snowflake.ps1'
    try { $mr = Run @('--help') } finally { $Script = $savedScript }
    Check 'a missing lib file is named, not a PowerShell error' { $mr.Code -eq 1 -and $mr.Err -match 'lib\\cache\.ps1 is missing\. Download the whole Snowflake folder again\.' }

    # --- old folder name (snowflake-browser) moved once ---------------------------------------
    $la = Join-Path $T 'localappdata'
    $oldBase = Join-Path $la 'snowflake-browser'
    $oldVer = Join-Path (Join-Path (Join-Path $oldBase 'cache') 'firefox') '160.0'
    New-Item -ItemType Directory -Force -Path (Join-Path $oldVer 'core') | Out-Null
    Set-Content -LiteralPath (Join-Path (Join-Path $oldVer 'core') 'firefox.exe') -Value 'stub'
    Set-TreeReadOnly $oldVer
    $saved = @{ LA = $env:LOCALAPPDATA; C = $env:SFB_CACHE_DIR; D = $env:SFB_DATA_DIR; L = $env:SFB_LOG_DIR }
    function InHome([string[]]$a) {
        $env:LOCALAPPDATA = $la; $env:SFB_CACHE_DIR = $null; $env:SFB_DATA_DIR = $null; $env:SFB_LOG_DIR = $null
        try { Run $a } finally { $env:LOCALAPPDATA = $saved.LA; $env:SFB_CACHE_DIR = $saved.C; $env:SFB_DATA_DIR = $saved.D; $env:SFB_LOG_DIR = $saved.L }
    }
    $null = InHome @('--help')
    Check 'rename: --help moves nothing' { (Test-Path -LiteralPath $oldBase) -and -not (Test-Path -LiteralPath (Join-Path $la 'snowflake-onramp')) }
    $rn = InHome @('--cache')
    Check 'rename: --cache moves the old folder, read-only versions included' { -not (Test-Path -LiteralPath $oldBase) -and $rn.Err -match '(?m)^  160\.0 ' }
    New-Item -ItemType Directory -Force -Path (Join-Path $oldBase 'cache') | Out-Null
    $null = InHome @('--cache')
    Check 'rename: an old folder is left alone once the new one exists' { Test-Path -LiteralPath (Join-Path $oldBase 'cache') }

    # --- --cache (cached Firefox versions) -------------------------------------------------------
    $CC = Join-Path $T 'cachecmd'
    function New-TestCache {
        if (Test-Path -LiteralPath $CC) { Remove-Tree $CC }
        foreach ($v in '99.0', '160.0', '161.0') {
            $c = Join-Path (Join-Path (Join-Path $CC 'firefox') $v) 'core'
            New-Item -ItemType Directory -Force -Path $c | Out-Null
            Set-Content -LiteralPath (Join-Path $c 'firefox.exe') -Value 'stub'
            Set-TreeReadOnly $c
        }
        New-Item -ItemType Directory -Force -Path (Join-Path (Join-Path $CC 'firefox') '.download.abc') | Out-Null
        New-Item -ItemType Directory -Force -Path (Join-Path $CC 'xpi') | Out-Null
        Set-Content -LiteralPath (Join-Path (Join-Path $CC 'xpi') 'snowflake-0.10.2.xpi') -Value 'x'
    }
    function CacheRun([string[]]$a) {
        $saved = $env:SFB_CACHE_DIR; $env:SFB_CACHE_DIR = $CC
        try { $r = Run (@('--cache') + $a) } finally { $env:SFB_CACHE_DIR = $saved }
        $r.All = $r.Out + $r.Err
        $r
    }
    $ccf = Join-Path $CC 'firefox'
    New-TestCache
    $c1 = CacheRun @()
    $listed = @([regex]::Matches($c1.Err, '(?m)^  ([0-9.]+) ') | ForEach-Object { $_.Groups[1].Value })
    Check 'cache: lists versions, newest first' { $c1.Code -eq 0 -and ($listed -join ' ') -eq '161.0 160.0 99.0' }
    Check 'cache: newest marked' { $c1.Err -match '(?m)^  161\.0 .*\(newest; used by --offline\)\r?$' }
    Check 'cache: unfinished download and extension not listed' { $c1.Err -notmatch 'download\.abc|xpi|0\.10\.2' }
    Check 'cache: --ls and -ls same as --cache' { (CacheRun @('--ls')).Err -eq $c1.Err -and (CacheRun @('-ls')).Err -eq $c1.Err }
    $c2 = CacheRun @('--rm', '159.0')
    Check 'cache: --rm of a missing version fails' { $c2.Code -ne 0 }
    Check '  ...naming what is cached' { $c2.Err -match "Firefox '159\.0' isn't cached\. Cached: 161\.0, 160\.0, 99\.0" }
    Check 'cache: --rm refuses a path' { (CacheRun @('--rm', '..\xpi')).Code -ne 0 -and (Test-Path -LiteralPath (Join-Path $CC 'xpi')) }
    $null = CacheRun @('--rm', '99.0', '--dry-run')
    Check 'cache: --rm --dry-run removes nothing' { Test-Path -LiteralPath (Join-Path $ccf '99.0') }
    $c3 = CacheRun @('--rm', '99.0')
    Check 'cache: --rm removes a read-only version' { $c3.Code -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $ccf '99.0')) -and $c3.Err -match 'removed Firefox 99\.0' }
    Check '  ...and only that one' { (Test-Path -LiteralPath (Join-Path $ccf '160.0')) -and (Test-Path -LiteralPath (Join-Path $ccf '161.0')) }
    $null = CacheRun @('--clear', '--dry-run')
    Check 'cache: --clear --dry-run removes nothing' { Test-Path -LiteralPath (Join-Path $ccf '161.0') }
    $c4 = CacheRun @('--clear')
    Check 'cache: --clear removes every version and unfinished downloads' { $c4.Code -eq 0 -and -not (Test-Path -LiteralPath $ccf) -and $c4.Err -match 'removed every cached Firefox version \(161\.0, 160\.0\)' }
    Check '  ...and leaves the extension alone' { Test-Path -LiteralPath (Join-Path (Join-Path $CC 'xpi') 'snowflake-0.10.2.xpi') }
    $c5 = CacheRun @('--clear')
    Check 'cache: --clear when empty succeeds' { $c5.Code -eq 0 -and $c5.Err -match 'nothing to remove' }
    Check 'cache: listing an empty cache says so' { (CacheRun @()).Err -match 'none\. The next --firefox or --extension run will ask' }
    Check 'cache: --rm with nothing cached fails' { (CacheRun @('--rm', '161.0')).Code -ne 0 }
    Check 'cache: --ls without --cache rejected' { Rejects @('--ls') }
    Check 'cache: two operations rejected' { Rejects @('--cache', '--rm', '1.0', '--clear') }
    Check 'cache: --rm needs a version' { Rejects @('--cache', '--rm') }
    Check 'cache: --cache with --firefox rejected' { Rejects @('--cache', '--firefox') }
    Check 'help: describes --cache' { $h.Out -match '--rm VERSION' }

    # --- read-only installs --------------------------------------------------------------------------
    # The steps Plat-InstallFirefox takes after verification (a real install
    # needs a Mozilla-signed installer, so it's tested by hand).
    $script:Opt = New-Options
    $rx = Join-Path $T 'ro-x'; $rcore = Join-Path $rx 'core'
    New-Item -ItemType Directory -Path (Join-Path $rcore 'sub') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $rcore 'firefox.exe') -Value 'stub'
    Set-Content -LiteralPath (Join-Path (Join-Path $rcore 'sub') 'a.dll') -Value 'stub'
    $rdist = Join-Path $rcore 'distribution'
    Install-Policies $rdist
    Set-TreeReadOnly $rcore
    $rfiles = @(Get-ChildItem -LiteralPath $rcore -Recurse -Force -File)
    Check 'install: every file read-only' { $rfiles.Count -eq 3 -and -not ($rfiles | Where-Object { -not $_.IsReadOnly }) }
    $wrote = $true
    try { [IO.File]::AppendAllText((Join-Path $rcore 'firefox.exe'), 'x') } catch { $wrote = $false }
    Check 'install: firefox.exe refuses writes' { -not $wrote }
    $rdst = Join-Path $T 'ro-dst'; New-Item -ItemType Directory -Path $rdst | Out-Null
    Move-Item -LiteralPath $rcore -Destination (Join-Path $rdst 'core')
    $rcore = Join-Path $rdst 'core'; $rdist = Join-Path $rcore 'distribution'
    Check 'install: read-only tree moves into the cache' { Test-Path -LiteralPath (Join-Path $rcore 'firefox.exe') }
    # An outdated policies.json in a read-only install is replaced, and stays read-only.
    $rpol = Join-Path $rdist 'policies.json'
    Set-ItemProperty -LiteralPath $rpol -Name IsReadOnly -Value $false
    [IO.File]::WriteAllText($rpol, '{}')
    Set-ItemProperty -LiteralPath $rpol -Name IsReadOnly -Value $true
    Install-Policies $rdist
    Check 'install: policies refreshed in a read-only install' { [IO.File]::ReadAllText($rpol) -ceq [IO.File]::ReadAllText((Join-Path (Join-Path $Root 'lib') 'policies.json')) }
    Check '  ...and still read-only' { (Get-Item -LiteralPath $rpol).IsReadOnly }
    Remove-Tree $rdst
    Check 'install: read-only install removable (pruning, cleanup)' { -not (Test-Path -LiteralPath $rdst) }

    # --- log reader ------------------------------------------------------------------------------------
    $script:Opt = New-Options
    $script:ProfileDir = Join-Path $T 'logprof'; New-Item -ItemType Directory -Path $script:ProfileDir | Out-Null
    $mlog = Join-Path $script:ProfileDir 'moz.child-1.moz_log'
    $log = Join-Path $T 'redacted.log'
    [IO.File]::WriteAllText($log, '')
    [IO.File]::WriteAllText($mlog, "2026-01-01 00:00:00.000000 UTC - [Child 1: Main Thread]: I/console log: `"Snowflake: Starting snowflake`"`n2026-01-01 00:00:01.000000 UTC - [Child 1: Main Thread]: I/console log: `"Snowflake: Received:\n\nv=0\r\no=- 1 2 IN IP4 203.0.113.9\r\n`"`npeer 198.51.100.7 partial")
    $state = @{}
    $script:SawStart = $false; $script:SawInactive = $false
    Read-MozLogs $state $log $rules $false 2>$null
    $l1 = [IO.File]::ReadAllText($log)
    Check 'log reader keeps Snowflake lines' { $l1 -match 'Snowflake: Starting snowflake' -and $script:SawStart }
    Check 'log reader redacts SDP' { $l1 -match 'console log: "\[SDP redacted\]"' -and $l1 -notmatch '203\.0\.113' }
    Check 'log reader holds back an unfinished line' { $l1 -notmatch 'partial' }
    [IO.File]::AppendAllText($mlog, " line`n")
    Read-MozLogs $state $log $rules $false 2>$null
    $l2 = [IO.File]::ReadAllText($log)
    Check 'log reader completes it later, redacted' { $l2 -match 'peer <ip4> partial line' }
    # NAT type meaning on the terminal, as log_pipeline in lib/launch.sh.
    $nat = { param($types) ($types | ForEach-Object { "2026-01-01 00:00:02.000000 UTC - [Child 1: Main Thread]: I/console log: `"$_`"" }) -join "`n" }
    $script:LastNat = ''
    [IO.File]::AppendAllText($mlog, (& $nat @('NAT type: unknown', 'Setting NAT type: restricted', 'NAT type: restricted', 'Setting NAT type: unrestricted')) + "`n")
    $w = New-Object System.IO.StringWriter; $old = [Console]::Error; [Console]::SetError($w)
    try { Read-MozLogs $state $log $rules $false } finally { [Console]::SetError($old) }
    $n = $w.ToString()
    Check 'NAT unknown is not explained' { $n -notmatch '(?m)^Snowflake: NAT type unknown' }
    Check 'NAT restricted explained once' { ([regex]::Matches($n, '(?m)^Snowflake: NAT type restricted: normal for home networks')).Count -eq 1 }
    Check 'NAT unrestricted explained on the change' { $n -match '(?m)^Snowflake: NAT type unrestricted: your Snowflake can help any user' }
    Check 'NAT meanings not written to the log' { [IO.File]::ReadAllText($log) -notmatch 'Snowflake: NAT type (un)?restricted:' }
    # The page turning itself off at a reload (Tor's bug) vs. a user switching
    # it off, as turned_itself_off in lib/launch.sh.
    $sf = { param($lines) [IO.File]::AppendAllText($mlog, (($lines | ForEach-Object { "2026-01-01 00:00:03.000000 UTC - [Child 1: Main Thread]: I/console log: `"Snowflake: $_`"" }) -join "`n") + "`n") }
    $script:SawStart = $false; $script:SawReloadOff = $false
    & $sf @('== snowflake proxy ==', 'Starting snowflake', 'Polling broker..', 'Currently not active.')
    Read-MozLogs $state $log $rules $false 2>$null
    Check 'restart: a user switching it off is not a reload' { $script:SawStart -and -not $script:SawReloadOff }
    & $sf @('== snowflake proxy ==', 'Currently not active.')
    Read-MozLogs $state $log $rules $false 2>$null
    Check 'restart: the page reloading and coming back off is noticed' { $script:SawReloadOff }
    $script:SawStart = $false; $script:SawReloadOff = $false
    & $sf @('== snowflake proxy ==', 'Currently not active.')
    Read-MozLogs $state $log $rules $false 2>$null
    Check 'restart: not before Snowflake has started' { -not $script:SawReloadOff }
} finally {
    if (Test-Path $RegTest) { Remove-Item -Path $RegTest -Recurse -Force }
    Get-ChildItem -LiteralPath $T -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { $_.IsReadOnly = $false }
    Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output ''
Write-Output ("{0} passed, {1} failed" -f $script:Pass, $script:Fail)
if ($script:Fail -gt 0) { exit 1 } else { exit 0 }
