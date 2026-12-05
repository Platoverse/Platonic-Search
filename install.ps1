# One-command installer for Platonic Search on Windows x64.
# Installs both the standalone Platonic CLI (`platonic`) and the Platonic Search Zotero plugin
# after fail-closed SHA256SUMS verification.
#
# Usage:
#   irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 | iex
#   .\install.ps1 [-Version <X.Y.Z>] [-CliOnly | -PluginOnly] [-ProfileName <name-or-dir>]
#                 [-BinDir <dir>] [-DryRun] [-BaseUrl <url>]

[CmdletBinding()]
param(
    [string]$Version = '',
    [switch]$CliOnly,
    [switch]$PluginOnly,
    [string]$ProfileName = '',
    [string]$BinDir = '',
    [switch]$DryRun,
    [string]$BaseUrl = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Prog = 'plato-install'
$script:ReleaseRepo = 'Platoverse/Platonic-Search'
$script:Triple = 'x86_64-pc-windows-msvc'
$script:GitHubApiLatest = "https://api.github.com/repos/$($script:ReleaseRepo)/releases/latest"
$script:GitHubReleasesBase = "https://github.com/$($script:ReleaseRepo)/releases"

try {
    [System.Net.ServicePointManager]::SecurityProtocol =
        [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
} catch {
    # Newer PowerShell / .NET runtimes negotiate TLS automatically.
}

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-Info {
    param([string]$Message)
    Write-Output "$($script:Prog): $Message"
}

function Write-InstallerWarning {
    param([string]$Message)
    Write-Warning "$($script:Prog): $Message"
}

function Assert-SupportedArchitecture {
    $arch = ''
    if ($env:PLATO_INSTALL_ARCH) {
        $arch = $env:PLATO_INSTALL_ARCH
    } else {
        try {
            $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
        } catch {
            $arch = [string]$env:PROCESSOR_ARCHITECTURE
        }
    }
    $norm = $arch.Trim().ToUpperInvariant()
    if ($norm -ne 'X64' -and $norm -ne 'AMD64') {
        throw "$($script:Prog): unsupported Windows architecture '$arch' (supported Windows target: Windows x64)"
    }
}

function Resolve-NormalizedVersion {
    param([string]$Raw)
    $clean = $Raw.Trim()
    if ($clean.StartsWith('v') -or $clean.StartsWith('V')) {
        $clean = $clean.Substring(1)
    }
    if ($clean -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$') {
        throw "$($script:Prog): invalid release version '$Raw' (expected X.Y.Z)"
    }
    return $clean
}

function Invoke-DownloadFile {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination,
        [bool]$AllowLocal = $false
    )

    if ($Url.StartsWith('file://', [System.StringComparison]::OrdinalIgnoreCase)) {
        if (-not $AllowLocal) {
            throw "$($script:Prog): file:// URLs are only permitted with -BaseUrl"
        }
        $uri = New-Object System.Uri($Url)
        $localPath = $uri.LocalPath
        if (-not (Test-Path -LiteralPath $localPath -PathType Leaf)) {
            throw "$($script:Prog): local source file not found: $localPath"
        }
        Copy-Item -LiteralPath $localPath -Destination $Destination -Force
        return
    }

    if ($Url.StartsWith('http://', [System.StringComparison]::OrdinalIgnoreCase)) {
        if (-not $AllowLocal) {
            throw "$($script:Prog): plain http:// URLs are only permitted with -BaseUrl"
        }
    } elseif (-not $Url.StartsWith('https://', [System.StringComparison]::OrdinalIgnoreCase)) {
        if ($AllowLocal -and (Test-Path -LiteralPath $Url -PathType Leaf)) {
            Copy-Item -LiteralPath $Url -Destination $Destination -Force
            return
        }
        throw "$($script:Prog): unsupported URL scheme: $Url"
    }

    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing
    } finally {
        $ProgressPreference = $prevProgress
    }
}

function Find-VersionFromSums {
    param(
        [Parameter(Mandatory = $true)][string]$SumsPath,
        [Parameter(Mandatory = $true)][string]$Triple
    )
    $prefix = 'platonic-cli-v'
    $suffix = "-$Triple.zip"
    foreach ($rawLine in [System.IO.File]::ReadAllLines($SumsPath)) {
        $line = $rawLine.TrimEnd("`r")
        if ($line.Length -lt 67) { continue }
        $hashPart = $line.Substring(0, 64)
        $sep = $line.Substring(64, 2)
        if ($hashPart -notmatch '^[0-9a-fA-F]{64}$') { continue }
        if ($sep -ne '  ' -and $sep -ne ' *') { continue }
        $name = $line.Substring(66)
        if ($name.StartsWith('./')) { $name = $name.Substring(2) }
        if ($name.StartsWith($prefix, [System.StringComparison]::Ordinal) -and
            $name.EndsWith($suffix, [System.StringComparison]::Ordinal) -and
            $name.Length -gt ($prefix.Length + $suffix.Length)) {
            return $name.Substring($prefix.Length, $name.Length - $prefix.Length - $suffix.Length)
        }
    }
    return ''
}

function Resolve-LatestVersionFromGitHub {
    param([string]$TempDir)

    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        try {
            $headers = @{ 'Accept' = 'application/vnd.github+json'; 'User-Agent' = 'Platonic-Search-Installer' }
            $resp = Invoke-WebRequest -Uri $script:GitHubApiLatest -Headers $headers -UseBasicParsing
            $parsed = $resp.Content | ConvertFrom-Json
            if ($null -ne $parsed -and $null -ne $parsed.PSObject.Properties['tag_name'] -and $parsed.tag_name) {
                return Resolve-NormalizedVersion -Raw ([string]$parsed.tag_name)
            }
        } catch {
            # Fall back to latest/download/SHA256SUMS if the GitHub API is rate-limited.
        }
    } finally {
        $ProgressPreference = $prevProgress
    }

    $latestSums = Join-Path $TempDir 'latest-SHA256SUMS'
    Invoke-DownloadFile -Url "$($script:GitHubReleasesBase)/latest/download/SHA256SUMS" -Destination $latestSums -AllowLocal $false
    $inferred = Find-VersionFromSums -SumsPath $latestSums -Triple $script:Triple
    if (-not $inferred) {
        throw "$($script:Prog): could not determine latest release version from $($script:ReleaseRepo); pass -Version <X.Y.Z>"
    }
    return Resolve-NormalizedVersion -Raw $inferred
}

function Get-FileSha256Hex {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (Get-Command -Name 'Get-FileHash' -ErrorAction SilentlyContinue) {
        return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($Path)
        try {
            $hashBytes = $sha.ComputeHash($stream)
            return ([System.BitConverter]::ToString($hashBytes) -replace '-', '').ToLowerInvariant()
        } finally {
            $stream.Dispose()
        }
    } finally {
        $sha.Dispose()
    }
}

function Get-ExpectedSha256 {
    param(
        [Parameter(Mandatory = $true)][string]$SumsPath,
        [Parameter(Mandatory = $true)][string]$FileName
    )
    $found = $false
    $expected = ''
    foreach ($rawLine in [System.IO.File]::ReadAllLines($SumsPath)) {
        $line = $rawLine.TrimEnd("`r")
        if ($line.Length -lt 67) { continue }
        $hashPart = $line.Substring(0, 64)
        $sep = $line.Substring(64, 2)
        if ($hashPart -notmatch '^[0-9a-fA-F]{64}$') { continue }
        if ($sep -ne '  ' -and $sep -ne ' *') { continue }
        $name = $line.Substring(66)
        if ($name.StartsWith('./')) { $name = $name.Substring(2) }
        if ($name -eq $FileName) {
            $lower = $hashPart.ToLowerInvariant()
            if ($found -and $expected -ne $lower) {
                throw "$($script:Prog): SHA256SUMS contains conflicting entries for '$FileName'; refusing to install"
            }
            $found = $true
            $expected = $lower
        }
    }
    if (-not $found) {
        throw "$($script:Prog): SHA256SUMS does not contain an entry for '$FileName'; refusing to install"
    }
    return $expected
}

function Assert-VerifiedSha256 {
    param(
        [Parameter(Mandatory = $true)][string]$SumsPath,
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$FileName
    )
    $expected = Get-ExpectedSha256 -SumsPath $SumsPath -FileName $FileName
    $actual = Get-FileSha256Hex -Path $FilePath
    if (-not $actual -or $actual -ne $expected) {
        throw "$($script:Prog): SHA-256 verification failed for $FileName (expected $expected, actual $actual); refusing to install unverified files"
    }
    Write-Info "verified SHA-256 for $FileName"
}

function Get-NestedJsonString {
    param(
        [object]$Root,
        [string[]]$Keys
    )
    $cur = $Root
    foreach ($key in $Keys) {
        if ($null -eq $cur) { return '' }
        $prop = $cur.PSObject.Properties[$key]
        if ($null -eq $prop) { return '' }
        $cur = $prop.Value
    }
    if ($cur -is [string] -and -not [string]::IsNullOrWhiteSpace($cur)) {
        return $cur.Trim()
    }
    return ''
}

function Read-AddonIdFromXpi {
    param([Parameter(Mandatory = $true)][string]$XpiPath)

    $zip = [System.IO.Compression.ZipFile]::OpenRead($XpiPath)
    try {
        $entry = $zip.GetEntry('manifest.json')
        if ($null -eq $entry) {
            throw "$($script:Prog): manifest.json not found inside plato.xpi"
        }
        $reader = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
        try {
            $jsonText = $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $zip.Dispose()
    }

    $doc = $jsonText | ConvertFrom-Json
    $addonId = ''
    foreach ($pathKeys in @(
        @('applications', 'zotero', 'id'),
        @('browser_specific_settings', 'gecko', 'id'),
        @('applications', 'gecko', 'id'),
        @('browser_specific_settings', 'zotero', 'id')
    )) {
        $addonId = Get-NestedJsonString -Root $doc -Keys $pathKeys
        if ($addonId) { break }
    }

    if (-not $addonId) {
        throw "$($script:Prog): could not find add-on id in plato.xpi manifest.json"
    }
    if ($addonId -notmatch '^[A-Za-z0-9._@-]+$' -or $addonId -eq '.' -or $addonId -eq '..') {
        throw "$($script:Prog): unsafe add-on id in manifest.json: '$addonId'"
    }
    return $addonId
}

function Resolve-ZoteroProfileDir {
    param([string]$Requested)

    if ($Requested -and (Test-Path -LiteralPath $Requested -PathType Container)) {
        return (Resolve-Path -LiteralPath $Requested).Path
    }

    $baseDir = if ($env:PLATO_ZOTERO_PROFILES_DIR) {
        $env:PLATO_ZOTERO_PROFILES_DIR
    } elseif ($env:APPDATA) {
        Join-Path $env:APPDATA 'Zotero\Zotero'
    } else {
        throw "$($script:Prog): APPDATA is unset; cannot locate Zotero profiles directory"
    }

    $iniPath = Join-Path $baseDir 'profiles.ini'
    if (-not (Test-Path -LiteralPath $iniPath -PathType Leaf)) {
        throw "$($script:Prog): Zotero profiles.ini not found at '$iniPath'. Open Zotero once to create a profile, or pass -ProfileName <dir> (or -CliOnly)."
    }

    $profiles = New-Object System.Collections.ArrayList
    $installDefaults = New-Object System.Collections.ArrayList
    $section = ''
    $current = $null

    foreach ($rawLine in [System.IO.File]::ReadAllLines($iniPath)) {
        $line = $rawLine.Trim()
        if (-not $line -or $line.StartsWith('#') -or $line.StartsWith(';')) { continue }
        if ($line.StartsWith('[') -and $line.EndsWith(']')) {
            $section = $line.Substring(1, $line.Length - 2)
            $current = $null
            if ($section.StartsWith('Profile')) {
                $current = @{ Name = ''; Path = ''; IsRelative = '1'; Default = '0' }
                [void]$profiles.Add($current)
            }
            continue
        }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $key = $line.Substring(0, $eq).Trim()
        $val = $line.Substring($eq + 1).Trim()
        if ($null -ne $current) {
            if ($key -eq 'Name' -or $key -eq 'Path' -or $key -eq 'IsRelative' -or $key -eq 'Default') {
                $current[$key] = $val
            }
        } elseif ($section.StartsWith('Install') -and $key -eq 'Default' -and $val) {
            [void]$installDefaults.Add($val)
        }
    }

    $resolveCandidate = {
        param([string]$RelOrAbs, [string]$IsRel)
        $normPath = $RelOrAbs -replace '/', '\'
        if ($IsRel -eq '0' -or [System.IO.Path]::IsPathRooted($normPath)) {
            return $normPath
        }
        return [System.IO.Path]::Combine($baseDir, $normPath)
    }

    $candidates = New-Object System.Collections.ArrayList
    if ($Requested) {
        foreach ($p in $profiles) {
            if (-not $p.Path) { continue }
            $leaf = [System.IO.Path]::GetFileName(($p.Path -replace '/', '\'))
            if ($p.Name -eq $Requested -or $p.Path -eq $Requested -or $leaf -eq $Requested) {
                [void]$candidates.Add((& $resolveCandidate $p.Path $p.IsRelative))
            }
        }
        foreach ($p in $profiles) {
            if (-not $p.Path) { continue }
            if ($p.Name.Equals($Requested, [System.StringComparison]::OrdinalIgnoreCase)) {
                [void]$candidates.Add((& $resolveCandidate $p.Path $p.IsRelative))
            }
        }
    } else {
        foreach ($idef in $installDefaults) {
            $matched = $false
            foreach ($p in $profiles) {
                if ($p.Path -eq $idef) {
                    [void]$candidates.Add((& $resolveCandidate $p.Path $p.IsRelative))
                    $matched = $true
                }
            }
            if (-not $matched) {
                [void]$candidates.Add((& $resolveCandidate $idef '1'))
            }
        }
        foreach ($p in $profiles) {
            if ($p.Path -and $p.Default -eq '1') {
                [void]$candidates.Add((& $resolveCandidate $p.Path $p.IsRelative))
            }
        }
        foreach ($p in $profiles) {
            if ($p.Path) {
                [void]$candidates.Add((& $resolveCandidate $p.Path $p.IsRelative))
            }
        }
    }

    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path -LiteralPath $cand -PathType Container)) {
            return (Resolve-Path -LiteralPath $cand).Path
        }
    }

    if ($Requested) {
        throw "$($script:Prog): Zotero profile '$Requested' not found in '$iniPath'"
    }
    throw "$($script:Prog): no existing Zotero profile directory found in '$iniPath'; pass -ProfileName <dir>"
}

function Test-ZoteroRunning {
    param([Parameter(Mandatory = $true)][string]$ProfileDir)

    if ((Test-Path -LiteralPath (Join-Path $ProfileDir 'parent.lock')) -or
        (Test-Path -LiteralPath (Join-Path $ProfileDir '.parentlock'))) {
        return $true
    }

    if ($env:PLATO_SKIP_PROCESS_CHECK -eq '1') {
        return $false
    }

    $procs = @(Get-Process -Name 'zotero' -ErrorAction SilentlyContinue)
    return ($procs.Count -gt 0)
}

function Test-AddonAlreadyEnabled {
    param(
        [Parameter(Mandatory = $true)][string]$ProfileDir,
        [Parameter(Mandatory = $true)][string]$AddonId
    )

    $extJsonPath = Join-Path $ProfileDir 'extensions.json'
    if (-not (Test-Path -LiteralPath $extJsonPath -PathType Leaf)) {
        return $false
    }

    try {
        $doc = [System.IO.File]::ReadAllText($extJsonPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    } catch {
        return $false
    }
    if ($null -eq $doc -or $null -eq $doc.PSObject.Properties['addons']) {
        return $false
    }

    foreach ($entry in @($doc.addons)) {
        if ($null -eq $entry) { continue }
        $idProp = $entry.PSObject.Properties['id']
        if ($null -eq $idProp -or [string]$idProp.Value -ne $AddonId) { continue }
        $activeProp = $entry.PSObject.Properties['active']
        if ($null -ne $activeProp -and $activeProp.Value -eq $true) {
            return $true
        }
        $userDis = $entry.PSObject.Properties['userDisabled']
        $appDis = $entry.PSObject.Properties['appDisabled']
        $softDis = $entry.PSObject.Properties['softDisabled']
        $isSoftDisabled = ($null -ne $softDis -and $softDis.Value -eq $true)
        if ($null -ne $userDis -and $userDis.Value -eq $false -and
            $null -ne $appDis -and $appDis.Value -eq $false -and
            -not $isSoftDisabled) {
            return $true
        }
        return $false
    }
    return $false
}

function Clear-AddonStartupCache {
    param([Parameter(Mandatory = $true)][string]$ProfileDir)
    # Zotero inherits Gecko 140's extensions.startupScanScopes = 0, so an intact
    # addonStartup.json.lz4 causes startup to skip <profile>\extensions\. Removing
    # the cache while Zotero is closed forces Gecko to regenerate it and rescan.
    $cachePath = Join-Path $ProfileDir 'addonStartup.json.lz4'
    if (Test-Path -LiteralPath $cachePath -PathType Leaf) {
        Remove-Item -LiteralPath $cachePath -Force
        Write-Info 'cleared cached addonStartup.json.lz4 so Zotero scans extensions\ on next startup'
    }
}

function Write-PluginInstallStatus {
    param([bool]$AlreadyEnabled)
    $emDash = [char]0x2014
    $arrow = [char]0x2192
    if ($AlreadyEnabled) {
        Write-Info "Updated cleanly $emDash start Zotero and Platonic Search will activate automatically."
    } else {
        Write-Info "Installed into your Zotero profile. Start Zotero, open Tools $arrow Plugins, and click Enable on Platonic Search (Zotero disables newly sideloaded plugins until you click Enable once $emDash or drag plato.xpi onto Tools $arrow Plugins while Zotero is open for instant zero-restart activation)."
    }
}

function Test-PlatoSubcommand {
    param(
        [string]$PlatoExe,
        [string]$Group,
        [string]$Verb
    )
    if (-not (Test-Path -LiteralPath $PlatoExe -PathType Leaf)) {
        return $false
    }
    try {
        $null = & $PlatoExe $Group $Verb '--help' 2>&1
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Send-EnvironmentChangeBroadcast {
    try {
        if (-not ('PlatoInstaller.NativeMethods' -as [System.Type])) {
            Add-Type -Namespace 'PlatoInstaller' -Name 'NativeMethods' -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", SetLastError = true, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeoutW(
    System.IntPtr hWnd,
    uint Msg,
    System.UIntPtr wParam,
    string lParam,
    uint fuFlags,
    uint uTimeout,
    out System.UIntPtr lpdwResult);
'@
        }
        $result = [System.UIntPtr]::Zero
        [void][PlatoInstaller.NativeMethods]::SendMessageTimeoutW(
            [System.IntPtr]0xffff,
            0x001A,
            [System.UIntPtr]::Zero,
            'Environment',
            0x0002,
            5000,
            [ref]$result
        )
    } catch {
        # Broadcast is best-effort on headless sessions.
    }
}

function Add-DirToUserPath {
    param([Parameter(Mandatory = $true)][string]$TargetDir)

    $normalizedTarget = $TargetDir.Trim().TrimEnd('\', '/')
    $testPathFile = $env:PLATO_TEST_USER_PATH_FILE

    if ($testPathFile) {
        $existing = if (Test-Path -LiteralPath $testPathFile -PathType Leaf) {
            [System.IO.File]::ReadAllText($testPathFile).Trim()
        } else {
            ''
        }
    } elseif ($env:PLATO_SKIP_USER_PATH -eq '1') {
        return
    } else {
        $existing = [System.Environment]::GetEnvironmentVariable('Path', 'User')
        if ($null -eq $existing) { $existing = '' }
    }

    $entries = New-Object System.Collections.ArrayList
    $alreadyPresent = $false
    foreach ($part in ($existing -split ';')) {
        $trimmed = $part.Trim()
        if (-not $trimmed) { continue }
        if ($trimmed.TrimEnd('\', '/').Equals($normalizedTarget, [System.StringComparison]::OrdinalIgnoreCase)) {
            $alreadyPresent = $true
        }
        [void]$entries.Add($trimmed)
    }

    if (-not $alreadyPresent) {
        [void]$entries.Add($TargetDir)
        $updated = ($entries.ToArray() -join ';')
        if ($testPathFile) {
            [System.IO.File]::WriteAllText($testPathFile, $updated)
            Write-Info "added $TargetDir to test user PATH"
        } else {
            [System.Environment]::SetEnvironmentVariable('Path', $updated, 'User')
            Send-EnvironmentChangeBroadcast
            Write-Info "added $TargetDir to user PATH (HKCU\Environment)"
        }
    } else {
        Write-Info "$TargetDir is already on your user PATH"
    }

    if (-not $testPathFile) {
        $procHas = $false
        foreach ($part in ($env:Path -split ';')) {
            if ($part.Trim().TrimEnd('\', '/').Equals($normalizedTarget, [System.StringComparison]::OrdinalIgnoreCase)) {
                $procHas = $true
                break
            }
        }
        if (-not $procHas) {
            $env:Path = if ($env:Path) { "$TargetDir;$($env:Path)" } else { $TargetDir }
        }
    }
}

function Install-CliArchive {
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$ArchiveFolder,
        [Parameter(Mandatory = $true)][string]$TargetBinDir
    )

    if (-not (Test-Path -LiteralPath $TargetBinDir -PathType Container)) {
        New-Item -ItemType Directory -Path $TargetBinDir -Force | Out-Null
    }

    $targetExe = Join-Path $TargetBinDir 'platonic.exe'
    $stageExe = Join-Path $TargetBinDir ('.platonic.exe.tmp.' + [System.Guid]::NewGuid().ToString('N'))

    $zip = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $wantedEntry = $null
        $preferred = "$ArchiveFolder/platonic.exe"
        foreach ($entry in $zip.Entries) {
            $norm = $entry.FullName -replace '\\', '/'
            if ($norm.Contains('..') -or $norm.StartsWith('/')) { continue }
            if ($norm.Equals($preferred, [System.StringComparison]::OrdinalIgnoreCase)) {
                $wantedEntry = $entry
                break
            }
            if ($null -eq $wantedEntry -and
                ($norm.Equals('platonic.exe', [System.StringComparison]::OrdinalIgnoreCase) -or
                 $norm.EndsWith('/platonic.exe', [System.StringComparison]::OrdinalIgnoreCase))) {
                $wantedEntry = $entry
            }
        }
        if ($null -eq $wantedEntry -or $wantedEntry.Length -le 0) {
            throw "$($script:Prog): verified CLI archive did not contain a valid 'platonic.exe' binary"
        }

        $inStream = $wantedEntry.Open()
        try {
            $outStream = [System.IO.File]::Open($stageExe, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try {
                $inStream.CopyTo($outStream)
            } finally {
                $outStream.Dispose()
            }
        } finally {
            $inStream.Dispose()
        }
    } finally {
        $zip.Dispose()
    }

    try {
        Move-Item -LiteralPath $stageExe -Destination $targetExe -Force
    } catch {
        if (Test-Path -LiteralPath $stageExe) {
            Remove-Item -LiteralPath $stageExe -Force -ErrorAction SilentlyContinue
        }
        throw
    }

    Write-Info "installed Platonic CLI to $targetExe"

    if (Test-PlatoSubcommand -PlatoExe $targetExe -Group 'self' -Verb 'install-path') {
        & $targetExe 'self' 'install-path' '--bin-dir' $TargetBinDir 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Info "configured user PATH via 'platonic.exe self install-path'"
            return
        }
    }

    Add-DirToUserPath -TargetDir $TargetBinDir
}

function Install-ZoteroPlugin {
    param(
        [Parameter(Mandatory = $true)][string]$XpiPath,
        [Parameter(Mandatory = $true)][string]$AddonId,
        [Parameter(Mandatory = $true)][string]$ProfileDir,
        [Parameter(Mandatory = $true)][string]$TargetBinDir,
        [string]$RequestedProfile
    )

    if (Test-ZoteroRunning -ProfileDir $ProfileDir) {
        $arrow = [char]0x2192
        Write-InstallerWarning 'Zotero is currently running (parent.lock/.parentlock active). Refusing to sideload while Zotero is open because Zotero does not hot-load files dropped into extensions\ and overwrites addonStartup.json.lz4 on exit.'
        throw "$($script:Prog): close Zotero and re-run the installer (or drag plato.xpi onto Tools $arrow Plugins while Zotero is open for instant zero-restart activation)"
    }

    $alreadyEnabled = Test-AddonAlreadyEnabled -ProfileDir $ProfileDir -AddonId $AddonId

    $platoExe = Join-Path $TargetBinDir 'platonic.exe'
    if (Test-PlatoSubcommand -PlatoExe $platoExe -Group 'plugin' -Verb 'install') {
        $delegateArgs = @('plugin', 'install', $XpiPath)
        if ($RequestedProfile) {
            $delegateArgs += @('--profile', $RequestedProfile)
        }
        & $platoExe @delegateArgs
        if ($LASTEXITCODE -eq 0) {
            Write-Info "installed Platonic Search plugin via 'platonic.exe plugin install'"
            Clear-AddonStartupCache -ProfileDir $ProfileDir
            Write-PluginInstallStatus -AlreadyEnabled $alreadyEnabled
            return
        }
    }

    $extDir = Join-Path $ProfileDir 'extensions'
    if (-not (Test-Path -LiteralPath $extDir -PathType Container)) {
        New-Item -ItemType Directory -Path $extDir -Force | Out-Null
    }

    $targetXpi = Join-Path $extDir "$AddonId.xpi"
    $stageXpi = Join-Path $extDir (".$AddonId.xpi.tmp." + [System.Guid]::NewGuid().ToString('N'))
    Copy-Item -LiteralPath $XpiPath -Destination $stageXpi -Force
    try {
        Move-Item -LiteralPath $stageXpi -Destination $targetXpi -Force
    } catch {
        if (Test-Path -LiteralPath $stageXpi) {
            Remove-Item -LiteralPath $stageXpi -Force -ErrorAction SilentlyContinue
        }
        throw
    }

    Write-Info "installed Platonic Search Zotero plugin to $targetXpi"
    Clear-AddonStartupCache -ProfileDir $ProfileDir
    Write-PluginInstallStatus -AlreadyEnabled $alreadyEnabled
}

if ($CliOnly -and $PluginOnly) {
    throw "$($script:Prog): -CliOnly and -PluginOnly cannot be used together"
}

Assert-SupportedArchitecture

if (-not $BinDir) {
    if (-not $env:LOCALAPPDATA) {
        throw "$($script:Prog): LOCALAPPDATA is unset; pass -BinDir <dir>"
    }
    $BinDir = Join-Path $env:LOCALAPPDATA 'Platonic-Search\bin'
}

$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ('plato-install-' + [System.Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

try {
    $allowLocal = $false
    $downloadBase = ''
    $sumsPath = Join-Path $tmpDir 'SHA256SUMS'
    $resolvedVersion = ''

    if ($BaseUrl) {
        $allowLocal = $true
        $downloadBase = $BaseUrl.TrimEnd('/', '\')
        if ($Version) {
            $resolvedVersion = Resolve-NormalizedVersion -Raw $Version
        } else {
            Invoke-DownloadFile -Url "$downloadBase/SHA256SUMS" -Destination $sumsPath -AllowLocal $true
            $inferred = Find-VersionFromSums -SumsPath $sumsPath -Triple $script:Triple
            if (-not $inferred) {
                throw "$($script:Prog): could not infer version from $downloadBase/SHA256SUMS; pass -Version <X.Y.Z>"
            }
            $resolvedVersion = Resolve-NormalizedVersion -Raw $inferred
        }
    } else {
        if ($Version) {
            $resolvedVersion = Resolve-NormalizedVersion -Raw $Version
        } else {
            $resolvedVersion = Resolve-LatestVersionFromGitHub -TempDir $tmpDir
        }
        $downloadBase = "$($script:GitHubReleasesBase)/download/v$resolvedVersion"
    }

    $cliFolder = "platonic-cli-v$resolvedVersion-$($script:Triple)"
    $cliArchive = "$cliFolder.zip"

    if ($DryRun) {
        Write-Info "dry run: platform=Windows/$($script:Triple) version=v$resolvedVersion"
        Write-Info "dry run: release base=$downloadBase"
        Write-Info "dry run: would download and verify SHA256SUMS ($downloadBase/SHA256SUMS)"
        if (-not $PluginOnly) {
            Write-Info "dry run: would download $cliArchive, verify SHA-256, and install to $(Join-Path $BinDir 'platonic.exe')"
        }
        if (-not $CliOnly) {
            $dryProfile = Resolve-ZoteroProfileDir -Requested $ProfileName
            Write-Info "dry run: would download plato.xpi, verify SHA-256, install into $(Join-Path $dryProfile 'extensions'), and clear addonStartup.json.lz4"
            if (Test-ZoteroRunning -ProfileDir $dryProfile) {
                $arrow = [char]0x2192
                Write-InstallerWarning "Zotero is currently running (parent.lock/.parentlock active); close Zotero before installing the plugin (or drag plato.xpi onto Tools $arrow Plugins while Zotero is open)."
            }
        }
        Write-Info 'dry run complete; no files were modified'
        return
    }

    if (-not (Test-Path -LiteralPath $sumsPath -PathType Leaf)) {
        Invoke-DownloadFile -Url "$downloadBase/SHA256SUMS" -Destination $sumsPath -AllowLocal $allowLocal
    }
    if ((Get-Item -LiteralPath $sumsPath).Length -le 0) {
        throw "$($script:Prog): downloaded SHA256SUMS is empty"
    }

    $cliArchivePath = Join-Path $tmpDir $cliArchive
    $xpiPath = Join-Path $tmpDir 'plato.xpi'

    if (-not $PluginOnly) {
        Write-Info "downloading $cliArchive..."
        Invoke-DownloadFile -Url "$downloadBase/$cliArchive" -Destination $cliArchivePath -AllowLocal $allowLocal
    }

    if (-not $CliOnly) {
        Write-Info 'downloading plato.xpi...'
        Invoke-DownloadFile -Url "$downloadBase/plato.xpi" -Destination $xpiPath -AllowLocal $allowLocal
    }

    # Fail-closed verification: verify EVERY downloaded artifact BEFORE extracting
    # or writing anything to the user's machine.
    if (-not $PluginOnly) {
        Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $cliArchivePath -FileName $cliArchive
    }
    if (-not $CliOnly) {
        Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $xpiPath -FileName 'plato.xpi'
    }

    # Validate manifest.json, Zotero profile, and closed-profile lock state BEFORE writing either target.
    $addonId = ''
    $profileDir = ''
    if (-not $CliOnly) {
        $addonId = Read-AddonIdFromXpi -XpiPath $xpiPath
        $profileDir = Resolve-ZoteroProfileDir -Requested $ProfileName
        if (Test-ZoteroRunning -ProfileDir $profileDir) {
            $arrow = [char]0x2192
            Write-InstallerWarning 'Zotero is currently running (parent.lock/.parentlock active). Refusing to sideload while Zotero is open because Zotero does not hot-load files dropped into extensions\ and overwrites addonStartup.json.lz4 on exit.'
            throw "$($script:Prog): close Zotero and re-run the installer (or pass -CliOnly for the CLI alone, or drag plato.xpi onto Tools $arrow Plugins while Zotero is open for instant zero-restart activation)"
        }
    }

    if (-not $PluginOnly) {
        Install-CliArchive -ArchivePath $cliArchivePath -ArchiveFolder $cliFolder -TargetBinDir $BinDir
    }
    if (-not $CliOnly) {
        Install-ZoteroPlugin -XpiPath $xpiPath -AddonId $addonId -ProfileDir $profileDir -TargetBinDir $BinDir -RequestedProfile $ProfileName
    }
} finally {
    if ($tmpDir -and (Test-Path -LiteralPath $tmpDir)) {
        Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
