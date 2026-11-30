# platform/windows.ps1 - Windows parts of snowflake.ps1. Dot-sourced after
# lib/common.ps1; provides the Plat-* functions the lib\*.ps1 files call.

# Mozilla's Authenticode signer (checked on Windows 10, 2026-11-11,
# Firefox 160.0): CN=Mozilla Corporation, OU=Firefox Engineering Operations,
# O=Mozilla Corporation, ..., chained to DigiCert Trusted Root G4.
$script:MozSignerCN = 'Mozilla Corporation'
$script:MozSignerO = 'Mozilla Corporation'

# Moves %LOCALAPPDATA%\snowflake-browser (the project's old name) to the new
# folder, once: only if the new one doesn't exist yet and no test hook
# redirects a folder. A failure only warns.
function Move-OldFolders {
    if ($env:SFB_CACHE_DIR -or $env:SFB_DATA_DIR -or $env:SFB_LOG_DIR) { return }
    $old = Join-Path $env:LOCALAPPDATA 'snowflake-browser'
    if (-not (Test-Path -LiteralPath $old) -or (Test-Path -LiteralPath $script:AppBase)) { return }
    try {
        Move-Item -LiteralPath $old -Destination $script:AppBase -ErrorAction Stop
        Detail "moved $old to $($script:AppBase) (the project's new name)"
    } catch {
        Warn "could not move $old to $($script:AppBase). It can be deleted; anything needed is downloaded again."
    }
}

function Plat-Init {
    # SFB_* variables are test hooks, not user settings.
    $base = Join-Path $env:LOCALAPPDATA 'snowflake-onramp'
    $script:AppBase = $base
    $script:CacheDir = $env:SFB_CACHE_DIR; if (-not $script:CacheDir) { $script:CacheDir = Join-Path $base 'cache' }
    $script:DataDir = $env:SFB_DATA_DIR; if (-not $script:DataDir) { $script:DataDir = Join-Path $base 'data' }
    $script:LogDir = $env:SFB_LOG_DIR; if (-not $script:LogDir) { $script:LogDir = Join-Path $base 'logs' }
    $script:RuntimeDir = $env:SFB_RUNTIME_DIR; if (-not $script:RuntimeDir) { $script:RuntimeDir = [IO.Path]::GetTempPath().TrimEnd('\') }
    $script:PolicyRegRoots = @('HKLM:\Software\Policies\Mozilla\Firefox', 'HKCU:\Software\Policies\Mozilla\Firefox')
    if ($env:SFB_POLICY_REG) { $script:PolicyRegRoots = @($env:SFB_POLICY_REG) }
    # The machine's native architecture. $env:PROCESSOR_ARCHITECTURE describes
    # this PowerShell process, which can be emulated x64 (or 32-bit) on an ARM
    # or 64-bit machine; the Session Manager value is the hardware's.
    $script:Machine = $env:SFB_ARCH
    if (-not $script:Machine) {
        $script:Machine = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' 'PROCESSOR_ARCHITECTURE'
    }
    if (-not $script:Machine) { $script:Machine = $env:PROCESSOR_ARCHITECTURE }
    $script:FfPlatform = $null
    switch ($script:Machine) {
        'AMD64' { $script:FfPlatform = 'win64' }
        'ARM64' { $script:FfPlatform = 'win64-aarch64' }
    }
    # Old Windows PowerShell may not offer TLS 1.2 by default.
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
}

# --- downloads ---------------------------------------------------------------------------

function Invoke-SfbDownload([string]$url, [string]$out) {
    $curl = Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($curl) {
        & $curl.Source --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 20 -o $out $url
        if ($LASTEXITCODE -ne 0) { throw "download failed: $url" }
    } else {
        $old = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
        try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $out } finally { $ProgressPreference = $old }
    }
}

function Invoke-SfbJson([string]$url) {
    $tmp = Join-Path $script:RuntimeDir ('sfb-json.' + [IO.Path]::GetRandomFileName())
    try {
        Invoke-SfbDownload $url $tmp
        return ([IO.File]::ReadAllText($tmp) | ConvertFrom-Json)
    } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }
}

# --- dependencies and policies -----------------------------------------------------------

function Plat-Deps([string]$mode) {
    if ($mode -eq 'browser' -or $mode -eq 'list' -or $mode -eq 'site') { return }
    $v = [Environment]::OSVersion.Version
    if ($v.Major -lt 10) {
        Say 'a separate Firefox needs Windows 10 or later. Nothing was changed on your computer.'
        Say '(Run without --firefox/--extension to use your own browser instead.)'
        throw [SfbExit]::new('deps', 1)
    }
    if (-not $script:FfPlatform) {
        Say "a separate Firefox needs 64-bit Windows (Intel/AMD or ARM); this computer is '$($script:Machine)'. Nothing was changed on your computer."
        Say '(Run without --firefox/--extension to use your own browser instead.)'
        throw [SfbExit]::new('deps', 1)
    }
    Detail "Firefox build: $($script:FfPlatform)"
    if ($mode -eq 'firefox' -and -not (Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\winsqlite3.dll'))) {
        Warn "Windows' built-in SQLite (winsqlite3.dll) is missing, so consent can't be pre-set: click the Enabled switch once when the page opens."
    }
}

# Firefox merges Group Policy with policies.json; Group Policy wins when
# both set the same top-level policy (EnterprisePoliciesParent
# CombinedProvider). Refuse only if one of ours is overridden.
function Plat-PolicyCheck {
    $ours = Get-PolicyNames
    $clash = @()
    foreach ($root in $script:PolicyRegRoots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $names = @()
        $names += (Get-Item -LiteralPath $root).Property
        $names += Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName }
        foreach ($n in $names) {
            if (-not $n) { continue }
            # An empty key (no values, no subkeys) sets nothing.
            $item = Join-Path $root $n
            $isEmptyKey = (Test-Path -LiteralPath $item) -and -not (Get-Item -LiteralPath $item).Property -and -not (Get-ChildItem -LiteralPath $item -ErrorAction SilentlyContinue)
            if ($ours -contains $n -and -not $isEmptyKey) { $clash += "$n ($root)" }
        }
    }
    if ($clash.Count -gt 0) {
        Die "this computer's Group Policy for Firefox overrides this launcher's: $($clash -join ', '). Run without --firefox to use your own browser."
    }
}

# --- Firefox download and verification ----------------------------------------------------

function Plat-FirefoxBin([string]$ver) { Join-Path (Join-Path (Join-Path (Join-Path $script:CacheDir 'firefox') $ver) 'core') 'firefox.exe' }
function Plat-DistDir([string]$ver) { Join-Path (Join-Path (Join-Path (Join-Path $script:CacheDir 'firefox') $ver) 'core') 'distribution' }

function Test-MozillaSignature([string]$path) {
    $sig = Get-AuthenticodeSignature -LiteralPath $path
    if ($sig.Status -ne 'Valid') { Warn "$path signature status: $($sig.Status)"; return $false }
    $subject = $sig.SignerCertificate.Subject
    $cn = $sig.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
    if ($cn -ne $script:MozSignerCN -or $subject -notmatch "(^|, )O=$([regex]::Escape($script:MozSignerO))(,|$)") {
        Warn "$path is signed by '$subject', not Mozilla"
        return $false
    }
    return $true
}

# Returns $true on success. Leaves nothing behind on failure.
function Plat-InstallFirefox([string]$ver) {
    $base = "$($script:ReleasesUrl)/$ver"
    $fdir = Join-Path $script:CacheDir 'firefox'
    New-Item -ItemType Directory -Path $fdir -Force | Out-Null
    $tmp = Join-Path $fdir ('.download.' + [IO.Path]::GetRandomFileName())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $exe = Join-Path $tmp "Firefox Setup $ver.exe"
        try {
            Invoke-SfbDownload "$base/SHA512SUMS" (Join-Path $tmp 'SHA512SUMS')
            Invoke-SfbDownload "$base/$($script:FfPlatform)/en-US/Firefox%20Setup%20$ver.exe" $exe
        } catch { Warn "$_"; return $false }
        # SHA512SUMS is authenticated by HTTPS only here; the Authenticode
        # checks below are the real verification on Windows.
        $want = $null
        foreach ($l in [IO.File]::ReadAllLines((Join-Path $tmp 'SHA512SUMS'))) {
            if ($l.Length -gt 130 -and $l.Substring(130) -ceq "$($script:FfPlatform)/en-US/Firefox Setup $ver.exe") { $want = $l.Substring(0, 128) }
        }
        $got = Get-FileDigest $exe 'SHA512'
        if (-not $want -or $want -ne $got) { Warn "SHA512 mismatch for Firefox Setup $ver.exe; download discarded"; return $false }
        if (-not (Test-MozillaSignature $exe)) { Warn "verification FAILED for Firefox $ver; download discarded"; return $false }
        $x = Join-Path $tmp 'x'
        # The full installer extracts its files without installing anything.
        # The path must NOT be quoted: the installer takes the rest of the
        # command line as the path, spaces included, and fails on quotes
        # (tested on Windows 10, Firefox 160.0).
        $p = Start-Process -FilePath $exe -ArgumentList "/ExtractDir=$x" -Wait -PassThru -WindowStyle Hidden
        $ff = Join-Path (Join-Path $x 'core') 'firefox.exe'
        if ($p.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $ff)) { Warn "extracting Firefox $ver failed"; return $false }
        if (-not (Test-MozillaSignature $ff)) { Warn "verification FAILED for Firefox $ver (firefox.exe)"; return $false }
        Detail "verified Firefox $ver (Authenticode signature by Mozilla Corporation, SHA512 match)"
        Install-Policies (Join-Path (Join-Path $x 'core') 'distribution')
        Set-TreeReadOnly (Join-Path $x 'core')
        $dst = Join-Path $fdir $ver
        if (Test-Path -LiteralPath $dst) { return (Test-Path -LiteralPath (Plat-FirefoxBin $ver)) }
        New-Item -ItemType Directory -Path $dst | Out-Null
        Move-Item -LiteralPath (Join-Path $x 'core') -Destination (Join-Path $dst 'core')
        return $true
    } finally {
        Remove-Tree $tmp
    }
}

# --- consent -----------------------------------------------------------------------------

# The badge upgrades a legacy cookie snowflake-allow=1 into its consent
# flag (see seed_consent in lib/profile.sh). Written with Windows' built-in
# SQLite library, so no extra download is needed.
function Plat-SeedConsent([string]$profileDir) {
    $dll = Join-Path $env:SystemRoot 'System32\winsqlite3.dll'
    if (-not (Test-Path -LiteralPath $dll)) { return }
    if (-not ('Sfb.WinSqlite' -as [type])) {
        Add-Type -Namespace Sfb -Name WinSqlite -MemberDefinition @'
[DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
public static extern int sqlite3_open16([MarshalAs(UnmanagedType.LPWStr)] string filename, out IntPtr db);
[DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
public static extern int sqlite3_exec(IntPtr db, byte[] sql, IntPtr callback, IntPtr arg, out IntPtr errmsg);
[DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
public static extern int sqlite3_close(IntPtr db);
'@
    }
    $now = [DateTimeOffset]::UtcNow
    $us = $now.ToUnixTimeSeconds() * 1000000
    $exp = $now.AddDays(30).ToUnixTimeSeconds() * 1000
    # Before a restart Firefox has made cookies.sqlite itself: then only the
    # row is added, leaving its schema and version alone (as seed_consent in
    # lib/profile.sh).
    $dbPath = Join-Path $profileDir 'cookies.sqlite'
    $create = ''
    # sqlite3_open16 would make a UTF-16 database; match Linux/macOS (UTF-8).
    if (-not (Test-Path -LiteralPath $dbPath)) {
        $create = @"
PRAGMA encoding = 'UTF-8';
PRAGMA user_version = 17;
CREATE TABLE moz_cookies (id INTEGER PRIMARY KEY, originAttributes TEXT NOT NULL DEFAULT '', name TEXT, value TEXT, host TEXT, path TEXT, expiry INTEGER, lastAccessed INTEGER, creationTime INTEGER, isSecure INTEGER, isHttpOnly INTEGER, inBrowserElement INTEGER DEFAULT 0, sameSite INTEGER DEFAULT 0, schemeMap INTEGER DEFAULT 0, isPartitionedAttributeSet INTEGER DEFAULT 0, updateTime INTEGER, CONSTRAINT moz_uniqueid UNIQUE (name, host, path, originAttributes));
"@
    }
    $sql = $create + @"
INSERT OR REPLACE INTO moz_cookies (originAttributes, name, value, host, path, expiry, lastAccessed, creationTime, isSecure, isHttpOnly, inBrowserElement, sameSite, schemeMap, isPartitionedAttributeSet, updateTime)
VALUES ('', 'snowflake-allow', '1', '$($script:BadgeHost)', '/', $exp, $us, $us, 1, 0, 0, 0, 2, 0, $us);
"@
    $db = [IntPtr]::Zero
    $rc = [Sfb.WinSqlite]::sqlite3_open16($dbPath, [ref]$db)
    if ($rc -ne 0) { Warn "could not create cookies.sqlite (SQLite error $rc); click Enabled once on the page"; return }
    try {
        $err = [IntPtr]::Zero
        $rc = [Sfb.WinSqlite]::sqlite3_exec($db, [Text.Encoding]::UTF8.GetBytes($sql + [char]0), [IntPtr]::Zero, [IntPtr]::Zero, [ref]$err)
        if ($rc -ne 0) { Warn "could not write the consent cookie (SQLite error $rc); click Enabled once on the page"; return }
    } finally { [void][Sfb.WinSqlite]::sqlite3_close($db) }
    Detail "consent: seeded cookie snowflake-allow=1 for $($script:BadgeHost) (proxy starts without a click)"
}

# --- launch and stop ---------------------------------------------------------------------

# Plat-LaunchFirefox URLS - starts Firefox with a tab per URL.
function Plat-LaunchFirefox([string[]]$urls) {
    # Firefox is a GUI program with no usable console output on Windows, so
    # MOZ_LOG goes to files in the profile (one per process); lib/launch.ps1
    # reads, redacts and copies them. The raw files are deleted at exit.
    $env:MOZ_CRASHREPORTER_DISABLE = '1'
    # sync: write each line at once. Without it Windows buffers the files
    # until Firefox exits, so nothing would appear live (tested on Windows 10).
    $env:MOZ_LOG = 'timestamp,sync,console:4'
    $env:MOZ_LOG_FILE = Join-Path $script:ProfileDir 'moz'
    try {
        # --wait-for-browser: on a desktop, firefox.exe is a short "launcher
        # process" that starts the browser and exits at once with status 0,
        # which looked like Firefox closing: the run ended and cleaned up
        # straight away. With it, the process we start lives as long as the
        # browser (tested on Windows 10, Firefox 161; not seen headless).
        $argList = @('--wait-for-browser', '--no-remote', '--new-instance', '--profile', "`"$($script:ProfileDir)`"")
        foreach ($u in $urls) { $argList += "`"$u`"" }
        # Test hook (tests over SSH have no desktop); not a user setting.
        if ($env:SFB_HEADLESS) { $argList = @('--headless') + $argList }
        $p = Start-Process -FilePath $script:Firefox -ArgumentList $argList -PassThru
    } finally {
        Remove-Item Env:MOZ_LOG, Env:MOZ_LOG_FILE, Env:MOZ_CRASHREPORTER_DISABLE -ErrorAction SilentlyContinue
    }
    $script:FfPids = @{}
    $script:FfPids[$p.Id] = $true
    return $p
}

# Process list with parent PIDs from the Toolhelp snapshot API: unlike WMI
# (Win32_Process), it needs no special rights (WMI was denied in an SSH
# logon on Windows 10).
function Get-ProcessParents {
    if (-not ('Sfb.ProcSnap' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
namespace Sfb {
    public static class ProcSnap {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct PROCESSENTRY32W {
            public uint dwSize; public uint cntUsage; public uint th32ProcessID; public IntPtr th32DefaultHeapID;
            public uint th32ModuleID; public uint cntThreads; public uint th32ParentProcessID; public int pcPriClassBase;
            public uint dwFlags; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szExeFile;
        }
        [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr CreateToolhelp32Snapshot(uint flags, uint pid);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32FirstW(IntPtr snap, ref PROCESSENTRY32W e);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool Process32NextW(IntPtr snap, ref PROCESSENTRY32W e);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
        // Returns pid, parent pid pairs for processes named exeName.
        public static int[] Pairs(string exeName) {
            var r = new List<int>();
            IntPtr snap = CreateToolhelp32Snapshot(2, 0);
            if (snap == IntPtr.Zero || snap == new IntPtr(-1)) return r.ToArray();
            try {
                var e = new PROCESSENTRY32W(); e.dwSize = (uint)Marshal.SizeOf(typeof(PROCESSENTRY32W));
                for (bool ok = Process32FirstW(snap, ref e); ok; ok = Process32NextW(snap, ref e)) {
                    if (string.Equals(e.szExeFile, exeName, StringComparison.OrdinalIgnoreCase)) {
                        r.Add((int)e.th32ProcessID); r.Add((int)e.th32ParentProcessID);
                    }
                }
            } finally { CloseHandle(snap); }
            return r.ToArray();
        }
    }
}
'@
    }
    return , [Sfb.ProcSnap]::Pairs('firefox.exe')
}

# Records Firefox's child processes (by parent PID) while they run, so they
# can be stopped even after the main process has gone.
function Plat-TrackProcesses {
    if (-not $script:FfPids) { return }
    $pairs = Get-ProcessParents
    $added = $true
    while ($added) {
        $added = $false
        for ($i = 0; $i -lt $pairs.Count; $i += 2) {
            if (-not $script:FfPids.ContainsKey($pairs[$i]) -and $script:FfPids.ContainsKey($pairs[$i + 1])) {
                $script:FfPids[$pairs[$i]] = $true
                $added = $true
            }
        }
    }
}

function Plat-StopFirefox {
    if (-not $script:FfPids) { return }
    Plat-TrackProcesses
    $main = $script:FfProc
    if ($main -and -not $main.HasExited) {
        # Ask nicely first (like closing the window), then force. The process
        # we started is Firefox's launcher (--wait-for-browser), which has no
        # window; the windows belong to the browser, one of its descendants.
        foreach ($id in @($script:FfPids.Keys)) {
            $p = Get-Process -Id $id -ErrorAction SilentlyContinue
            if ($p -and $p.MainWindowHandle -ne [IntPtr]::Zero) { [void]$p.CloseMainWindow() }
        }
        if (-not $main.WaitForExit(10000)) { try { $main.Kill() } catch { } }
    }
    foreach ($id in @($script:FfPids.Keys)) {
        $p = Get-Process -Id $id -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -eq 'firefox') { try { Stop-Process -Id $id -Force -ErrorAction Stop } catch { } }
    }
    $script:FfPids = $null
}

# --- browsers ----------------------------------------------------------------------------

# A registry value, or $null if the key or value is missing ('' = default).
# (Reading a missing property throws under Set-StrictMode; IE's
# StartMenuInternet entry on the Windows 10 test machine has a command key with no default value.)
function Get-RegValue([string]$key, [string]$name) {
    if (-not (Test-Path -LiteralPath $key)) { return $null }
    return (Get-Item -LiteralPath $key).GetValue($name)
}

function Get-BrowserIdForExe([string]$keyName, [string]$exe) {
    $leaf = [IO.Path]::GetFileName($exe).ToLowerInvariant()
    if ($keyName -match 'Chromium') { return 'chromium' }
    switch ($leaf) {
        'firefox.exe' { return 'firefox' }
        'chrome.exe' { return 'chrome' }
        # Microsoft Edge: not used, by project decision (not offered at all).
        'msedge.exe' { return $null }
        'brave.exe' { return 'brave' }
        'vivaldi.exe' { return 'vivaldi' }
        'opera.exe' { return 'opera' }
        'launcher.exe' { if ($keyName -match 'Opera') { return 'opera' } }
        'duckduckgo.exe' { return 'ddg' }
    }
    return $null
}

function Plat-DetectBrowsers {
    $seen = @{}
    $roots = @('HKCU:\SOFTWARE\Clients\StartMenuInternet', 'HKLM:\SOFTWARE\Clients\StartMenuInternet', 'HKLM:\SOFTWARE\WOW6432Node\Clients\StartMenuInternet')
    if ($env:SFB_BROWSER_REG) { $roots = @($env:SFB_BROWSER_REG) }
    $names = @{ firefox = 'Firefox'; chrome = 'Google Chrome'; brave = 'Brave'; vivaldi = 'Vivaldi'; opera = 'Opera'; chromium = 'Chromium'; ddg = 'DuckDuckGo' }
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($k in Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue) {
            $cmd = Get-RegValue (Join-Path $k.PSPath 'shell\open\command') ''
            if (-not $cmd) { continue }
            # "C:\Program Files\...\x.exe" --args, or an unquoted path ending in .exe.
            if ($cmd -match '^\s*"([^"]+)"') { $exe = $Matches[1] }
            elseif ($cmd -match '^\s*(.+?\.exe)\b') { $exe = $Matches[1] }
            else { continue }
            if (-not (Test-Path -LiteralPath $exe)) { continue }
            $id = Get-BrowserIdForExe $k.PSChildName $exe
            if ($id -and -not $seen.ContainsKey($id)) {
                $seen[$id] = $true
                [pscustomobject]@{ Id = $id; Name = $names[$id]; Target = $exe }
            }
        }
    }
    # Store-installed DuckDuckGo may not register above; offer it if it is
    # the default, opened through the default handler.
    $def = Plat-DefaultBrowser
    if ($def -eq 'ddg' -and -not $seen.ContainsKey('ddg')) { [pscustomobject]@{ Id = 'ddg'; Name = 'DuckDuckGo'; Target = '' } }
}

function Plat-DefaultBrowser {
    $k = 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice'
    if ($env:SFB_USERCHOICE_REG) { $k = $env:SFB_USERCHOICE_REG }
    $prog = Get-RegValue $k 'ProgId'
    if (-not $prog) { return '' }
    switch -Regex ($prog) {
        '^FirefoxURL' { return 'firefox' }
        '^ChromeHTML' { return 'chrome' }
        '^MSEdgeHTM' { return 'unsupported:Microsoft Edge' }
        '^BraveHTML' { return 'brave' }
        '^VivaldiHTM' { return 'vivaldi' }
        '^Opera' { return 'opera' }
        '^ChromiumHTM' { return 'chromium' }
        'DuckDuckGo' { return 'ddg' }
        '^TorBrowser' { return 'unsupported:Tor Browser' }
        '^IE\.' { return 'unsupported:Internet Explorer' }
    }
    return ''
}

function Plat-OpenBrowser($b, [string]$url) {
    if ($b.Target) { Start-Process -FilePath $b.Target -ArgumentList "`"$url`"" | Out-Null }
    else { Start-Process -FilePath $url | Out-Null }
}
