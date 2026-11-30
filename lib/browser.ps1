# lib/browser.ps1 - the default-browser mode and --list-browsers.
# Dot-sourced by lib/common.ps1; mirrors lib/browser.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

# --- default browser mode ----------------------------------------------------------------------

# Browsers come from Plat-DetectBrowsers as objects with Id, Name, Target.
function Select-Browser($list, [string]$def) {
    if ($script:Opt.Browser) {
        $b = $list | Where-Object { $_.Id -eq $script:Opt.Browser } | Select-Object -First 1
        if (-not $b) { Die "browser '$($script:Opt.Browser)' was not found. Run with --list-browsers to see what is installed." }
        return $b
    }
    if ($def -and -not $def.StartsWith('unsupported:')) {
        $b = $list | Where-Object { $_.Id -eq $def } | Select-Object -First 1
        if ($b) { return $b }
    }
    foreach ($id in $script:BrowserPreference) {
        $b = $list | Where-Object { $_.Id -eq $id } | Select-Object -First 1
        if ($b) { return $b }
    }
    return $null
}

function Invoke-ListBrowsers {
    $list = @(Plat-DetectBrowsers)
    $def = Plat-DefaultBrowser
    if ($list.Count -eq 0) { Say 'no supported browser found. Use --firefox to download a separate Firefox.'; return }
    Say 'browsers found (id, name):'
    foreach ($b in $list) {
        $mark = ''
        if ($b.Id -eq $def) { $mark = '  (default)' }
        [Console]::Error.WriteLine(('  {0,-9} {1}{2}' -f $b.Id, $b.Name, $mark))
    }
    if ($def -and $def.StartsWith('unsupported:')) { Say "your default browser, $($def.Substring(12)), isn't used for Snowflake." }
    elseif (-not $def) { Say 'your default browser could not be determined.' }
}

function Invoke-BrowserMode {
    $url = Get-BadgeUrl
    $list = @(Plat-DetectBrowsers)
    $def = Plat-DefaultBrowser
    $b = Select-Browser $list $def
    if (-not $b) { Die 'no browser that can run Snowflake was found. Install Firefox or Chrome, or run again with --firefox to use a separate Firefox.' }
    if ($script:Opt.Browser) { $why = '(you chose it)' }
    elseif ($b.Id -eq $def) { $why = '(your default browser)' }
    elseif ($def -and $def.StartsWith('unsupported:')) { $why = "(your default browser, $($def.Substring(12)), isn't used for Snowflake)" }
    elseif (-not $def) { $why = "(couldn't tell which browser is your default)" }
    else { $why = "(your default browser couldn't be used)" }
    Say "opening the Snowflake page in $($b.Name) ${why}:"
    Say "  $url"
    if ($script:Opt.DryRun) {
        [Console]::Out.WriteLine("browser: $($b.Id)")
        [Console]::Out.WriteLine("url:     $url")
        return
    }
    try { Plat-OpenBrowser $b $url } catch { Die "could not open $($b.Name). Open this address in a browser yourself: $url" }
    Say ''
    Say '- Click the "Enabled" switch on the page to start helping. A bug in Tor''s page makes'
    Say '  it forget this whenever the page loads: switch it on again after each reload.'
    Say '- Keep that tab open, in its own window, not minimised. Closing it stops your Snowflake.'
    Say '- Keep the computer awake. Sleep, hibernation or shutting down stops your Snowflake,'
    Say "  and it doesn't start again by itself: open the page again afterwards."
    if ($script:Opt.Ratelimit -ceq 'off') { Warn 'no bandwidth cap (--ratelimit off).' } else { Say "- Bandwidth: $(Get-CapText)" }
    Say '- The page reloads itself every 24 hours to get updates, and that turns it off (the'
    Say '  same bug): check the switch daily and turn it on again. For a Snowflake that turns'
    Say '  itself back on, use --firefox.'
    Say 'You can close this window now; the browser keeps running Snowflake.'
}
