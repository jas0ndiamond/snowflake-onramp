# lib/extension.ps1 - --extension: the Snowflake add-on download and checks.
# Dot-sourced by lib/common.ps1; mirrors lib/extension.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

function Resolve-Extension {
    $xdir = Join-Path $script:CacheDir 'xpi'
    New-Item -ItemType Directory -Path $xdir -Force | Out-Null
    if (-not $script:Opt.Offline) {
        $meta = $null
        try { $meta = Invoke-SfbJson $script:AmoApiUrl } catch { $meta = $null }
        if ($meta) {
            if ($meta.guid -ne $script:ExtGuid) { Die 'addons.mozilla.org returned an unexpected add-on' }
            $v = "$($meta.current_version.version)"; $url = "$($meta.current_version.file.url)"; $hash = "$($meta.current_version.file.hash)"
        } else { $v = ''; $url = ''; $hash = '' }
        if ($v -match $script:ExtVersionRe -and $url.StartsWith('https://addons.mozilla.org/') -and $hash -match '^sha256:[0-9a-f]{64}$') {
            $want = $hash.Substring(7)
            $dst = Join-Path $xdir "snowflake-$v.xpi"
            if (-not (Test-Path -LiteralPath $dst)) {
                Say "downloading the Snowflake extension $v..."
                $tmp = Join-Path $xdir ('.download.' + [IO.Path]::GetRandomFileName())
                $ok = $false
                try { Invoke-SfbDownload $url $tmp; $ok = ((Get-Sha256 $tmp) -eq $want) } catch { $ok = $false }
                if ($ok) {
                    Write-Utf8 "$dst.sha256" "$want`n"
                    Move-Item -LiteralPath $tmp -Destination $dst -Force
                } else {
                    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
                    Warn 'downloading or checking the extension failed; using a cached copy if there is one'
                }
            }
        } else {
            Warn 'could not get the latest extension version from addons.mozilla.org; using a cached copy'
        }
    }
    $best = Get-ChildItem -LiteralPath $xdir -Filter 'snowflake-*.xpi' -File | ForEach-Object {
        $v = $_.Name.Substring(10, $_.Name.Length - 14)
        if ($v -match $script:ExtVersionRe -and (Test-Path -LiteralPath "$($_.FullName).sha256")) { $v }
    } | Sort-Object { Compare-VersionKey $_ } | Select-Object -Last 1
    if (-not $best) { Die 'no Snowflake extension available (download failed and nothing cached)' }
    $script:ExtVersion = $best
    $script:Xpi = Join-Path $xdir "snowflake-$best.xpi"
    $want = ([IO.File]::ReadAllText("$($script:Xpi).sha256")).Trim()
    if ($want -notmatch '^[0-9a-f]{64}$' -or (Get-Sha256 $script:Xpi) -ne $want) {
        Die "cached extension $($script:Xpi) does not match its recorded hash; delete it and try again"
    }
    Detail "extension: Snowflake $best (sha256 checked; Firefox checks Mozilla's signature)"
}
