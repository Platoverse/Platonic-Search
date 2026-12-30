# One-command uninstaller for Platonic Search on Windows x64.
# Removes the Platonic CLI (`platonic`) binary, its user PATH entry, the Platonic Search
# Zotero plugin, and Platonic Search local data (plato.db, feeds_index.db,
# feeds_decisions.db, downloaded models, and Windows Credential Manager entry)
# while leaving your Zotero library untouched. Pass -KeepData to preserve
# Platonic Search local data, or -CliOnly to remove only `platonic`.
#
# Usage:
#   irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.ps1 | iex
#   powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 [-CliOnly | -PluginOnly] [-KeepData]
#       [-AllProfiles] [-ProfileName <name-or-dir>] [-BinDir <dir>] [-DryRun]
#   (Under a RemoteSigned GPO, run `Unblock-File .\uninstall.ps1` first.)

[CmdletBinding()]
param(
    [switch]$CliOnly,
    [switch]$PluginOnly,
    [switch]$KeepData,
    [switch]$AllProfiles,
    [string]$ProfileName = '',
    [string]$BinDir = '',
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Prog = 'plato-uninstall'
$script:AddonId = if ($env:PLATO_ADDON_ID) { $env:PLATO_ADDON_ID } else { 'plato@platoverse.github.io' }

function Write-Info {
    param([string]$Message)
    Write-Output "$($script:Prog): $Message"
}

function Write-UninstallerWarning {
    param([string]$Message)
    Write-Warning "$($script:Prog): $Message"
}

function Resolve-ZoteroProfileOptional {
    param([string]$Requested)

    if ($Requested -and (Test-Path -LiteralPath $Requested -PathType Container)) {
        return (Resolve-Path -LiteralPath $Requested).Path
    }

    $baseDir = if ($env:PLATO_ZOTERO_PROFILES_DIR) {
        $env:PLATO_ZOTERO_PROFILES_DIR
    } elseif ($env:APPDATA) {
        Join-Path $env:APPDATA 'Zotero\Zotero'
    } else {
        return ''
    }

    $iniPath = Join-Path $baseDir 'profiles.ini'
    if (-not (Test-Path -LiteralPath $iniPath -PathType Leaf)) {
        return ''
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
    return ''
}

function Resolve-AllZoteroProfiles {
    $baseDir = if ($env:PLATO_ZOTERO_PROFILES_DIR) {
        $env:PLATO_ZOTERO_PROFILES_DIR
    } elseif ($env:APPDATA) {
        Join-Path $env:APPDATA 'Zotero\Zotero'
    } else {
        return @()
    }

    $iniPath = Join-Path $baseDir 'profiles.ini'
    if (-not (Test-Path -LiteralPath $iniPath -PathType Leaf)) {
        return @()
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
                $current = @{ Path = ''; IsRelative = '1' }
                [void]$profiles.Add($current)
            }
            continue
        }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $key = $line.Substring(0, $eq).Trim()
        $val = $line.Substring($eq + 1).Trim()
        if ($null -ne $current) {
            if ($key -eq 'Path' -or $key -eq 'IsRelative') {
                $current[$key] = $val
            }
        } elseif ($section.StartsWith('Install') -and $key -eq 'Default' -and $val) {
            [void]$installDefaults.Add($val)
        }
    }

    $rawCands = New-Object System.Collections.ArrayList
    foreach ($p in $profiles) {
        if (-not $p.Path) { continue }
        $normPath = $p.Path -replace '/', '\'
        $resolved = if ($p.IsRelative -eq '0' -or [System.IO.Path]::IsPathRooted($normPath)) {
            $normPath
        } else {
            [System.IO.Path]::Combine($baseDir, $normPath)
        }
        [void]$rawCands.Add($resolved)
    }
    foreach ($idef in $installDefaults) {
        $normIdef = $idef -replace '/', '\'
        $resolved = if ([System.IO.Path]::IsPathRooted($normIdef)) {
            $normIdef
        } else {
            [System.IO.Path]::Combine($baseDir, $normIdef)
        }
        [void]$rawCands.Add($resolved)
    }

    $seen = @{}
    $result = New-Object System.Collections.ArrayList
    foreach ($cand in $rawCands) {
        if (-not $cand -or (-not (Test-Path -LiteralPath $cand -PathType Container))) {
            continue
        }
        $full = (Resolve-Path -LiteralPath $cand).Path
        $normKey = $full.ToLowerInvariant()
        if (-not $seen.ContainsKey($normKey)) {
            $seen[$normKey] = $true
            [void]$result.Add($full)
        }
    }
    return @($result.ToArray())
}

function Get-ZoteroProfilesIniCount {
    $baseDir = if ($env:PLATO_ZOTERO_PROFILES_DIR) {
        $env:PLATO_ZOTERO_PROFILES_DIR
    } elseif ($env:APPDATA) {
        Join-Path $env:APPDATA 'Zotero\Zotero'
    } else {
        return 0
    }

    $iniPath = Join-Path $baseDir 'profiles.ini'
    if (-not (Test-Path -LiteralPath $iniPath -PathType Leaf)) {
        return 0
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
                $current = @{ Path = ''; IsRelative = '1' }
                [void]$profiles.Add($current)
            }
            continue
        }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        $key = $line.Substring(0, $eq).Trim()
        $val = $line.Substring($eq + 1).Trim()
        if ($null -ne $current) {
            if ($key -eq 'Path' -or $key -eq 'IsRelative') {
                $current[$key] = $val
            }
        } elseif ($section.StartsWith('Install') -and $key -eq 'Default' -and $val) {
            [void]$installDefaults.Add($val)
        }
    }

    $rawCands = New-Object System.Collections.ArrayList
    foreach ($p in $profiles) {
        if (-not $p.Path) { continue }
        $normPath = $p.Path -replace '/', '\'
        $resolved = if ($p.IsRelative -eq '0' -or [System.IO.Path]::IsPathRooted($normPath)) {
            $normPath
        } else {
            [System.IO.Path]::Combine($baseDir, $normPath)
        }
        [void]$rawCands.Add($resolved)
    }
    foreach ($idef in $installDefaults) {
        $normIdef = $idef -replace '/', '\'
        $resolved = if ([System.IO.Path]::IsPathRooted($normIdef)) {
            $normIdef
        } else {
            [System.IO.Path]::Combine($baseDir, $normIdef)
        }
        [void]$rawCands.Add($resolved)
    }

    $seen = @{}
    foreach ($cand in $rawCands) {
        if (-not $cand) { continue }
        $normVal = if (Test-Path -LiteralPath $cand -PathType Container) {
            (Resolve-Path -LiteralPath $cand).Path
        } else {
            $cand
        }
        $normKey = $normVal.TrimEnd('\', '/').ToLowerInvariant()
        if (-not $seen.ContainsKey($normKey)) {
            $seen[$normKey] = $true
        }
    }
    return $seen.Count
}

function Test-ProfileHasAddonInstalled {
    param([string]$ProfileDir = '')
    if (-not $ProfileDir -or (-not (Test-Path -LiteralPath $ProfileDir -PathType Container))) {
        return $false
    }
    $extDir = Join-Path $ProfileDir 'extensions'
    if (-not (Test-Path -LiteralPath $extDir -PathType Container) -or (Test-IsReparsePoint -Path $extDir)) {
        return $false
    }
    $xpiTarget = Join-Path $extDir "$($script:AddonId).xpi"
    $dirTarget = Join-Path $extDir $script:AddonId
    return ((Test-Path -LiteralPath $xpiTarget) -or (Test-Path -LiteralPath $dirTarget))
}

function Test-OtherProfileHasAddonInstalled {
    param([string[]]$TargetedProfileDirs = @())
    $allProfiles = @(Resolve-AllZoteroProfiles)
    if ($allProfiles.Count -eq 0) {
        return $false
    }
    $targetedSet = @{}
    foreach ($tDir in $TargetedProfileDirs) {
        if (-not $tDir) { continue }
        $normT = if (Test-Path -LiteralPath $tDir -PathType Container) {
            (Resolve-Path -LiteralPath $tDir).Path
        } else {
            $tDir
        }
        $targetedSet[$normT.TrimEnd('\', '/').ToLowerInvariant()] = $true
    }
    foreach ($pDir in $allProfiles) {
        $normP = $pDir.TrimEnd('\', '/').ToLowerInvariant()
        if ($targetedSet.ContainsKey($normP)) {
            continue
        }
        if (Test-ProfileHasAddonInstalled -ProfileDir $pDir) {
            return $true
        }
    }
    return $false
}

function Test-ProfileLockHeld {
    param([Parameter(Mandatory = $true)][string]$LockPath)
    if (-not (Test-Path -LiteralPath $LockPath -PathType Leaf)) {
        return $false
    }
    if (Test-IsReparsePoint -Path $LockPath) {
        return $false
    }
    try {
        $stream = [System.IO.File]::Open(
            $LockPath,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::None
        )
        $stream.Dispose()
        return $false
    } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
        return $false
    } catch [System.UnauthorizedAccessException] {
        try {
            $roStream = [System.IO.File]::Open(
                $LockPath,
                [System.IO.FileMode]::Open,
                [System.IO.FileAccess]::Read,
                [System.IO.FileShare]::None
            )
            $roStream.Dispose()
            return $false
        } catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
            return $false
        } catch [System.IO.IOException] {
            return $true
        } catch {
            return $false
        }
    } catch [System.IO.IOException] {
        return $true
    } catch {
        return $false
    }
}

function Test-ZoteroRunning {
    param([string]$ProfileDir = '')

    if ($ProfileDir) {
        if ((Test-ProfileLockHeld -LockPath (Join-Path $ProfileDir 'parent.lock')) -or
            (Test-ProfileLockHeld -LockPath (Join-Path $ProfileDir '.parentlock'))) {
            return $true
        }
    }

    if ($env:PLATO_SKIP_PROCESS_CHECK -eq '1') {
        return $false
    }

    $procs = @(Get-Process -Name 'zotero' -ErrorAction SilentlyContinue)
    return ($procs.Count -gt 0)
}

function Remove-OfflineUserJsPolicy {
    param(
        [string]$ProfileDir = '',
        [switch]$DryRunMode
    )
    if (-not $ProfileDir) { return }
    $userJsPath = Join-Path $ProfileDir 'user.js'
    if (-not (Test-Path -LiteralPath $userJsPath)) {
        return
    }
    if (Test-IsReparsePoint -Path $userJsPath) {
        Write-UninstallerWarning "refusing to modify symlink or reparse point at $userJsPath"
        return
    }
    if (-not (Test-Path -LiteralPath $userJsPath -PathType Leaf)) {
        Write-UninstallerWarning "refusing to modify non-regular file at $userJsPath"
        return
    }

    try {
        $rawText = [System.IO.File]::ReadAllText($userJsPath, [System.Text.Encoding]::UTF8)
        $existingLines = [System.IO.File]::ReadAllLines($userJsPath, [System.Text.Encoding]::UTF8)
    } catch {
        Write-UninstallerWarning "skipping unreadable $userJsPath; remove any Platonic Search offline policy manually if present"
        return
    }
    $eol = if ($rawText.Contains("`r`n")) { "`r`n" } elseif ($rawText.Contains("`n")) { "`n" } else { "`r`n" }
    $commentLine = '// Platonic Search offline install: block outbound model downloads.'
    $deniedRegex = '^\s*user_pref\s*\(\s*["'']extensions\.plato\.egress\.encoderFetch["'']\s*,\s*["'']denied["'']\s*\)\s*;\s*$'

    $keptLines = New-Object System.Collections.ArrayList
    $removedAny = $false
    foreach ($line in $existingLines) {
        if (($line.Trim() -eq $commentLine) -or ($line -match $deniedRegex)) {
            $removedAny = $true
            continue
        }
        [void]$keptLines.Add($line)
    }

    if (-not $removedAny) {
        return
    }

    $hasNonEmpty = $false
    foreach ($kept in $keptLines) {
        if (-not [string]::IsNullOrWhiteSpace($kept)) {
            $hasNonEmpty = $true
            break
        }
    }

    if ($DryRunMode) {
        if ($hasNonEmpty) {
            Write-Info "dry run: would remove Platonic Search offline egress policy from $userJsPath"
        } else {
            Write-Info "dry run: would remove $userJsPath (empty after removing Platonic Search offline policy)"
        }
        return
    }

    if (-not $hasNonEmpty) {
        Remove-Item -LiteralPath $userJsPath -Force
        Write-Info "removed $userJsPath (empty after removing Platonic Search offline policy)"
        return
    }

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $stagePath = Join-Path $ProfileDir ('.user.js.tmp.' + [System.Guid]::NewGuid().ToString('N'))
    $updatedContent = ($keptLines.ToArray() -join $eol) + $eol
    try {
        [System.IO.File]::WriteAllText($stagePath, $updatedContent, $utf8NoBom)
        Move-Item -LiteralPath $stagePath -Destination $userJsPath -Force
    } catch {
        if (Test-Path -LiteralPath $stagePath) {
            Remove-Item -LiteralPath $stagePath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    Write-Info "removed Platonic Search offline egress policy from $userJsPath"
}

function Test-IsReparsePoint {
    param([Parameter(Mandatory = $true)][string]$Path)
    try {
        $attrs = [System.IO.File]::GetAttributes($Path)
        return (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
    } catch {
        return $false
    }
}

function Remove-TreeReparseSafe {
    param([Parameter(Mandatory = $true)][string]$Path)

    $getAttrs = {
        param([string]$Target)
        try {
            return [System.IO.File]::GetAttributes($Target)
        } catch {
            return $null
        }
    }

    $rootAttrs = & $getAttrs $Path
    if ($null -eq $rootAttrs) {
        return
    }

    $stack = New-Object System.Collections.Stack
    $stack.Push(@{ Path = $Path; Expanded = $false })

    while ($stack.Count -gt 0) {
        $frame = $stack.Pop()
        $curPath = [string]$frame.Path
        $attrs = & $getAttrs $curPath
        if ($null -eq $attrs) {
            continue
        }

        $isReparse = (($attrs -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
        $isDir = (($attrs -band [System.IO.FileAttributes]::Directory) -ne 0)

        if ($isReparse) {
            # Unlink the junction or symlink itself without ever traversing into its target.
            if ($isDir) {
                [System.IO.Directory]::Delete($curPath, $false)
            } else {
                [System.IO.File]::Delete($curPath)
            }
            continue
        }

        if (-not $isDir) {
            if (($attrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                [System.IO.File]::SetAttributes(
                    $curPath,
                    ($attrs -band (-bnot [System.IO.FileAttributes]::ReadOnly))
                )
            }
            [System.IO.File]::Delete($curPath)
            continue
        }

        if (-not $frame.Expanded) {
            $stack.Push(@{ Path = $curPath; Expanded = $true })
            foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($curPath)) {
                $stack.Push(@{ Path = $entry; Expanded = $false })
            }
        } else {
            if (($attrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                [System.IO.File]::SetAttributes(
                    $curPath,
                    ($attrs -band (-bnot [System.IO.FileAttributes]::ReadOnly))
                )
            }
            [System.IO.Directory]::Delete($curPath, $false)
        }
    }
}

function Test-HasPlatoBuildFactsMarker {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not $Path -or (Test-IsReparsePoint -Path $Path)) {
        return $false
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $false
    }
    $marker = 'PLATO-BUILD-FACTS/1'
    $overlap = $marker.Length - 1
    $chunkSize = 262144
    $buffer = New-Object byte[] ($chunkSize + $overlap)
    $latin1 = [System.Text.Encoding]::GetEncoding(28591)
    try {
        $stream = [System.IO.File]::Open(
            $Path,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::ReadWrite
        )
        try {
            $carry = 0
            while ($true) {
                $read = $stream.Read($buffer, $carry, $chunkSize)
                if ($read -le 0) { break }
                $total = $carry + $read
                $text = $latin1.GetString($buffer, 0, $total)
                if ($text.IndexOf($marker, [System.StringComparison]::Ordinal) -ge 0) {
                    return $true
                }
                if ($total -ge $overlap) {
                    $carry = $overlap
                    [System.Array]::Copy($buffer, $total - $carry, $buffer, 0, $carry)
                } else {
                    $carry = $total
                }
            }
        } finally {
            $stream.Dispose()
        }
    } catch {
        return $false
    }
    return $false
}

function Test-IsPlatoOwnedExe {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not $Path -or (Test-IsReparsePoint -Path $Path)) {
        return $false
    }
    return (Test-HasPlatoBuildFactsMarker -Path $Path)
}

function Find-PlatoPruneExe {
    param(
        [string]$PrimaryExe = '',
        [string]$ZoteroDataDir = ''
    )

    if ($PrimaryExe -and (Test-PlatoSubcommand -PlatoExe $PrimaryExe -Group 'profiles' -Verb 'prune')) {
        return $PrimaryExe
    }

    foreach ($cmdName in @('platonic.exe', 'platonic')) {
        $cmds = @(Get-Command -Name $cmdName -CommandType Application -All -ErrorAction SilentlyContinue)
        foreach ($cmd in $cmds) {
            $src = [string]$cmd.Source
            if (-not $src) { continue }
            if ($PrimaryExe -and $src.Equals($PrimaryExe, [System.StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            if (Test-PlatoSubcommand -PlatoExe $src -Group 'profiles' -Verb 'prune') {
                return $src
            }
        }
    }

    if ($ZoteroDataDir) {
        $trimmed = $ZoteroDataDir.TrimEnd('\', '/')
        if ($trimmed -and ($trimmed -notmatch '^[A-Za-z]:$')) {
            $platoDir = Join-Path $trimmed 'plato'
            $payloadRoot = Join-Path $platoDir 'sidecar-payload'
            if ((-not (Test-IsReparsePoint -Path $platoDir)) -and
                (Test-Path -LiteralPath $platoDir -PathType Container) -and
                (-not (Test-IsReparsePoint -Path $payloadRoot)) -and
                (Test-Path -LiteralPath $payloadRoot -PathType Container)) {

                $directExe = Join-Path $payloadRoot 'platonic.exe'
                if (Test-PlatoSubcommand -PlatoExe $directExe -Group 'profiles' -Verb 'prune') {
                    return $directExe
                }

                $subDirs = @(Get-ChildItem -LiteralPath $payloadRoot -Directory -Force -ErrorAction SilentlyContinue)
                foreach ($sub in $subDirs) {
                    if (Test-IsReparsePoint -Path $sub.FullName) { continue }
                    $nestedExe = Join-Path $sub.FullName 'platonic.exe'
                    if (Test-PlatoSubcommand -PlatoExe $nestedExe -Group 'profiles' -Verb 'prune') {
                        return $nestedExe
                    }
                    $assetsDir = Join-Path $sub.FullName 'assets'
                    $sidecarDir = Join-Path $assetsDir 'sidecar'
                    if ((-not (Test-IsReparsePoint -Path $assetsDir)) -and
                        (Test-Path -LiteralPath $assetsDir -PathType Container) -and
                        (-not (Test-IsReparsePoint -Path $sidecarDir)) -and
                        (Test-Path -LiteralPath $sidecarDir -PathType Container)) {
                        $tripleDirs = @(Get-ChildItem -LiteralPath $sidecarDir -Directory -Force -ErrorAction SilentlyContinue)
                        foreach ($tDir in $tripleDirs) {
                            if (Test-IsReparsePoint -Path $tDir.FullName) { continue }
                            $payloadExe = Join-Path $tDir.FullName 'platonic.exe'
                            if (Test-PlatoSubcommand -PlatoExe $payloadExe -Group 'profiles' -Verb 'prune') {
                                return $payloadExe
                            }
                        }
                    }
                }

                $directAssets = Join-Path $payloadRoot 'assets'
                $directSidecar = Join-Path $directAssets 'sidecar'
                if ((-not (Test-IsReparsePoint -Path $directAssets)) -and
                    (Test-Path -LiteralPath $directAssets -PathType Container) -and
                    (-not (Test-IsReparsePoint -Path $directSidecar)) -and
                    (Test-Path -LiteralPath $directSidecar -PathType Container)) {
                    $directTriples = @(Get-ChildItem -LiteralPath $directSidecar -Directory -Force -ErrorAction SilentlyContinue)
                    foreach ($dtDir in $directTriples) {
                        if (Test-IsReparsePoint -Path $dtDir.FullName) { continue }
                        $directPayloadExe = Join-Path $dtDir.FullName 'platonic.exe'
                        if (Test-PlatoSubcommand -PlatoExe $directPayloadExe -Group 'profiles' -Verb 'prune') {
                            return $directPayloadExe
                        }
                    }
                }
            }
        }
    }

    return ''
}

function Resolve-PlatoConfigRoot {
    if ($env:PLATO_CONFIG_ROOT) {
        return $env:PLATO_CONFIG_ROOT
    }
    if ($env:PLATO_PROFILE_ROOT) {
        return $env:PLATO_PROFILE_ROOT
    }
    if ($env:APPDATA) {
        return (Join-Path $env:APPDATA 'Plato\config')
    }
    return ''
}

function Resolve-ZoteroDataDirFromPrefs {
    param([string]$ProfileDir)
    if (-not $ProfileDir) { return '' }
    $prefsPath = Join-Path $ProfileDir 'prefs.js'
    if (-not (Test-Path -LiteralPath $prefsPath -PathType Leaf)) { return '' }
    if (Test-IsReparsePoint -Path $prefsPath) { return '' }

    $useCustom = ''
    $dataDir = ''
    foreach ($rawLine in [System.IO.File]::ReadAllLines($prefsPath)) {
        $line = $rawLine.Trim()
        if ($line -match '^user_pref\(\s*"extensions\.zotero\.useDataDir"\s*,\s*(true|false)\s*\)\s*;') {
            $useCustom = $Matches[1]
        } elseif ($line -match '^user_pref\(\s*"extensions\.zotero\.dataDir"\s*,\s*"((?:\\.|[^"\\])*)"\s*\)\s*;') {
            $rawVal = $Matches[1]
            $sb = New-Object System.Text.StringBuilder
            for ($i = 0; $i -lt $rawVal.Length; $i++) {
                $ch = $rawVal[$i]
                if ($ch -eq '\' -and ($i + 1) -lt $rawVal.Length) {
                    $nxt = $rawVal[$i + 1]
                    if ($nxt -eq '\' -or $nxt -eq '"' -or $nxt -eq "'" -or $nxt -eq '/') {
                        [void]$sb.Append($nxt)
                        $i++
                        continue
                    }
                }
                [void]$sb.Append($ch)
            }
            $dataDir = $sb.ToString()
        }
    }
    if ($useCustom -eq 'true' -and $dataDir) {
        return $dataDir
    }
    return ''
}

function Resolve-ZoteroDataDir {
    param([string]$ProfileDir)
    if ($env:PLATO_ZOTERO_DATA_DIR) {
        return $env:PLATO_ZOTERO_DATA_DIR
    }
    if ($env:PLATO_DATA_DIR) {
        return $env:PLATO_DATA_DIR
    }
    $fromPrefs = Resolve-ZoteroDataDirFromPrefs -ProfileDir $ProfileDir
    if ($fromPrefs) {
        return $fromPrefs
    }
    if ($env:USERPROFILE) {
        return (Join-Path $env:USERPROFILE 'Zotero')
    }
    if ($env:HOME) {
        return (Join-Path $env:HOME 'Zotero')
    }
    return ''
}

function Remove-PlatoDataSubdir {
    param(
        [string]$ZoteroDataDir,
        [switch]$DryRunMode
    )
    if (-not $ZoteroDataDir) { return }
    $trimmedDataDir = $ZoteroDataDir.TrimEnd('\', '/')
    if (-not $trimmedDataDir -or ($trimmedDataDir -match '^[A-Za-z]:$')) { return }
    $platoDataDir = Join-Path $trimmedDataDir 'plato'
    $leafName = [System.IO.Path]::GetFileName($platoDataDir)
    if ($leafName -ceq 'plato' -and (Test-Path -LiteralPath $platoDataDir)) {
        if (Test-IsReparsePoint -Path $platoDataDir) {
            Write-UninstallerWarning "refusing to remove symlink or junction at $platoDataDir"
        } elseif (Test-Path -LiteralPath $platoDataDir -PathType Container) {
            if ($DryRunMode) {
                Write-Info "dry run: would remove $platoDataDir (downloaded models and sidecar payload)"
            } else {
                Remove-TreeReparseSafe -Path $platoDataDir
                Write-Info "removed $platoDataDir (downloaded models and sidecar payload)"
            }
        }
    }
}

function Remove-PlatoLocalData {
    param(
        [string]$PlatoExe,
        [string]$ProfileDir,
        [string[]]$TargetProfileDirs = @(),
        [switch]$DryRunMode
    )

    $dirsToCheck = if ($TargetProfileDirs.Count -gt 0) { $TargetProfileDirs } else { @($ProfileDir) }
    if (-not $DryRunMode) {
        foreach ($chkDir in $dirsToCheck) {
            if (Test-ZoteroRunning -ProfileDir $chkDir) {
                $script:DataSkippedRunning = $true
                Write-UninstallerWarning 'Zotero appears to be running; skipping removal of Platonic Search local data (plato.db, feeds_index.db, feeds_decisions.db, downloaded models, and encryption key). Close Zotero and re-run this uninstaller to clear remaining local data.'
                return
            }
        }
    }

    $zoteroDataDir = Resolve-ZoteroDataDir -ProfileDir $ProfileDir
    $pruneExe = if (-not $DryRunMode) {
        Find-PlatoPruneExe -PrimaryExe $PlatoExe -ZoteroDataDir $zoteroDataDir
    } else {
        ''
    }

    $configRoot = Resolve-PlatoConfigRoot
    $validProfileCount = 0
    $children = @()
    $configRootReadableDir = $false
    if ($configRoot -and (Test-Path -LiteralPath $configRoot -PathType Container) -and (-not (Test-IsReparsePoint -Path $configRoot))) {
        $configRootReadableDir = $true
        $children = @(Get-ChildItem -LiteralPath $configRoot -Force -ErrorAction SilentlyContinue)
        foreach ($scanChild in $children) {
            if (($scanChild.Name -cmatch '^[0-9a-f]{16}$') -and ($scanChild -is [System.IO.DirectoryInfo]) -and (-not (Test-IsReparsePoint -Path $scanChild.FullName))) {
                $validProfileCount++
            }
        }
    }

    if (-not $AllProfiles) {
        $iniProfileCount = Get-ZoteroProfilesIniCount
        if ($validProfileCount -gt 1) {
            $script:DataSkippedMultiProfile = $true
            $script:DataSkippedMultiProfileReason = 'hash_dirs'
            Write-UninstallerWarning "found $validProfileCount Platonic Search profile directories under $configRoot; skipping cross-profile database and Credential Manager removal (plato.db, feeds_index.db, feeds_decisions.db, grants.db, audit.jsonl, and encryption keys) so other Zotero profiles stay intact. Pass -AllProfiles to remove all profiles, run 'platonic.exe profiles prune --profile <hash> --yes', or uninstall inside Zotero (Tools > Plugins) to clear a single profile."
            return
        } elseif ($iniProfileCount -gt 1) {
            $script:DataSkippedMultiProfile = $true
            $script:DataSkippedMultiProfileReason = 'profiles_ini'
            Write-UninstallerWarning "Zotero profiles.ini lists $iniProfileCount profiles; skipping Platonic Search local data and Credential Manager removal (plato.db, feeds_index.db, feeds_decisions.db, grants.db, audit.jsonl, downloaded models, and encryption keys) so other Zotero profiles stay intact. Pass -AllProfiles to remove the plugin and local data across all profiles, run 'platonic.exe profiles prune --profile <hash> --yes', or uninstall inside Zotero (Tools > Plugins) to clear a single profile."
            return
        } elseif (Test-OtherProfileHasAddonInstalled -TargetedProfileDirs $dirsToCheck) {
            $script:DataSkippedMultiProfile = $true
            $script:DataSkippedMultiProfileReason = 'other_addon'
            Write-UninstallerWarning "another Zotero profile still has Platonic Search installed; skipping Platonic Search local data and Credential Manager removal (plato.db, feeds_index.db, feeds_decisions.db, grants.db, audit.jsonl, downloaded models, and encryption keys) so that profile stays intact. Pass -AllProfiles to remove the plugin and local data across all profiles, run 'platonic.exe profiles prune --profile <hash> --yes', or uninstall inside Zotero (Tools > Plugins) to clear a single profile."
            return
        }
    }

    if ($configRoot -and (Test-Path -LiteralPath $configRoot -PathType Container)) {
        if (Test-IsReparsePoint -Path $configRoot) {
            Write-UninstallerWarning "refusing to scan symlink or junction at $configRoot"
        } elseif ($configRootReadableDir) {
            foreach ($child in $children) {
                $name = $child.Name
                if ($name -cnotmatch '^[0-9a-f]{16}$') { continue }
                $entryPath = $child.FullName
                if ((Test-IsReparsePoint -Path $entryPath) -or (-not ($child -is [System.IO.DirectoryInfo]))) {
                    Write-UninstallerWarning "refusing to remove non-directory or link at $entryPath"
                    continue
                }
                if ($DryRunMode) {
                    Write-Info "dry run: would prune Platonic Search profile $name ($entryPath) and its Windows Credential Manager entry"
                    continue
                }
                if ($pruneExe) {
                    $prevRoot = $env:PLATO_PROFILE_ROOT
                    $prevOutput = $env:PLATO_OUTPUT
                    $env:PLATO_PROFILE_ROOT = $configRoot
                    Remove-Item -Path 'Env:\PLATO_OUTPUT' -ErrorAction SilentlyContinue
                    try {
                        $pruneRes = Invoke-NativeCommand -FilePath $pruneExe -Arguments @('profiles', 'prune', '--profile', $name, '--yes')
                        if ($pruneRes.ExitCode -eq 0) {
                            $combinedPrune = "$($pruneRes.StdOut)`n$($pruneRes.StdErr)"
                            if ($combinedPrune -match 'credential store cleanup failed|encryption key cleanup failed') {
                                $script:KeyringRemovalSkipped = $true
                                Write-UninstallerWarning "removed profile files for $name, but 'platonic.exe profiles prune' could not clear its Windows Credential Manager entry. Open Credential Manager -> Windows Credentials -> Generic Credentials and remove any entry for 'plato-db-install-secret/$name' (service 'Plato') if present."
                            } elseif ($pruneRes.StdOut -match 'removed encryption key') {
                                $script:KeyringRemovedCount++
                                Write-Info "pruned Platonic Search profile $name and removed encryption key via 'platonic.exe profiles prune'"
                            } elseif ($pruneRes.StdOut -match 'encryption key kept') {
                                $script:KeyringKeptCount++
                                Write-Info "pruned Platonic Search profile $name via 'platonic.exe profiles prune' (encryption key kept)"
                            } elseif ($pruneRes.StdOut -match 'no encryption key present') {
                                Write-Info "pruned Platonic Search profile $name via 'platonic.exe profiles prune' (no encryption key was present)"
                            } else {
                                $script:KeyringRemovalSkipped = $true
                                Write-UninstallerWarning "pruned profile files for $name, but could not confirm Windows Credential Manager removal from 'platonic.exe profiles prune' output. Check Credential Manager -> Windows Credentials -> Generic Credentials for 'plato-db-install-secret/$name' (service 'Plato')."
                            }
                        } else {
                            $script:DataSkippedRunning = $true
                            Write-UninstallerWarning "skipping Platonic Search profile $name ($entryPath): 'platonic.exe profiles prune' exited with code $($pruneRes.ExitCode), which indicates the profile is locked or in use by Zotero or a running Platonic Search process. Close Zotero and any running Platonic Search processes and re-run this uninstaller to remove remaining local data."
                        }
                    } catch {
                        $script:DataSkippedRunning = $true
                        Write-UninstallerWarning "skipping Platonic Search profile $name ($entryPath): 'platonic.exe profiles prune' could not complete, which indicates the profile is locked or in use. Close Zotero and any running Platonic Search processes and re-run this uninstaller to remove remaining local data."
                    } finally {
                        if ($null -eq $prevRoot) {
                            Remove-Item -Path 'Env:\PLATO_PROFILE_ROOT' -ErrorAction SilentlyContinue
                        } else {
                            $env:PLATO_PROFILE_ROOT = $prevRoot
                        }
                        if ($null -eq $prevOutput) {
                            Remove-Item -Path 'Env:\PLATO_OUTPUT' -ErrorAction SilentlyContinue
                        } else {
                            $env:PLATO_OUTPUT = $prevOutput
                        }
                    }
                } else {
                    if ((Test-Path -LiteralPath $entryPath -PathType Container) -and (-not (Test-IsReparsePoint -Path $entryPath))) {
                        Remove-TreeReparseSafe -Path $entryPath
                        Write-Info "removed Platonic Search profile directory $entryPath"
                    }
                    $script:KeyringRemovalSkipped = $true
                    Write-UninstallerWarning "removed profile files for $name, but no Platonic CLI binary was available to clear its Windows Credential Manager entry. Open Credential Manager -> Windows Credentials -> Generic Credentials and remove any entry for 'plato-db-install-secret/$name' (service 'Plato') if present."
                }
            }

            if ((-not $PluginOnly) -and (-not $script:DataSkippedRunning)) {
                $licensesDir = Join-Path $configRoot 'licenses'
                if (Test-IsReparsePoint -Path $licensesDir) {
                    Write-UninstallerWarning "refusing to remove symlink or junction at $licensesDir"
                } elseif (Test-Path -LiteralPath $licensesDir -PathType Container) {
                    if ($DryRunMode) {
                        Write-Info "dry run: would remove license notices in $licensesDir"
                    } else {
                        foreach ($noticeName in @('THIRD-PARTY-NOTICES.txt', 'LICENSE-FIRST-PARTY.txt')) {
                            $noticePath = Join-Path $licensesDir $noticeName
                            if (Test-IsReparsePoint -Path $noticePath) {
                                Write-UninstallerWarning "refusing to remove symlink or reparse point at $noticePath"
                            } elseif (Test-Path -LiteralPath $noticePath -PathType Leaf) {
                                Remove-Item -LiteralPath $noticePath -Force
                                Write-Info "removed $noticePath"
                            }
                        }
                        $remLicenses = @(Get-ChildItem -LiteralPath $licensesDir -Force -ErrorAction SilentlyContinue)
                        if ($remLicenses.Count -eq 0) {
                            Remove-Item -LiteralPath $licensesDir -Force -ErrorAction SilentlyContinue
                            Write-Info "removed empty directory $licensesDir"
                        }
                    }
                }
            }

            if (-not $DryRunMode) {
                $remConfig = @(Get-ChildItem -LiteralPath $configRoot -Force -ErrorAction SilentlyContinue)
                if ($remConfig.Count -eq 0) {
                    Remove-Item -LiteralPath $configRoot -Force -ErrorAction SilentlyContinue
                    Write-Info "removed empty config directory $configRoot"
                    $leaf = [System.IO.Path]::GetFileName($configRoot.TrimEnd('\', '/'))
                    $parentDir = Split-Path -Parent $configRoot
                    if ($leaf.Equals('config', [System.StringComparison]::OrdinalIgnoreCase) -and
                        $parentDir -and
                        [System.IO.Path]::GetFileName($parentDir.TrimEnd('\', '/')).Equals('Plato', [System.StringComparison]::OrdinalIgnoreCase) -and
                        (-not (Test-IsReparsePoint -Path $parentDir))) {
                        $remParent = @(Get-ChildItem -LiteralPath $parentDir -Force -ErrorAction SilentlyContinue)
                        if ($remParent.Count -eq 0) {
                            Remove-Item -LiteralPath $parentDir -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
            }
        }
    }

    if ((-not $script:DataSkippedMultiProfile) -and (-not $script:DataSkippedRunning)) {
        if ($AllProfiles -and $TargetProfileDirs.Count -gt 0) {
            $seenDataDirs = @{}
            foreach ($tDir in $TargetProfileDirs) {
                $pDataDir = Resolve-ZoteroDataDir -ProfileDir $tDir
                if (-not $pDataDir) { continue }
                $normKey = $pDataDir.TrimEnd('\', '/').ToLowerInvariant()
                if (-not $seenDataDirs.ContainsKey($normKey)) {
                    $seenDataDirs[$normKey] = $true
                    Remove-PlatoDataSubdir -ZoteroDataDir $pDataDir -DryRunMode:$DryRunMode
                }
            }
        } else {
            Remove-PlatoDataSubdir -ZoteroDataDir $zoteroDataDir -DryRunMode:$DryRunMode
        }
    }
}

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @()
    )
    $prevEap = $ErrorActionPreference
    $stdoutLines = New-Object System.Collections.ArrayList
    $stderrLines = New-Object System.Collections.ArrayList
    $exitCode = -1
    try {
        $ErrorActionPreference = 'Continue'
        $global:LASTEXITCODE = 0
        $rawOutput = & $FilePath @Arguments 2>&1
        $exitCode = $global:LASTEXITCODE
        foreach ($item in @($rawOutput)) {
            if ($null -eq $item) { continue }
            if ($item -is [System.Management.Automation.ErrorRecord]) {
                [void]$stderrLines.Add($item.ToString())
            } else {
                [void]$stdoutLines.Add([string]$item)
            }
        }
    } catch {
        $exitCode = if ($global:LASTEXITCODE -and $global:LASTEXITCODE -ne 0) { $global:LASTEXITCODE } else { 1 }
        [void]$stderrLines.Add($_.Exception.Message)
    } finally {
        $ErrorActionPreference = $prevEap
    }
    return @{
        ExitCode = $exitCode
        StdOut   = ($stdoutLines.ToArray() -join "`n")
        StdErr   = ($stderrLines.ToArray() -join "`n")
    }
}

function Test-PlatoSubcommand {
    param(
        [string]$PlatoExe,
        [string]$Group,
        [string]$Verb
    )
    if (-not $PlatoExe -or -not (Test-IsPlatoOwnedExe -Path $PlatoExe)) {
        return $false
    }
    $prevOutput = $env:PLATO_OUTPUT
    Remove-Item -Path 'Env:\PLATO_OUTPUT' -ErrorAction SilentlyContinue
    try {
        $res = Invoke-NativeCommand -FilePath $PlatoExe -Arguments @($Group, $Verb, '--help')
        return ($res.ExitCode -eq 0)
    } finally {
        if ($null -eq $prevOutput) {
            Remove-Item -Path 'Env:\PLATO_OUTPUT' -ErrorAction SilentlyContinue
        } else {
            $env:PLATO_OUTPUT = $prevOutput
        }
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

function Get-UserEnvironmentSubKey {
    if ($env:PLATO_TEST_USER_ENV_KEY) {
        return $env:PLATO_TEST_USER_ENV_KEY.Trim('\', '/')
    }
    return 'Environment'
}

function Read-RawUserPathRegistry {
    $subKey = Get-UserEnvironmentSubKey
    $regPsPath = "HKCU:\$subKey"
    if (-not (Test-Path -LiteralPath $regPsPath)) {
        return @{
            Value   = ''
            Kind    = 'ExpandString'
            Present = $false
        }
    }

    $tmpBase = if ($env:TEMP) {
        $env:TEMP
    } elseif ($env:TMP) {
        $env:TMP
    } elseif ($env:LOCALAPPDATA) {
        Join-Path $env:LOCALAPPDATA 'Temp'
    } else {
        '.'
    }
    if (-not (Test-Path -LiteralPath $tmpBase -PathType Container)) {
        New-Item -ItemType Directory -Path $tmpBase -Force | Out-Null
    }
    $tmpReg = Join-Path $tmpBase ('plato-path-' + [guid]::NewGuid().ToString('N') + '.reg')
    $regExe = if ($env:SystemRoot) {
        Join-Path $env:SystemRoot 'System32\reg.exe'
    } else {
        'reg.exe'
    }

    try {
        $global:LASTEXITCODE = 0
        & $regExe export "HKCU\$subKey" $tmpReg /y *> $null
        if ($global:LASTEXITCODE -ne 0 -or (-not (Test-Path -LiteralPath $tmpReg -PathType Leaf))) {
            throw "$($script:Prog): reg.exe export failed for HKCU\$subKey (exit $($global:LASTEXITCODE))"
        }
        $lines = @(Get-Content -LiteralPath $tmpReg -Encoding Unicode)
        $targetHeader = "[HKEY_CURRENT_USER\$subKey]"
        $inTargetSection = $false
        $inPathHex = $false
        $hexTokens = @()
        $regKind = 'ExpandString'
        $plainVal = $null
        $foundValue = $false

        foreach ($ln in $lines) {
            $trimmedLine = $ln.Trim()
            if (-not $inPathHex -and $trimmedLine.StartsWith('[') -and $trimmedLine.EndsWith(']')) {
                if ($trimmedLine.Equals($targetHeader, [StringComparison]::OrdinalIgnoreCase)) {
                    $inTargetSection = $true
                    continue
                }
                if ($inTargetSection) {
                    break
                }
                continue
            }
            if (-not $inTargetSection) {
                continue
            }
            if (-not $inPathHex) {
                if ($ln -imatch '^"Path"=hex\(2\):(.*)$') {
                    $foundValue = $true
                    $regKind = 'ExpandString'
                    $rest = $Matches[1].Trim()
                    if ($rest.EndsWith('\')) {
                        $inPathHex = $true
                        $hexTokens += ($rest.Substring(0, $rest.Length - 1) -split ',')
                    } else {
                        $hexTokens += ($rest -split ',')
                        break
                    }
                } elseif ($ln -imatch '^"Path"="(.*)"$') {
                    $foundValue = $true
                    $regKind = 'String'
                    $plainVal = ($Matches[1] -replace '\\(["\\])', '$1')
                    break
                }
            } else {
                $rest = $ln.Trim()
                if ($rest.EndsWith('\')) {
                    $hexTokens += ($rest.Substring(0, $rest.Length - 1) -split ',')
                } else {
                    $hexTokens += ($rest -split ',')
                    $inPathHex = $false
                    break
                }
            }
        }

        if (-not $foundValue) {
            return @{
                Value   = ''
                Kind    = 'ExpandString'
                Present = $false
            }
        }

        if ($null -eq $plainVal) {
            $cleanBytes = @(
                foreach ($tok in $hexTokens) {
                    $t = $tok.Trim()
                    if ($t) { $t }
                }
            )
            $chars = @(
                for ($idx = 0; ($idx + 1) -lt $cleanBytes.Count; $idx += 2) {
                    $codeUnit = [int]('0x' + $cleanBytes[$idx + 1] + $cleanBytes[$idx])
                    if ($codeUnit -eq 0) { break }
                    [char]$codeUnit
                }
            )
            $plainVal = -join $chars
        }

        return @{
            Value   = [string]$plainVal
            Kind    = $regKind
            Present = $true
        }
    } finally {
        if (Test-Path -LiteralPath $tmpReg) {
            Remove-Item -LiteralPath $tmpReg -Force -ErrorAction SilentlyContinue
        }
    }
}

function Write-RawUserPathRegistry {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory = $true)][string]$Kind
    )
    $subKey = Get-UserEnvironmentSubKey
    $regPsPath = "HKCU:\$subKey"
    if (-not (Test-Path -LiteralPath $regPsPath)) {
        New-Item -Path $regPsPath -Force | Out-Null
    }
    $regType = if ($Kind -eq 'String') { 'String' } else { 'ExpandString' }
    Set-ItemProperty -LiteralPath $regPsPath -Name 'Path' -Value $Value -Type $regType
    if (-not $env:PLATO_TEST_USER_ENV_KEY) {
        Send-EnvironmentChangeBroadcast
    }
}

function Remove-DirFromUserPath {
    param([Parameter(Mandatory = $true)][string]$TargetDir)

    $normalizedTarget = $TargetDir.Trim().TrimEnd('\', '/')
    $testPathFile = $env:PLATO_TEST_USER_PATH_FILE
    $regKind = 'ExpandString'

    if ($testPathFile) {
        if (-not (Test-Path -LiteralPath $testPathFile -PathType Leaf)) { return }
        $rawContent = Get-Content -LiteralPath $testPathFile -Raw -Encoding UTF8
        $existing = if ($null -eq $rawContent) { '' } else { $rawContent.Trim() }
    } elseif ($env:PLATO_SKIP_USER_PATH -eq '1') {
        return
    } else {
        $regState = Read-RawUserPathRegistry
        if (-not $regState.Present) { return }
        $existing = $regState.Value
        $regKind = $regState.Kind
    }

    $removed = $false
    $kept = @(
        foreach ($part in ($existing -split ';')) {
            $trimmed = $part.Trim()
            if (-not $trimmed) { continue }
            if ($trimmed.TrimEnd('\', '/').Equals($normalizedTarget, [StringComparison]::OrdinalIgnoreCase)) {
                $removed = $true
                continue
            }
            $trimmed
        }
    )

    if ($removed) {
        $updated = ($kept -join ';')
        if ($testPathFile) {
            Set-Content -LiteralPath $testPathFile -Value $updated -NoNewline -Encoding UTF8
            Write-Info "removed $TargetDir from test user PATH"
        } else {
            Write-RawUserPathRegistry -Value $updated -Kind $regKind
            Write-Info "removed $TargetDir from your user PATH"
        }
    }
}

function Remove-PluginFromSingleProfile {
    param(
        [Parameter(Mandatory = $true)][string]$TargetProfileDir,
        [string]$ExplicitProfileArg = '',
        [string]$PlatoExe = '',
        [switch]$DryRunMode
    )

    $extDir = Join-Path $TargetProfileDir 'extensions'
    $xpiTarget = Join-Path $extDir "$($script:AddonId).xpi"
    $dirTarget = Join-Path $extDir $script:AddonId

    if (Test-IsReparsePoint -Path $extDir) {
        Write-UninstallerWarning "refusing to modify symlinked extensions directory at $extDir"
    } elseif ($DryRunMode) {
        if (Test-Path -LiteralPath $xpiTarget) {
            Write-Info "dry run: would remove $xpiTarget"
        } elseif (Test-Path -LiteralPath $dirTarget) {
            Write-Info "dry run: would remove $dirTarget"
        } else {
            Write-Info "dry run: Platonic Search plugin is not installed in $extDir"
        }
    } else {
        $delegated = $false
        if (Test-PlatoSubcommand -PlatoExe $PlatoExe -Group 'plugin' -Verb 'uninstall') {
            $delegateArgs = @('plugin', 'uninstall')
            if ($ExplicitProfileArg) {
                $delegateArgs += @('--profile', $ExplicitProfileArg)
            }
            $uninstRes = Invoke-NativeCommand -FilePath $PlatoExe -Arguments $delegateArgs
            if ($uninstRes.ExitCode -eq 0) {
                if ($uninstRes.StdOut) {
                    Write-Output $uninstRes.StdOut
                }
                Write-Info "removed Platonic Search plugin via 'platonic.exe plugin uninstall'"
                $delegated = $true
                if (Test-ZoteroRunning -ProfileDir $TargetProfileDir) {
                    Write-UninstallerWarning 'Zotero appears to be running. Please restart Zotero to finish unloading Platonic Search.'
                }
            }
        }

        if (-not $delegated) {
            $removedPlugin = $false
            if (Test-IsReparsePoint -Path $xpiTarget) {
                Write-UninstallerWarning "refusing to remove symlink or reparse point at $xpiTarget"
            } elseif (Test-Path -LiteralPath $xpiTarget) {
                Remove-Item -LiteralPath $xpiTarget -Force
                Write-Info "removed $xpiTarget"
                $removedPlugin = $true
            }
            if (Test-IsReparsePoint -Path $dirTarget) {
                Write-UninstallerWarning "refusing to remove symlink or junction at $dirTarget"
            } elseif (Test-Path -LiteralPath $dirTarget -PathType Container) {
                Remove-TreeReparseSafe -Path $dirTarget
                Write-Info "removed $dirTarget"
                $removedPlugin = $true
            }
            if ($removedPlugin) {
                if (Test-ZoteroRunning -ProfileDir $TargetProfileDir) {
                    Write-UninstallerWarning 'Zotero appears to be running. Please restart Zotero to finish unloading Platonic Search.'
                } else {
                    $cachePath = Join-Path $TargetProfileDir 'addonStartup.json.lz4'
                    if ((Test-Path -LiteralPath $cachePath -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $cachePath))) {
                        Remove-Item -LiteralPath $cachePath -Force
                        Write-Info "cleared Zotero's extension startup cache so it updates on next launch"
                    }
                }
            } else {
                Write-Info "Platonic Search plugin is not installed in $extDir"
            }
        }
    }
    Remove-OfflineUserJsPolicy -ProfileDir $TargetProfileDir -DryRunMode:$DryRunMode
}

if ($CliOnly -and $PluginOnly) {
    throw "$($script:Prog): -CliOnly and -PluginOnly cannot be used together"
}
if ($AllProfiles -and $ProfileName) {
    throw "$($script:Prog): -AllProfiles and -ProfileName cannot be used together"
}
if ($AllProfiles -and $CliOnly) {
    throw "$($script:Prog): -AllProfiles and -CliOnly cannot be used together"
}

if ($script:AddonId -notmatch '^[A-Za-z0-9._@-]+$' -or $script:AddonId -eq '.' -or $script:AddonId -eq '..') {
    throw "$($script:Prog): unsafe add-on id '$($script:AddonId)'"
}

if (-not $BinDir) {
    if ($env:LOCALAPPDATA) {
        $BinDir = Join-Path $env:LOCALAPPDATA 'Platonic-Search\bin'
    } else {
        throw "$($script:Prog): LOCALAPPDATA is unset; pass -BinDir <dir>"
    }
}

$platoExe = Join-Path $BinDir 'platonic.exe'
$script:DataSkippedRunning = $false
$script:DataSkippedMultiProfile = $false
$script:DataSkippedMultiProfileReason = ''
$script:KeyringRemovalSkipped = $false
$script:KeyringRemovedCount = 0
$script:KeyringKeptCount = 0
$profileDir = ''
$targetProfileDirs = @()

if (-not $CliOnly) {
    if ($AllProfiles) {
        $targetProfileDirs = @(Resolve-AllZoteroProfiles)
        if ($targetProfileDirs.Count -eq 0) {
            Write-Info 'no Zotero profile found; skipping plugin removal'
        } else {
            $profileDir = $targetProfileDirs[0]
            foreach ($pDir in $targetProfileDirs) {
                Remove-PluginFromSingleProfile -TargetProfileDir $pDir -ExplicitProfileArg $pDir -PlatoExe $platoExe -DryRunMode:$DryRun
            }
        }
    } else {
        $profileDir = Resolve-ZoteroProfileOptional -Requested $ProfileName
        if (-not $profileDir) {
            if ($ProfileName) {
                throw "$($script:Prog): Zotero profile '$ProfileName' not found"
            }
            Write-Info 'no Zotero profile found; skipping plugin removal'
        } else {
            $targetProfileDirs = @($profileDir)
            Remove-PluginFromSingleProfile -TargetProfileDir $profileDir -ExplicitProfileArg $ProfileName -PlatoExe $platoExe -DryRunMode:$DryRun
        }
    }

    if (-not $KeepData) {
        Remove-PlatoLocalData -PlatoExe $platoExe -ProfileDir $profileDir -TargetProfileDirs $targetProfileDirs -DryRunMode:$DryRun
    }
}

if (-not $PluginOnly) {
    if (Test-IsReparsePoint -Path $BinDir) {
        throw "$($script:Prog): refusing to remove files inside symlink or reparse point directory: $BinDir"
    }
    if (Test-IsReparsePoint -Path $platoExe) {
        throw "$($script:Prog): refusing to remove symlink or reparse point at $platoExe (pass -PluginOnly or remove it manually)"
    }
    if (Test-Path -LiteralPath $platoExe) {
        if (-not (Test-IsPlatoOwnedExe -Path $platoExe)) {
            throw "$($script:Prog): refusing to remove non-Plato file at $platoExe (pass -PluginOnly or remove it manually)"
        }
    }

    if ($DryRun) {
        if (Test-Path -LiteralPath $platoExe) {
            Write-Info "dry run: would remove $platoExe and clean user PATH entry for $BinDir"
        } else {
            Write-Info "dry run: Platonic CLI not found at $platoExe"
        }
    } else {
        $cleanedPathViaCli = $false
        if (Test-PlatoSubcommand -PlatoExe $platoExe -Group 'self' -Verb 'uninstall-path') {
            $pathUninstRes = Invoke-NativeCommand -FilePath $platoExe -Arguments @('self', 'uninstall-path', '--bin-dir', $BinDir)
            if ($pathUninstRes.ExitCode -eq 0) {
                $cleanedPathViaCli = $true
                Write-Info "cleaned user PATH via 'platonic.exe self uninstall-path'"
            }
        }

        if ((-not $cleanedPathViaCli) -or $env:PLATO_TEST_USER_PATH_FILE) {
            Remove-DirFromUserPath -TargetDir $BinDir
        }

        if (Test-Path -LiteralPath $platoExe) {
            $removedExe = $false
            for ($attempt = 0; $attempt -lt 5; $attempt++) {
                try {
                    Remove-Item -LiteralPath $platoExe -Force
                    $removedExe = $true
                    break
                } catch {
                    if ($attempt -eq 4) { throw }
                    Start-Sleep -Milliseconds 100
                }
            }
            if ($removedExe) {
                Write-Info "removed $platoExe"
            }
        } else {
            Write-Info "Platonic CLI not found at $platoExe"
        }

        $managedMarker = Join-Path $BinDir '.plato-managed.json'
        if (Test-IsReparsePoint -Path $managedMarker) {
            Write-UninstallerWarning "refusing to remove symlink or reparse point at $managedMarker"
        } elseif (Test-Path -LiteralPath $managedMarker -PathType Leaf) {
            Remove-Item -LiteralPath $managedMarker -Force
            Write-Info "removed $managedMarker"
        }

        if ((Test-Path -LiteralPath $BinDir -PathType Container) -and (-not (Test-IsReparsePoint -Path $BinDir))) {
            foreach ($stale in @(Get-ChildItem -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue | Where-Object {
                ($_.Name -like '.platonic.exe.old.*') -or ($_.Name -like '.platonic.exe.tmp.*')
            })) {
                if (-not (Test-IsReparsePoint -Path $stale.FullName)) {
                    Remove-Item -LiteralPath $stale.FullName -Force -ErrorAction SilentlyContinue
                }
            }
            $remaining = @(Get-ChildItem -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue)
            if ($remaining.Count -eq 0) {
                Remove-Item -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue
                $parentDir = Split-Path -Parent $BinDir
                if ($parentDir -and
                    (-not (Test-IsReparsePoint -Path $parentDir)) -and
                    [System.IO.Path]::GetFileName($parentDir).Equals('Platonic-Search', [System.StringComparison]::OrdinalIgnoreCase)) {
                    $parentRemaining = @(Get-ChildItem -LiteralPath $parentDir -Force -ErrorAction SilentlyContinue)
                    if ($parentRemaining.Count -eq 0) {
                        Remove-Item -LiteralPath $parentDir -Force -ErrorAction SilentlyContinue
                    }
                }
            }
        }
    }
}

if ($DryRun) {
    if ($KeepData -or $CliOnly) {
        Write-Info 'dry run complete; no files were deleted. Your Zotero library and Platonic Search local data would remain untouched.'
    } elseif ($script:DataSkippedMultiProfile) {
        if ($script:DataSkippedMultiProfileReason -eq 'hash_dirs') {
            Write-Info 'dry run complete; no files were deleted. Multiple Platonic Search profiles were found, so profile databases and Windows Credential Manager entries would be preserved unless -AllProfiles is passed.'
        } else {
            Write-Info 'dry run complete; no files were deleted. Multiple Zotero profiles were detected, so Platonic Search local data and Windows Credential Manager entries would be preserved unless -AllProfiles is passed.'
        }
    } else {
        Write-Info 'dry run complete; no files were deleted. Your Zotero library would remain untouched; Platonic Search local data, downloaded models, and encryption key would be removed.'
    }
} elseif ($KeepData -or $CliOnly) {
    Write-Info 'uninstall complete. Your Zotero library and Platonic Search local data were preserved.'
} elseif ($script:DataSkippedRunning) {
    Write-Info 'uninstall complete for uninstalled components. Zotero or a Platonic Search process was running (or a profile was locked), so Platonic Search local data was skipped; close Zotero and any running Platonic Search processes and re-run to remove remaining local data.'
} elseif ($script:DataSkippedMultiProfile) {
    if ($script:DataSkippedMultiProfileReason -eq 'hash_dirs') {
        Write-Info 'uninstall complete for targeted components. Multiple Platonic Search profiles were found, so profile databases and Windows Credential Manager entries were preserved (see warning above).'
    } else {
        Write-Info 'uninstall complete for targeted components. Multiple Zotero profiles were detected, so Platonic Search local data and Windows Credential Manager entries were preserved; pass -AllProfiles to remove data across all profiles (see warning above).'
    }
} elseif ($script:KeyringRemovalSkipped) {
    Write-Info 'uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed, but any remaining Windows Credential Manager entry could not be cleared automatically (see warning above).'
} elseif ($script:KeyringKeptCount -gt 0 -and $script:KeyringRemovedCount -gt 0) {
    Write-Info 'uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed (some encryption keys were removed and some were kept).'
} elseif ($script:KeyringKeptCount -gt 0) {
    Write-Info 'uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed (encryption key kept).'
} elseif ($script:KeyringRemovedCount -gt 0) {
    Write-Info 'uninstall complete. Your Zotero library was untouched; Platonic Search local data, downloaded models, and encryption key were removed.'
} else {
    Write-Info 'uninstall complete. Your Zotero library was untouched; Platonic Search local data and downloaded models were removed (no encryption key was present).'
}
