# One-command uninstaller for Platonic Search on Windows x64.
# Removes the Platonic CLI (`platonic`) binary, its user PATH entry, and/or the Platonic Search
# Zotero plugin while preserving your Zotero library and plato.db data.
#
# Usage:
#   irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/uninstall.ps1 | iex
#   .\uninstall.ps1 [-CliOnly | -PluginOnly] [-ProfileName <name-or-dir>]
#                   [-BinDir <dir>] [-DryRun]

[CmdletBinding()]
param(
    [switch]$CliOnly,
    [switch]$PluginOnly,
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

function Remove-DirFromUserPath {
    param([Parameter(Mandatory = $true)][string]$TargetDir)

    $normalizedTarget = $TargetDir.Trim().TrimEnd('\', '/')
    $testPathFile = $env:PLATO_TEST_USER_PATH_FILE

    if ($testPathFile) {
        if (-not (Test-Path -LiteralPath $testPathFile -PathType Leaf)) { return }
        $existing = [System.IO.File]::ReadAllText($testPathFile).Trim()
    } elseif ($env:PLATO_SKIP_USER_PATH -eq '1') {
        return
    } else {
        $existing = [System.Environment]::GetEnvironmentVariable('Path', 'User')
        if ($null -eq $existing) { $existing = '' }
    }

    $kept = New-Object System.Collections.ArrayList
    $removed = $false
    foreach ($part in ($existing -split ';')) {
        $trimmed = $part.Trim()
        if (-not $trimmed) { continue }
        if ($trimmed.TrimEnd('\', '/').Equals($normalizedTarget, [System.StringComparison]::OrdinalIgnoreCase)) {
            $removed = $true
            continue
        }
        [void]$kept.Add($trimmed)
    }

    if ($removed) {
        $updated = ($kept.ToArray() -join ';')
        if ($testPathFile) {
            [System.IO.File]::WriteAllText($testPathFile, $updated)
            Write-Info "removed $TargetDir from test user PATH"
        } else {
            [System.Environment]::SetEnvironmentVariable('Path', $updated, 'User')
            Send-EnvironmentChangeBroadcast
            Write-Info "removed $TargetDir from user PATH (HKCU\Environment)"
        }
    }
}

if ($CliOnly -and $PluginOnly) {
    throw "$($script:Prog): -CliOnly and -PluginOnly cannot be used together"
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

if (-not $CliOnly) {
    $profileDir = Resolve-ZoteroProfileOptional -Requested $ProfileName
    if (-not $profileDir) {
        if ($ProfileName) {
            throw "$($script:Prog): Zotero profile '$ProfileName' not found"
        }
        Write-Info 'no Zotero profile found; skipping plugin removal'
    } else {
        $extDir = Join-Path $profileDir 'extensions'
        $xpiTarget = Join-Path $extDir "$($script:AddonId).xpi"
        $dirTarget = Join-Path $extDir $script:AddonId

        if ($DryRun) {
            if (Test-Path -LiteralPath $xpiTarget) {
                Write-Info "dry run: would remove $xpiTarget"
            } elseif (Test-Path -LiteralPath $dirTarget) {
                Write-Info "dry run: would remove $dirTarget"
            } else {
                Write-Info "dry run: Platonic Search plugin is not installed in $extDir"
            }
        } else {
            $delegated = $false
            if (Test-PlatoSubcommand -PlatoExe $platoExe -Group 'plugin' -Verb 'uninstall') {
                $delegateArgs = @('plugin', 'uninstall')
                if ($ProfileName) {
                    $delegateArgs += @('--profile', $ProfileName)
                }
                & $platoExe @delegateArgs
                if ($LASTEXITCODE -eq 0) {
                    Write-Info "removed Platonic Search plugin via 'platonic.exe plugin uninstall'"
                    $delegated = $true
                    if (Test-ZoteroRunning -ProfileDir $profileDir) {
                        Write-UninstallerWarning 'Zotero appears to be running. Please restart Zotero to finish unloading Platonic Search.'
                    }
                }
            }

            if (-not $delegated) {
                $removedPlugin = $false
                if (Test-Path -LiteralPath $xpiTarget) {
                    Remove-Item -LiteralPath $xpiTarget -Force
                    Write-Info "removed $xpiTarget"
                    $removedPlugin = $true
                }
                if (Test-Path -LiteralPath $dirTarget -PathType Container) {
                    Remove-Item -LiteralPath $dirTarget -Recurse -Force
                    Write-Info "removed $dirTarget"
                    $removedPlugin = $true
                }
                if ($removedPlugin) {
                    if (Test-ZoteroRunning -ProfileDir $profileDir) {
                        Write-UninstallerWarning 'Zotero appears to be running. Please restart Zotero to finish unloading Platonic Search.'
                    } else {
                        $cachePath = Join-Path $profileDir 'addonStartup.json.lz4'
                        if (Test-Path -LiteralPath $cachePath -PathType Leaf) {
                            Remove-Item -LiteralPath $cachePath -Force
                            Write-Info 'cleared cached addonStartup.json.lz4 so Zotero rescans extensions\ on next startup'
                        }
                    }
                } else {
                    Write-Info "Platonic Search plugin is not installed in $extDir"
                }
            }
        }
    }
}

if (-not $PluginOnly) {
    if ($DryRun) {
        if (Test-Path -LiteralPath $platoExe) {
            Write-Info "dry run: would remove $platoExe and clean user PATH entry for $BinDir"
        } else {
            Write-Info "dry run: Platonic CLI not found at $platoExe"
        }
    } else {
        if (Test-PlatoSubcommand -PlatoExe $platoExe -Group 'self' -Verb 'uninstall-path') {
            & $platoExe 'self' 'uninstall-path' '--bin-dir' $BinDir 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Info "cleaned user PATH via 'platonic.exe self uninstall-path'"
            }
        }

        Remove-DirFromUserPath -TargetDir $BinDir

        if (Test-Path -LiteralPath $platoExe) {
            Remove-Item -LiteralPath $platoExe -Force
            Write-Info "removed $platoExe"
        } else {
            Write-Info "Platonic CLI not found at $platoExe"
        }

        $managedMarker = Join-Path $BinDir '.plato-managed.json'
        if (Test-Path -LiteralPath $managedMarker) {
            Remove-Item -LiteralPath $managedMarker -Force
            Write-Info "removed $managedMarker"
        }

        if (Test-Path -LiteralPath $BinDir -PathType Container) {
            $remaining = @(Get-ChildItem -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue)
            if ($remaining.Count -eq 0) {
                Remove-Item -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue
                $parentDir = Split-Path -Parent $BinDir
                if ($parentDir -and [System.IO.Path]::GetFileName($parentDir).Equals('Platonic-Search', [System.StringComparison]::OrdinalIgnoreCase)) {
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
    Write-Info 'dry run complete; no files were deleted. Your Zotero library and plato.db data remain untouched.'
} else {
    Write-Info 'uninstall complete. Your Zotero library and plato.db data were preserved.'
}
