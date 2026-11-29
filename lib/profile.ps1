# lib/profile.ps1 - the separate Firefox profile: prefs, consent, info and notes pages.
# Dot-sourced by lib/common.ps1; mirrors lib/profile.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

function New-Profile {
    if ($script:Opt.Keep) {
        $d = Join-Path $script:DataDir 'profiles'
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        $script:ProfileDir = Join-Path $d ('{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $PID)
        New-Item -ItemType Directory -Path $script:ProfileDir | Out-Null
        Detail "profile: new kept profile $($script:ProfileDir) (--keep)"
    } else {
        $script:ProfileDir = Join-Path $script:RuntimeDir ('snowflake-ff.' + [IO.Path]::GetRandomFileName().Replace('.', ''))
        New-Item -ItemType Directory -Path $script:ProfileDir | Out-Null
        $script:ProfileIsTemp = $true
        Detail "profile: new temporary profile $($script:ProfileDir) (deleted on exit)"
    }
}

function Write-Prefs {
    $p = Join-Path $script:ProfileDir 'user.js'
    Copy-Item -LiteralPath (Join-Path (Join-Path $script:Root 'lib') 'user.js') -Destination $p
    $n = @(Select-String -LiteralPath $p -Pattern '^user_pref\(').Count
    Detail "prefs: $n prefs from lib/user.js (telemetry, first-run dialogs, prefetch off; HTTPS-only; WebRTC on)"
    $add = New-Object System.Collections.Generic.List[string]
    if ($script:Opt.Mode -eq 'extension') {
        $add.Add(''); $add.Add('// --- --extension: load the Snowflake extension from the profile ---')
        $add.Add('user_pref("extensions.autoDisableScopes", 0);')
        $add.Add('user_pref("extensions.webextensions.ExtensionStorageIDB.enabled", false);')
        Detail 'prefs: extension loaded from the profile, JSON extension storage'
    }
    if ($script:Opt.InfoPage) {
        $add.Add(''); $add.Add('// --- --info-page: the Snowflake page runs in an iframe of a local page ---')
        $add.Add('user_pref("network.cookie.cookieBehavior", 4);')
        Detail 'prefs: cookieBehavior 4 so the framed Snowflake page sees its consent'
    }
    $o = $script:Opt
    if ($o.Proxy) {
        $add.Add(''); $add.Add("// --- LAN proxy (--proxy $($o.Proxy)) ---")
        $add.Add('user_pref("network.proxy.type", 1);')
        if ($o.ProxyScheme -eq 'http') {
            $add.Add("user_pref(`"network.proxy.http`", `"$($o.ProxyHost)`");")
            $add.Add("user_pref(`"network.proxy.http_port`", $($o.ProxyPort));")
            $add.Add("user_pref(`"network.proxy.ssl`", `"$($o.ProxyHost)`");")
            $add.Add("user_pref(`"network.proxy.ssl_port`", $($o.ProxyPort));")
        } else {
            $add.Add("user_pref(`"network.proxy.socks`", `"$($o.ProxyHost)`");")
            $add.Add("user_pref(`"network.proxy.socks_port`", $($o.ProxyPort));")
            $add.Add('user_pref("network.proxy.socks_version", 5);')
            $add.Add('user_pref("network.proxy.socks_remote_dns", true);')
        }
        if ($o.ProxyOnlyWebrtc) {
            $add.Add('// TESTING ONLY: rejects WebRTC UDP; Snowflake cannot serve clients.')
            $add.Add('user_pref("media.peerconnection.ice.proxy_only", true);')
        }
        Detail "prefs: LAN proxy $($o.ProxyScheme) $($o.ProxyHost):$($o.ProxyPort) for broker/relay traffic (WebRTC UDP still goes direct)"
        if ($o.ProxyOnlyWebrtc) { Warn '--proxy-only-webrtc: WebRTC UDP is blocked; Snowflake cannot serve clients (testing only)' }
    } else {
        Detail 'prefs: no LAN proxy (direct connection)'
    }
    if ($add.Count -gt 0) { [IO.File]::AppendAllText($p, (($add -join "`n") + "`n"), $script:Utf8NoBom) }
}

function Set-ExtensionConsent {
    $data = Join-Path (Join-Path $script:ProfileDir 'browser-extension-data') $script:ExtGuid
    $ext = Join-Path $script:ProfileDir 'extensions'
    New-Item -ItemType Directory -Path $data -Force | Out-Null
    New-Item -ItemType Directory -Path $ext -Force | Out-Null
    Copy-Item -LiteralPath $script:Xpi -Destination (Join-Path $ext "$($script:ExtGuid).xpi")
    Write-Utf8 (Join-Path $data 'storage.js') '{"snowflake-consented":true,"snowflake-enabled":true}'
    Detail 'extension: installed into the profile, consent pre-seeded (snowflake-consented=true)'
}

function Write-InfoPage {
    $d = Join-Path $script:ProfileDir 'sfb-page'
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    $f = Join-Path $d 'index.html'
    Render-Page 'local' $f
    Detail "info page: $f"
    return ([Uri]$f).AbsoluteUri
}

# Allowed by the policy's WebsiteFilter exception file:///*/sfb-page/notes.html.
function Write-NotesPage {
    $d = Join-Path $script:ProfileDir 'sfb-page'
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    $f = Join-Path $d 'notes.html'
    Render-Notes $f
    Detail "notes page: $f"
    return ([Uri]$f).AbsoluteUri
}
