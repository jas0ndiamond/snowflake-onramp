# lib/cache.ps1 - --cache: list and remove cached Firefox versions.
# Dot-sourced by lib/common.ps1; mirrors lib/cache.sh. PowerShell 5.1-safe like
# the rest (see lib/common.ps1).

# --- the Firefox cache (--cache) ------------------------------------------------------------
# Only Firefox versions; the extension is always the latest and not managed here.

# Every cached Firefox version folder, newest first (complete or not, so a
# broken one can still be removed).
function Get-CachedFirefoxVersions {
    $d = Join-Path $script:CacheDir 'firefox'
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    @(Get-ChildItem -LiteralPath $d -Directory | Where-Object { $_.Name -match $script:VersionRe } |
        ForEach-Object { $_.Name } | Sort-Object { Compare-VersionKey $_ } -Descending)
}

function Format-Size([string]$path) {
    $b = (Get-ChildItem -LiteralPath $path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    if ($null -eq $b) { $b = 0 }
    if ($b -ge 1MB) { return ('{0} MB' -f [math]::Round($b / 1MB)) }
    return ('{0} KB' -f [math]::Ceiling($b / 1KB))
}

function Invoke-CacheMode {
    $fdir = Join-Path $script:CacheDir 'firefox'
    $vers = @(Get-CachedFirefoxVersions)
    switch ($script:Opt.CacheOp) {
        'ls' {
            Say "Firefox versions kept in ${fdir}:"
            if ($vers.Count -eq 0) { Say '  none. The next --firefox or --extension run will ask to download one.'; return }
            $note = '  (newest; used by --offline)'
            foreach ($v in $vers) {
                [Console]::Error.WriteLine(('  {0,-12} {1,7}{2}' -f $v, (Format-Size (Join-Path $fdir $v)), $note))
                $note = ''
            }
        }
        'rm' {
            $id = $script:Opt.CacheId
            if ($vers -cnotcontains $id) {
                if ($vers.Count -eq 0) { Die "no Firefox version is cached, so there is no '$id' to remove." }
                Die "Firefox '$id' isn't cached. Cached: $($vers -join ', ') (see --cache --ls)."
            }
            $path = Join-Path $fdir $id
            if ($script:Opt.DryRun) { Say "would remove Firefox $id ($path)"; return }
            Remove-Tree $path
            if (Test-Path -LiteralPath $path) { Die "could not remove Firefox $id ($path). If Snowflake is running from it, close it and try again." }
            Say "removed Firefox $id"
        }
        'clear' {
            if (-not (Test-Path -LiteralPath $fdir)) { Say 'no Firefox version is cached; nothing to remove.'; return }
            if ($script:Opt.DryRun) {
                if ($vers.Count -gt 0) { Say "would remove ${fdir}: Firefox $($vers -join ', '), and any unfinished download" }
                else { Say "would remove $fdir (it holds no complete version)" }
                return
            }
            # The whole folder, so unfinished downloads (.download.*) go too.
            Remove-Tree $fdir
            if (Test-Path -LiteralPath $fdir) { Die "could not remove everything in $fdir. If Snowflake is running, close it and try again." }
            if ($vers.Count -gt 0) { Say "removed every cached Firefox version ($($vers -join ', '))" }
            else { Say "removed $fdir (it held no complete version)" }
        }
    }
}
