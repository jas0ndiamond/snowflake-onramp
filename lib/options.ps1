# lib/options.ps1 - help text, option parsing and validation.
# Dot-sourced by lib/common.ps1; mirrors lib/options.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

# Show-Usage [-ToError]: -ToError for a usage mistake (stderr, as on Linux/macOS).
function Show-Usage([switch]$ToError) {
    $u = @"
Usage: start-windows.cmd [options]    (or: bin\snowflake.ps1 [options])

Helps people in censored countries reach Tor by running a Snowflake proxy.
With no options, opens the Snowflake page in your default browser.
The double-click files (start-*) run --firefox when given no options.

Where it runs:
  (no option)          Your default browser (or the first supported one found).
  --browser NAME       A specific installed browser, one of:
                       firefox, chrome, brave, vivaldi, opera, chromium, ddg.
  --list-browsers      Show the browsers found and which one is the default.
  --firefox            A separate, locked-down Firefox downloaded and verified
                       by this script. Starts without a click; logs kept.
                       Asks before downloading Firefox (about 90 MB).
    --info-page        With --firefox: show an explanation page around the
                       Snowflake switch instead of the bare switch.
  --extension          A separate Firefox with the latest Snowflake extension
                       from addons.mozilla.org. The extension has no
                       bandwidth cap.
  --generate-site DIR  Write DIR\index.html, a page you can put on any web
                       server so visitors can run a Snowflake. Opens nothing.
    --force            Overwrite an existing DIR\index.html.

Downloaded Firefox versions (up to 6 kept, for --firefox and --extension):
  --cache              List them (same as --cache --ls).
    --ls, -ls          List them, with their sizes.
    --rm VERSION       Remove one, e.g. --rm 160.0.
    --clear            Remove them all.
                       A removed version is downloaded again when next needed.

Snowflake page settings (not used by --extension):
  --ratelimit N        Bandwidth cap, upload+download combined, bytes/s
                       (k = KiB, m = MiB). Default: 256k (~2 Mbit/s).
                       Minimum 10k. "off" needs --allow-uncapped.
  --allow-uncapped     Permit --ratelimit off.
  --debug, --no-debug  More detail in the page's log. Default: on.
  --silent, --no-silent
                       Don't / do ask "leave page?" when closing while a user
                       is connected. Default: ask (--no-silent).

Separate-Firefox options (--firefox, --extension):
  -q, --quiet          Don't ask before downloading Firefox; answer yes.
  --keep               Keep the profile (default: deleted on exit).
  --offline            Use the newest cached Firefox; don't check for updates.
  --proxy URL          LAN proxy for web traffic: http://HOST:PORT or
                       socks5://HOST:PORT. WebRTC to users never uses it.
  --proxy-only-webrtc  TESTING ONLY: force WebRTC through the proxy (stops
                       Snowflake serving users).
  --log-dir DIR        Log directory. Default:
                       $($script:DefaultLogDir)
  --log-keep-days N    Delete logs older than N days (default: 7).
  --unsafe-logging     Keep users' IP addresses in the log.

General:
  --verbose            Show every setting as it is applied.
  --dry-run            Prepare everything, print what would run, don't start.
  -h, --help           Show this help.
"@
    if ($ToError) { [Console]::Error.WriteLine($u) } else { [Console]::Out.WriteLine($u) }
}

# --- options --------------------------------------------------------------------------------

function New-Options {
    [pscustomobject]@{
        Mode = 'browser'; Browser = ''; InfoPage = $false; SiteDir = ''; Force = $false
        Ratelimit = $script:DefaultRatelimit; AllowUncapped = $false; Debug = 1; Silent = 0
        SetPageFlags = $false; Keep = $false; Offline = $false; Proxy = ''; ProxyOnlyWebrtc = $false
        UnsafeLogging = $false; LogKeepDays = 7; DryRun = $false; Verbose = $false; AssumeYes = $false; CacheOp = ''; CacheId = ''
        FirefoxOnly = @(); ProxyScheme = ''; ProxyHost = ''; ProxyPort = 0
    }
}

function Get-RatelimitBytes([string]$spec) {
    if ($spec -cnotmatch '^([0-9]{1,9})([kKmM]?)$') { return $null }
    [long]$n = [long]$Matches[1]
    switch -CaseSensitive ($Matches[2]) {
        { $_ -eq 'k' -or $_ -eq 'K' } { $n = $n * 1024 }
        { $_ -eq 'm' -or $_ -eq 'M' } { $n = $n * 1024 * 1024 }
    }
    return $n
}

function Test-Ratelimit([string]$spec) {
    if ($spec -ceq 'off') {
        if (-not $script:Opt.AllowUncapped) { Die "--ratelimit off removes the bandwidth cap; add --allow-uncapped to confirm" }
        return
    }
    $b = Get-RatelimitBytes $spec
    if ($null -eq $b) { Die "invalid --ratelimit '$spec' (expected e.g. 256k, 1m, 65536)" }
    if ($b -lt $script:MinRatelimitBytes) { Die "--ratelimit '$spec' is below the minimum of 10k" }
}

function Set-ProxyOption([string]$url) {
    $re = '^(http|socks5)://(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?):([0-9]{1,5})$'
    if ($url -cnotmatch $re) { Die "invalid --proxy '$url' (expected http://HOST:PORT or socks5://HOST:PORT)" }
    $script:Opt.ProxyScheme = $Matches[1]
    $script:Opt.ProxyHost = $Matches[2].TrimStart('[').TrimEnd(']')
    $p = [int]$Matches[4]
    if ($p -lt 1 -or $p -gt 65535) { Die "proxy port out of range in '$url'" }
    $script:Opt.ProxyPort = $p
}

function Set-Mode([string]$m) {
    if ($script:Opt.Mode -ne 'browser' -and $script:Opt.Mode -ne $m) {
        Die "choose only one of --firefox, --extension, --generate-site, --list-browsers, --cache"
    }
    $script:Opt.Mode = $m
}

function Set-CacheOp([string]$op) {
    if ($script:Opt.CacheOp -and $script:Opt.CacheOp -ne $op) { Die 'choose only one of --ls, --rm, --clear' }
    $script:Opt.CacheOp = $op
}

function Read-Arguments([string[]]$argv) {
    $script:Opt = New-Options
    if (-not (Test-Path variable:script:DefaultLogDir)) { $script:DefaultLogDir = $script:LogDir }
    $o = $script:Opt
    $i = 0
    $need = {
        param($name)
        if ($i + 1 -ge $argv.Count -or [string]::IsNullOrEmpty($argv[$i + 1])) { Die "$name needs a value" }
    }
    while ($i -lt $argv.Count) {
        $a = $argv[$i]
        switch -CaseSensitive ($a) {
            '--firefox' { Set-Mode 'firefox' }
            '--extension' { Set-Mode 'extension' }
            '--generate-site' { & $need $a; Set-Mode 'site'; $i++; $o.SiteDir = $argv[$i] }
            '--list-browsers' { Set-Mode 'list' }
            '--cache' { Set-Mode 'cache' }
            { $_ -eq '-ls' -or $_ -eq '--ls' } { Set-CacheOp 'ls' }
            '--rm' { & $need $a; Set-CacheOp 'rm'; $i++; $o.CacheId = $argv[$i] }
            '--clear' { Set-CacheOp 'clear' }
            '--browser' { & $need $a; $i++; $o.Browser = $argv[$i] }
            '--info-page' { $o.InfoPage = $true }
            '--force' { $o.Force = $true }
            '--ratelimit' { & $need $a; $i++; $o.Ratelimit = $argv[$i]; $o.SetPageFlags = $true }
            '--allow-uncapped' { $o.AllowUncapped = $true }
            '--debug' { $o.Debug = 1; $o.SetPageFlags = $true }
            '--no-debug' { $o.Debug = 0; $o.SetPageFlags = $true }
            '--silent' { $o.Silent = 1; $o.SetPageFlags = $true }
            '--no-silent' { $o.Silent = 0; $o.SetPageFlags = $true }
            { $_ -eq '-q' -or $_ -eq '--quiet' } { $o.AssumeYes = $true; $o.FirefoxOnly += $a }
            '--keep' { $o.Keep = $true; $o.FirefoxOnly += $a }
            '--offline' { $o.Offline = $true; $o.FirefoxOnly += $a }
            '--proxy' { & $need $a; $i++; $o.Proxy = $argv[$i]; $o.FirefoxOnly += $a }
            '--proxy-only-webrtc' { $o.ProxyOnlyWebrtc = $true; $o.FirefoxOnly += $a }
            '--log-dir' { & $need $a; $i++; $script:LogDir = $argv[$i]; $o.FirefoxOnly += $a }
            '--log-keep-days' { & $need $a; $i++; $o.LogKeepDays = $argv[$i]; $o.FirefoxOnly += $a }
            '--unsafe-logging' { $o.UnsafeLogging = $true; $o.FirefoxOnly += $a }
            '--verbose' { $o.Verbose = $true }
            '--dry-run' { $o.DryRun = $true }
            { $_ -eq '-h' -or $_ -eq '--help' } { Show-Usage; throw [SfbExit]::new('help', 0) }
            default { Show-Usage -ToError; Die "unknown option: $a" }
        }
        $i++
    }
    Test-Ratelimit $o.Ratelimit
    if ("$($o.LogKeepDays)" -notmatch '^[0-9]{1,4}$') { Die "--log-keep-days must be a whole number of days" }
    $o.LogKeepDays = [int]$o.LogKeepDays
    if ($o.Proxy) { Set-ProxyOption $o.Proxy }
    elseif ($o.ProxyOnlyWebrtc) { Die "--proxy-only-webrtc needs --proxy" }
    if ($o.FirefoxOnly.Count -gt 0 -and $o.Mode -ne 'firefox' -and $o.Mode -ne 'extension') {
        $verb = if ($o.FirefoxOnly.Count -eq 1) { 'works' } else { 'work' }
        Die "$($o.FirefoxOnly -join ' ') only $verb with --firefox or --extension"
    }
    if ($o.InfoPage -and $o.Mode -ne 'firefox') { Die "--info-page only works with --firefox" }
    if ($o.Force -and $o.Mode -ne 'site') { Die "--force only works with --generate-site" }
    if ($o.CacheOp -and $o.Mode -ne 'cache') { Die '--ls, --rm and --clear only work with --cache' }
    if ($o.Mode -eq 'cache' -and -not $o.CacheOp) { $o.CacheOp = 'ls' }
    if ($o.Browser) {
        if ($o.Mode -ne 'browser') { Die "--browser can't be combined with --firefox, --extension, --generate-site, --list-browsers or --cache" }
        if ($o.Browser -cnotmatch '^[a-z]+$') { Die "invalid --browser '$($o.Browser)'" }
    }
    if ($o.Mode -eq 'firefox' -or $o.Mode -eq 'extension') { $o.Verbose = $true }
}
