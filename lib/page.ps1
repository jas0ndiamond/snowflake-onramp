# lib/page.ps1 - the badge URL, the page and notes templates, and --generate-site.
# Dot-sourced by lib/common.ps1; mirrors lib/page.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

# --- URL and page ------------------------------------------------------------------------------

function Get-BadgeUrl {
    '{0}?ratelimit={1}&silent={2}&debug={3}' -f $script:BadgeUrl, $script:Opt.Ratelimit, $script:Opt.Silent, $script:Opt.Debug
}

function ConvertTo-HtmlText([string]$s) {
    $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;').Replace("'", '&#39;')
}

function Get-CapText {
    if ($script:Opt.Ratelimit -ceq 'off') { return 'no cap. Your Snowflake can use as much bandwidth as a user needs.' }
    [double]$b = Get-RatelimitBytes $script:Opt.Ratelimit
    # Same numbers and rounding as the awk printf in lib/page.sh.
    $kib = [math]::Truncate($b / 1024)
    $mbit = ($b * 8 / 1000000).ToString('0.0', $script:Inv)
    $gb = [math]::Round($b * 86400 * 30 / 1000000000, 0, [MidpointRounding]::ToEven).ToString('0', $script:Inv)
    "at most $kib KiB/s (about $mbit Mbit/s), upload and download combined. That is up to about $gb GB a month if it were busy all the time; it rarely is."
}

function Get-DebugText {
    if ($script:Opt.Debug -eq 1) {
        'Detailed logging is on: the Snowflake page writes extra technical detail to the browser console. It does not change what is shared.'
    } else { 'Detailed logging is off.' }
}

function Write-Utf8([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $script:Utf8NoBom) }

# Render-Template FILE OUT KEEP PAIRS - same output as render_template in
# lib/page.sh: keeps the <!--BEGIN name--> sections named in KEEP, drops
# the rest, and replaces each @@KEY@@ with the HTML-escaped value. PAIRS is
# a flat array: key, value, key, value, ...
function Render-Template([string]$file, [string]$out, [string[]]$keep, [string[]]$pairs) {
    $tplPath = Join-Path (Join-Path $script:Root 'page') $file
    $lines = [IO.File]::ReadAllText($tplPath, $script:Utf8NoBom) -split "`n"
    $kept = New-Object System.Collections.Generic.List[string]
    $skip = $false
    foreach ($l in $lines) {
        $m = [regex]::Match($l, '<!--BEGIN ([a-z]+)-->')
        if ($m.Success) { if ($keep -notcontains $m.Groups[1].Value) { $skip = $true }; continue }
        if ($l -cmatch '<!--END [a-z]+-->') { $skip = $false; continue }
        if (-not $skip) { $kept.Add($l) }
    }
    $text = ($kept -join "`n").TrimEnd("`n")
    for ($i = 0; $i + 1 -lt $pairs.Count; $i += 2) {
        $text = $text.Replace("@@$($pairs[$i])@@", (ConvertTo-HtmlText $pairs[$i + 1]))
    }
    Write-Utf8 $out ($text + "`n")
}

# Render-Page VARIANT OUT - the info page (local) or static site page (site).
function Render-Page([string]$variant, [string]$out) {
    if ($variant -ne 'local' -and $variant -ne 'site') { Die "unknown page variant $variant" }
    Render-Template 'index.html.in' $out @($variant) @('IFRAME_SRC', (Get-BadgeUrl), 'CAP_TEXT', (Get-CapText), 'DEBUG_TEXT', (Get-DebugText))
}

# Bandwidth ceilings at the cap, formatted as ceilings() in lib/page.sh
# (ties rounded to even, like awk's printf).
function Get-Ceilings {
    [double]$b = Get-RatelimitBytes $script:Opt.Ratelimit
    $r = { param($x, $d) [math]::Round($x, $d, [MidpointRounding]::ToEven).ToString(('0.' + ('0' * $d)).TrimEnd('.'), $script:Inv) }
    @{
        Rate  = "$([math]::Truncate($b / 1024)) KiB/s (about $(& $r ($b * 8 / 1000000) 1) Mbit/s)"
        Hour  = "$(& $r ($b * 3600 / 1000000) 0) MB"
        Day   = "$(& $r ($b * 86400 / 1000000000) 1) GB"
        Month = "$(& $r ($b * 86400 * 30 / 1000000000) 0) GB"
    }
}

function Get-LogText {
    if ($script:Opt.UnsafeLogging) {
        "This run's log is NOT redacted (--unsafe-logging): the log in $($script:LogDir) contains people's IP addresses."
    } else {
        "This run's log, with people's IP addresses removed, is kept for $($script:Opt.LogKeepDays) days in $($script:LogDir)."
    }
}

# Render-Notes OUT - the operating-notes tab for the separate-Firefox modes.
function Render-Notes([string]$out) {
    $c = @{ Rate = ''; Hour = ''; Day = ''; Month = '' }
    if ($script:Opt.Mode -eq 'extension') { $keep = @('extension') }
    elseif ($script:Opt.Ratelimit -ceq 'off') { $keep = @('page', 'uncapped') }
    else { $keep = @('page', 'capped'); $c = Get-Ceilings }
    Render-Template 'notes.html.in' $out $keep @('RATE', $c.Rate, 'PER_HOUR', $c.Hour, 'PER_DAY', $c.Day, 'PER_MONTH', $c.Month,
        'FIREFOX_VERSION', $script:FirefoxVersion, 'LOG_TEXT', (Get-LogText))
}

# --- static site -------------------------------------------------------------------------------

function Invoke-SiteMode {
    $dir = $script:Opt.SiteDir
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $dir = (Resolve-Path -LiteralPath $dir).ProviderPath
    $out = Join-Path $dir 'index.html'
    $tmp = Join-Path $dir ('.index.html.' + [IO.Path]::GetRandomFileName())
    try {
        Render-Page 'site' $tmp
        if ((Test-Path -LiteralPath $out) -and -not $script:Opt.Force) {
            $same = [IO.File]::ReadAllText($out) -ceq [IO.File]::ReadAllText($tmp)
            if (-not $same) { Die "$out already exists and is different. Use --force to replace it." }
        }
        Move-Item -LiteralPath $tmp -Destination $out -Force
    } finally {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    }
    Say "wrote $out"
    Say "  Snowflake page: $(Get-BadgeUrl)"
    Say 'Upload index.html to your web server. It is a single file with no other'
    Say 'assets. See doc/MANUAL.md (Static site) for recommended server headers.'
}
