<#
.SYNOPSIS
Install Platonic Search (the Platonic CLI `platonic` and the Platonic Search Zotero plugin) on Windows x64.

.DESCRIPTION
Downloads or reads from a local offline bundle, verifies every artifact against SHA256SUMS
before extracting or writing any file, installs `platonic.exe` and the Zotero plugin (.xpi),
and in offline mode stages verified ONNX model files and locks `user.js` against outbound
model downloads unless -AllowEncoderDownload is specified.

.PARAMETER Version
Install a specific release version (default: latest).

.PARAMETER CliOnly
Install only the Platonic CLI (`platonic.exe`) binary.

.PARAMETER PluginOnly
Install only the Platonic Search Zotero plugin (.xpi).

.PARAMETER ProfileName
Target Zotero profile name or directory path.

.PARAMETER BinDir
Directory for the `platonic.exe` binary (default: %LOCALAPPDATA%\Platonic-Search\bin).

.PARAMETER DryRun
Show planned actions without modifying any files.

.PARAMETER BaseUrl
Override release download base URL (https://, http://, or file://).

.PARAMETER Proxy
Route HTTPS/HTTP requests through a corporate proxy URL (http:// or https://).

.PARAMETER ProxyUseDefaultCredentials
Authenticate to the proxy specified by -Proxy with the current Windows user credentials (requires -Proxy).

.PARAMETER Offline
Force offline installation from a local verified bundle (zero network calls).

.PARAMETER OfflineDir
Install offline from a specific local bundle directory (zero network calls).

.PARAMETER AllowEncoderDownload
In offline mode, do not lock encoder downloads off in user.js.

.PARAMETER DownloadOffline
Download and verify a self-contained offline bundle into the specified directory.

.PARAMETER OfflineXpi
Fetch self-contained plato-offline.xpi instead of plato.xpi and external encoder weights.

.PARAMETER IncludeReranker
Include the optional reranker in -DownloadOffline.

.PARAMETER AllPlatforms
Include Linux, macOS, and Windows CLI archives in -DownloadOffline.

.PARAMETER Help
Show this help message and exit.

.EXAMPLE
irm https://raw.githubusercontent.com/Platoverse/Platonic-Search/main/install.ps1 | iex

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\install.ps1 -DownloadOffline .\platonic-search-offline -IncludeReranker -AllPlatforms

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\install.ps1 -OfflineDir .\platonic-search-offline
# Under a RemoteSigned GPO, run `Unblock-File .\install.ps1` first.
#>

[CmdletBinding()]
param(
    [string]$Version = '',
    [switch]$CliOnly,
    [switch]$PluginOnly,
    [string]$ProfileName = '',
    [string]$BinDir = '',
    [switch]$DryRun,
    [string]$BaseUrl = '',
    [string]$Proxy = '',
    [switch]$ProxyUseDefaultCredentials,
    [switch]$Offline,
    [string]$OfflineDir = '',
    [switch]$AllowEncoderDownload,
    [string]$DownloadOffline = '',
    [switch]$OfflineXpi,
    [switch]$IncludeReranker,
    [switch]$AllPlatforms,
    [switch]$Help
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Prog = 'plato-install'
$script:ReleaseRepo = 'Platoverse/Platonic-Search'
$script:Triple = 'x86_64-pc-windows-msvc'
if ($env:PLATO_API_BASE) {
    $apiBase = $env:PLATO_API_BASE.TrimEnd('/', '\')
    if ($apiBase.EndsWith('/releases/latest', [System.StringComparison]::OrdinalIgnoreCase)) {
        $script:GitHubApiLatest = $apiBase
    } else {
        $script:GitHubApiLatest = "$apiBase/repos/$($script:ReleaseRepo)/releases/latest"
    }
} else {
    $script:GitHubApiLatest = "https://api.github.com/repos/$($script:ReleaseRepo)/releases/latest"
}
$script:GitHubReleasesBase = if ($env:PLATO_RELEASE_BASE) {
    $env:PLATO_RELEASE_BASE.TrimEnd('/', '\')
} else {
    "https://github.com/$($script:ReleaseRepo)/releases"
}
$script:RawScriptsHost = "https://raw.githubusercontent.com/$($script:ReleaseRepo)"

# The semantic encoder's weights are two files of one conversion, hosted by the project at a pinned revision: the
# text weights and the page-image weights. The optional reranker's are one file.
$script:EncoderFileName = 'text_backbone.onnx_data'
$script:DefaultEncoderBytes = [int64]698957824
$script:DefaultEncoderSha256 = '8af83fc048ae8c31bd2eb93ecc74d2eeb4f19208c185279be7d48589fced8a8e'
$script:DefaultEncoderUrl = 'https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/text_backbone.onnx_data'

$script:VisionFileName = 'vision_tower.onnx_data'
$script:DefaultVisionBytes = [int64]200258560
$script:DefaultVisionSha256 = '3df1d5248abd29d8e28c56e0ebb4f0dd17b9441d958730832a8082f52b46c614'
$script:DefaultVisionUrl = 'https://huggingface.co/Platoverse/pplx-embed-v2-context-0.6b-onnx-int8/resolve/b02d6feda38fbf67e99d653c830ab7edd831d8b1/vision_tower.onnx_data'

$script:RerankerFileName = 'model.onnx_data'
$script:DefaultRerankerBytes = [int64]280347648
$script:DefaultRerankerSha256 = 'ef606b281cf51d91dfbde8ea6fb98c29bb3ec40c919113c3c6d4a0075a125100'
$script:DefaultRerankerUrl = 'https://huggingface.co/Platoverse/granite-embedding-reranker-english-r2-onnx-fp16/resolve/fd6f57f6236f48581bc9a6b17180d5b3716bac02/model.onnx_data'

$script:OfflineMode = $false
$script:ProxyUrl = ''
$script:UseDefaultProxyCredentials = $false
$script:InvocationScriptPath = ''
if (Get-Variable -Name 'PSCommandPath' -ErrorAction SilentlyContinue) {
    $script:InvocationScriptPath = [string]$PSCommandPath
}
if (-not $script:InvocationScriptPath -and $null -ne $MyInvocation -and $null -ne $MyInvocation.MyCommand) {
    $cmdPathProp = $MyInvocation.MyCommand.PSObject.Properties['Path']
    if ($null -ne $cmdPathProp -and $cmdPathProp.Value) {
        $script:InvocationScriptPath = [string]$cmdPathProp.Value
    }
}
$script:InvocationScriptDir = ''
if ((Get-Variable -Name 'PSScriptRoot' -ErrorAction SilentlyContinue) -and $PSScriptRoot) {
    $script:InvocationScriptDir = [string]$PSScriptRoot
} elseif ($script:InvocationScriptPath -and (Test-Path -LiteralPath $script:InvocationScriptPath -PathType Leaf)) {
    $script:InvocationScriptDir = Split-Path -Parent $script:InvocationScriptPath
}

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

function Show-Usage {
    $lines = @(
        'Install Platonic Search (the Platonic CLI `platonic` and the Platonic Search Zotero plugin).'
        ''
        'Usage:'
        '  powershell -ExecutionPolicy Bypass -File .\install.ps1 [OPTIONS]'
        '  (Under a RemoteSigned GPO, run `Unblock-File .\install.ps1` first.)'
        ''
        'Options:'
        '  -Version <X.Y.Z>         Install a specific release version (default: latest)'
        '  -CliOnly                 Install only the Platonic CLI (`platonic.exe`) binary'
        '  -PluginOnly              Install only the Platonic Search Zotero plugin (.xpi)'
        '  -ProfileName <name>      Target Zotero profile name or directory path'
        '  -BinDir <dir>            Directory for `platonic.exe` (default: %LOCALAPPDATA%\Platonic-Search\bin)'
        '  -DryRun                  Show planned actions without modifying any files'
        '  -BaseUrl <url>           Override release download base URL (https://, http://, or file://)'
        '  -Proxy <url>             Route HTTPS/HTTP requests through a corporate proxy URL (http:// or https://)'
        '  -ProxyUseDefaultCredentials  Use current Windows user credentials with -Proxy (requires -Proxy)'
        '  -Offline                 Force offline installation from a local verified bundle (zero network calls)'
        '  -OfflineDir <dir>        Install offline from a specific local bundle directory (zero network calls)'
        '  -AllowEncoderDownload    In offline mode, do not lock encoder downloads off in user.js'
        '  -DownloadOffline <dir>   Download and verify a self-contained offline bundle into <dir>'
        '  -OfflineXpi              Fetch self-contained plato-offline.xpi instead of plato.xpi and external encoder weights'
        '  -IncludeReranker         Include the optional reranker in -DownloadOffline'
        '  -AllPlatforms            Include Linux, macOS, and Windows CLI archives in -DownloadOffline'
        '  -Help                    Show this help message and exit'
    )
    Write-Output ($lines -join [System.Environment]::NewLine)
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

function Get-WebRequestProxyParams {
    $proxyParams = @{}
    if ($script:ProxyUrl) {
        $proxyParams['Proxy'] = $script:ProxyUrl
        if ($script:UseDefaultProxyCredentials) {
            $proxyParams['ProxyUseDefaultCredentials'] = $true
        }
    }
    return $proxyParams
}

function Invoke-DownloadFile {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination,
        [bool]$AllowLocal = $false
    )

    if ($script:OfflineMode) {
        throw "$($script:Prog): internal error: network fetch attempted in offline mode ($Url)"
    }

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
        $proxyParams = Get-WebRequestProxyParams
        Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing @proxyParams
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

function Resolve-TagFromReleaseUrl {
    param([string]$RawUrl)
    if ($RawUrl -and ($RawUrl -match '/releases/tag/([^/?#]+)')) {
        return [System.Uri]::UnescapeDataString($Matches[1])
    }
    return ''
}

function Resolve-LatestTagFromRedirect {
    param(
        [Parameter(Mandatory = $true)][string]$LatestUrl,
        [bool]$AllowLocal = $false
    )
    $requireHttps = $LatestUrl.StartsWith('https://', [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $requireHttps) {
        if (-not ($AllowLocal -and $LatestUrl.StartsWith('http://', [System.StringComparison]::OrdinalIgnoreCase))) {
            return ''
        }
    }

    $currentUrl = $LatestUrl
    $method = 'HEAD'
    for ($hop = 0; $hop -lt 5; $hop++) {
        $req = $null
        $resp = $null
        try {
            $req = [System.Net.HttpWebRequest]::Create($currentUrl)
            $req.Method = $method
            $req.AllowAutoRedirect = $false
            $req.UserAgent = 'Platonic-Search-Installer'
            $req.Timeout = 15000
            if ($script:ProxyUrl) {
                $webProxy = New-Object System.Net.WebProxy($script:ProxyUrl)
                if ($script:UseDefaultProxyCredentials) {
                    $webProxy.UseDefaultCredentials = $true
                }
                $req.Proxy = $webProxy
            } elseif ($script:UseDefaultProxyCredentials -and $null -ne $req.Proxy) {
                $req.Proxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials
            }
            try {
                $resp = $req.GetResponse()
            } catch [System.Net.WebException] {
                $resp = $_.Exception.Response
            }
            if ($null -eq $resp) {
                return ''
            }
            $statusCode = [int]$resp.StatusCode
            if ($statusCode -eq 405 -and $method -eq 'HEAD') {
                $method = 'GET'
                continue
            }
            if ($statusCode -ge 300 -and $statusCode -lt 400) {
                $loc = [string]$resp.Headers['Location']
                if (-not $loc) {
                    return ''
                }
                $tag = Resolve-TagFromReleaseUrl -RawUrl $loc
                if ($tag) {
                    return $tag
                }
                $nextUri = New-Object System.Uri((New-Object System.Uri($currentUrl)), $loc)
                if ($requireHttps -and -not $nextUri.Scheme.Equals('https', [System.StringComparison]::OrdinalIgnoreCase)) {
                    return ''
                }
                $currentUrl = $nextUri.AbsoluteUri
                continue
            }
            if ($statusCode -ge 200 -and $statusCode -lt 300 -and $null -ne $resp.ResponseUri) {
                return (Resolve-TagFromReleaseUrl -RawUrl $resp.ResponseUri.AbsoluteUri)
            }
            return ''
        } catch {
            return ''
        } finally {
            if ($null -ne $resp) {
                $resp.Dispose()
            }
        }
    }
    return ''
}

function Resolve-LatestVersionFromGitHub {
    param([string]$TempDir)

    if ($script:OfflineMode) {
        throw "$($script:Prog): internal error: GitHub release lookup attempted in offline mode"
    }

    $releaseAllowLocal = [bool]$env:PLATO_RELEASE_BASE
    $apiAllowLocal = [bool]$env:PLATO_API_BASE

    # 1. Rate-limit-free HTTP redirect on releases/latest (reads Location: /releases/tag/vX.Y.Z
    #    without consuming api.github.com's 60 req/hr shared-NAT quota).
    $redirectTag = Resolve-LatestTagFromRedirect -LatestUrl "$($script:GitHubReleasesBase)/latest" -AllowLocal $releaseAllowLocal
    if ($redirectTag) {
        return Resolve-NormalizedVersion -Raw $redirectTag
    }

    # 2. Fall back to GitHub Releases API only if the redirect check fails.
    $apiUrl = $script:GitHubApiLatest
    $canQueryApi = $apiUrl.StartsWith('https://', [System.StringComparison]::OrdinalIgnoreCase) -or
        ($apiAllowLocal -and $apiUrl.StartsWith('http://', [System.StringComparison]::OrdinalIgnoreCase))
    if ($canQueryApi) {
        $prevProgress = $ProgressPreference
        $ProgressPreference = 'SilentlyContinue'
        try {
            try {
                $headers = @{ 'Accept' = 'application/vnd.github+json'; 'User-Agent' = 'Platonic-Search-Installer' }
                $proxyParams = Get-WebRequestProxyParams
                $resp = Invoke-WebRequest -Uri $apiUrl -Headers $headers -UseBasicParsing @proxyParams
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
    }

    # 3. Final rate-limit-free fallback: infer version from latest/download/SHA256SUMS.
    $latestSums = Join-Path $TempDir 'latest-SHA256SUMS'
    Invoke-DownloadFile -Url "$($script:GitHubReleasesBase)/latest/download/SHA256SUMS" -Destination $latestSums -AllowLocal $releaseAllowLocal
    $inferred = Find-VersionFromSums -SumsPath $latestSums -Triple $script:Triple
    if (-not $inferred) {
        $inferred = Find-AnyVersionFromSums -SumsPath $latestSums
    }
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

function Test-HasSha256Entry {
    param(
        [Parameter(Mandatory = $true)][string]$SumsPath,
        [Parameter(Mandatory = $true)][string]$FileName
    )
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
            return $true
        }
    }
    return $false
}

function Find-AnyVersionFromSums {
    param([Parameter(Mandatory = $true)][string]$SumsPath)
    $prefix = 'platonic-cli-v'
    $suffixes = @(
        '-x86_64-pc-windows-msvc.zip',
        '-x86_64-unknown-linux-gnu.tar.gz',
        '-aarch64-apple-darwin.tar.gz'
    )
    foreach ($rawLine in [System.IO.File]::ReadAllLines($SumsPath)) {
        $line = $rawLine.TrimEnd("`r")
        if ($line.Length -lt 67) { continue }
        $hashPart = $line.Substring(0, 64)
        $sep = $line.Substring(64, 2)
        if ($hashPart -notmatch '^[0-9a-fA-F]{64}$') { continue }
        if ($sep -ne '  ' -and $sep -ne ' *') { continue }
        $name = $line.Substring(66)
        if ($name.StartsWith('./')) { $name = $name.Substring(2) }
        if (-not $name.StartsWith($prefix, [System.StringComparison]::Ordinal)) { continue }
        foreach ($suffix in $suffixes) {
            if ($name.EndsWith($suffix, [System.StringComparison]::Ordinal) -and
                $name.Length -gt ($prefix.Length + $suffix.Length)) {
                return $name.Substring($prefix.Length, $name.Length - $prefix.Length - $suffix.Length)
            }
        }
    }
    return ''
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

function Resolve-PinnedModelSpecs {
    $encSha = $script:DefaultEncoderSha256
    $encBytes = $script:DefaultEncoderBytes
    if ($env:PLATO_TEST_ENCODER_SHA256) {
        $rawEnc = $env:PLATO_TEST_ENCODER_SHA256.Trim()
        if ($rawEnc -notmatch '^[0-9a-fA-F]{64}$') {
            throw "$($script:Prog): invalid PLATO_TEST_ENCODER_SHA256 (expected 64 hex characters)"
        }
        $encSha = $rawEnc.ToLowerInvariant()
        $encBytes = [int64]0
    }

    $visSha = $script:DefaultVisionSha256
    $visBytes = $script:DefaultVisionBytes
    if ($env:PLATO_TEST_VISION_SHA256) {
        $rawVis = $env:PLATO_TEST_VISION_SHA256.Trim()
        if ($rawVis -notmatch '^[0-9a-fA-F]{64}$') {
            throw "$($script:Prog): invalid PLATO_TEST_VISION_SHA256 (expected 64 hex characters)"
        }
        $visSha = $rawVis.ToLowerInvariant()
        $visBytes = [int64]0
    }

    $rrSha = $script:DefaultRerankerSha256
    $rrBytes = $script:DefaultRerankerBytes
    if ($env:PLATO_TEST_RERANKER_SHA256) {
        $rawRr = $env:PLATO_TEST_RERANKER_SHA256.Trim()
        if ($rawRr -notmatch '^[0-9a-fA-F]{64}$') {
            throw "$($script:Prog): invalid PLATO_TEST_RERANKER_SHA256 (expected 64 hex characters)"
        }
        $rrSha = $rawRr.ToLowerInvariant()
        $rrBytes = [int64]0
    }

    return @{
        EncoderSha256  = $encSha
        EncoderBytes   = $encBytes
        VisionSha256   = $visSha
        VisionBytes    = $visBytes
        RerankerSha256 = $rrSha
        RerankerBytes  = $rrBytes
    }
}

function Get-InstallerScriptDir {
    if ($script:InvocationScriptDir -and (Test-Path -LiteralPath $script:InvocationScriptDir -PathType Container)) {
        return $script:InvocationScriptDir
    }
    return ''
}

function Test-HasMatchingCliArchive {
    param(
        [Parameter(Mandatory = $true)][string]$Dir,
        [Parameter(Mandatory = $true)][string]$Triple
    )
    $pattern = "platonic-cli-*-$Triple.zip"
    $cliFiles = @(Get-ChildItem -LiteralPath $Dir -Filter $pattern -File -ErrorAction SilentlyContinue)
    foreach ($item in $cliFiles) {
        if (-not (Test-IsReparsePoint -Path $item.FullName)) {
            return $true
        }
    }
    return $false
}

function Test-OfflineBundleDir {
    param([string]$Dir)
    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir -PathType Container)) {
        return $false
    }
    $sumsFile = Join-Path $Dir 'SHA256SUMS'
    if (-not (Test-Path -LiteralPath $sumsFile -PathType Leaf) -or (Test-IsReparsePoint -Path $sumsFile)) {
        return $false
    }
    if ((Get-Item -LiteralPath $sumsFile).Length -le 0) {
        return $false
    }
    $offlineXpiFile = Join-Path $Dir 'plato-offline.xpi'
    if ((Test-Path -LiteralPath $offlineXpiFile -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $offlineXpiFile))) {
        return $true
    }
    $xpiFile = Join-Path $Dir 'plato.xpi'
    if ((Test-Path -LiteralPath $xpiFile -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $xpiFile))) {
        return $true
    }
    if (Test-HasMatchingCliArchive -Dir $Dir -Triple $script:Triple) {
        return $true
    }
    return $false
}

function Find-LocalOfflineDir {
    param([switch]$AllowPwd)
    $scriptDir = Get-InstallerScriptDir
    $candidates = New-Object System.Collections.ArrayList
    if ($scriptDir) {
        [void]$candidates.Add($scriptDir)
        [void]$candidates.Add((Join-Path $scriptDir 'offline'))
    }
    if ($AllowPwd) {
        $pwdDir = (Get-Location).Path
        if ($pwdDir) {
            [void]$candidates.Add($pwdDir)
            [void]$candidates.Add((Join-Path $pwdDir 'offline'))
        }
    }

    foreach ($cand in $candidates) {
        if (Test-OfflineBundleDir -Dir $cand) {
            return (Resolve-Path -LiteralPath $cand).Path
        }
    }
    return ''
}

function Copy-OfflineBundleFile {
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][string]$Label
    )
    if (Test-IsReparsePoint -Path $SourcePath) {
        throw "$($script:Prog): refusing symlink or reparse point in offline bundle for ${Label}: $SourcePath"
    }
    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        throw "$($script:Prog): required file '$Label' not found in offline bundle: $SourcePath"
    }
    Copy-Item -LiteralPath $SourcePath -Destination $Destination -Force
}

function Find-OfflineModelFile {
    param(
        [Parameter(Mandatory = $true)][string]$BundleDir,
        [Parameter(Mandatory = $true)][string]$FileName,
        [Parameter(Mandatory = $true)][string]$ExpectedSha256
    )

    $direct = Join-Path $BundleDir $FileName
    if (Test-IsReparsePoint -Path $direct) {
        throw "$($script:Prog): refusing symlink or reparse point in offline bundle for ${FileName}: $direct"
    }
    if (Test-Path -LiteralPath $direct) {
        if (-not (Test-Path -LiteralPath $direct -PathType Leaf)) {
            throw "$($script:Prog): expected regular file for $FileName in offline bundle: $direct"
        }
        return $direct
    }

    $encRoot = Join-Path $BundleDir 'encoders'
    if (Test-IsReparsePoint -Path $encRoot) {
        throw "$($script:Prog): refusing symlink or reparse point in offline bundle: $encRoot"
    }
    $encDir = Join-Path $encRoot $ExpectedSha256
    if (Test-IsReparsePoint -Path $encDir) {
        throw "$($script:Prog): refusing symlink or reparse point in offline bundle: $encDir"
    }
    $nested = Join-Path $encDir $FileName
    if (Test-IsReparsePoint -Path $nested) {
        throw "$($script:Prog): refusing symlink or reparse point in offline bundle for ${FileName}: $nested"
    }
    if (Test-Path -LiteralPath $nested) {
        if (-not (Test-Path -LiteralPath $nested -PathType Leaf)) {
            throw "$($script:Prog): expected regular file for $FileName in offline bundle: $nested"
        }
        return $nested
    }

    return ''
}

function Assert-VerifiedPinnedModel {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$FileName,
        [Parameter(Mandatory = $true)][string]$ExpectedSha256,
        [int64]$ExpectedBytes = 0
    )

    if (Test-IsReparsePoint -Path $FilePath) {
        throw "$($script:Prog): refusing symlink or reparse point for model file ${FileName}: $FilePath"
    }
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        throw "$($script:Prog): model file $FileName not found: $FilePath"
    }
    $actualBytes = (Get-Item -LiteralPath $FilePath).Length
    if ($actualBytes -le 0) {
        throw "$($script:Prog): model file $FileName is empty: $FilePath"
    }
    if ($ExpectedBytes -gt 0 -and $actualBytes -ne $ExpectedBytes) {
        throw "$($script:Prog): size verification failed for $FileName (expected $ExpectedBytes bytes, actual $actualBytes bytes); refusing to install unverified model file"
    }
    $actualSha = Get-FileSha256Hex -Path $FilePath
    if (-not $actualSha -or $actualSha -ne $ExpectedSha256) {
        throw "$($script:Prog): SHA-256 verification failed for $FileName (expected $ExpectedSha256, actual $actualSha); refusing to install unverified model file"
    }
    Write-Info "verified SHA-256 for $FileName"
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

function Assert-NoReparseTargetChain {
    param(
        [Parameter(Mandatory = $true)][string]$DataDir,
        [Parameter(Mandatory = $true)][string]$Sha256,
        [Parameter(Mandatory = $true)][string]$FileName
    )
    $p1 = Join-Path $DataDir 'plato'
    $p2 = Join-Path $p1 'encoders'
    $p3 = Join-Path $p2 $Sha256
    $p4 = Join-Path $p3 $FileName
    foreach ($p in @($p1, $p2, $p3, $p4)) {
        if (Test-IsReparsePoint -Path $p) {
            throw "$($script:Prog): refusing to write model through symlink or reparse point: $p"
        }
    }
    foreach ($p in @($p1, $p2, $p3)) {
        if ((Test-Path -LiteralPath $p) -and (-not (Test-Path -LiteralPath $p -PathType Container))) {
            throw "$($script:Prog): expected directory in model staging path, found non-directory: $p"
        }
    }
    if ((Test-Path -LiteralPath $p4) -and (-not (Test-Path -LiteralPath $p4 -PathType Leaf))) {
        throw "$($script:Prog): expected regular file at model destination, found non-regular entry: $p4"
    }
}

function Install-StagedModel {
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$DataDir,
        [Parameter(Mandatory = $true)][string]$Sha256,
        [Parameter(Mandatory = $true)][string]$FileName
    )
    Assert-NoReparseTargetChain -DataDir $DataDir -Sha256 $Sha256 -FileName $FileName
    if ((Test-IsReparsePoint -Path $SourcePath) -or (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf))) {
        throw "$($script:Prog): refusing invalid model source: $SourcePath"
    }

    $targetDir = Join-Path (Join-Path (Join-Path $DataDir 'plato') 'encoders') $Sha256
    $targetFile = Join-Path $targetDir $FileName

    if ((Test-Path -LiteralPath $targetFile -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $targetFile))) {
        $existingSha = Get-FileSha256Hex -Path $targetFile
        if ($existingSha -eq $Sha256) {
            Write-Info "verified existing pre-staged $FileName at $targetFile"
            return
        }
    }

    if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) {
        New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
    }
    $stagePath = Join-Path $targetDir (".$FileName.tmp." + [System.Guid]::NewGuid().ToString('N'))
    try {
        Copy-Item -LiteralPath $SourcePath -Destination $stagePath -Force
        $stagedSha = Get-FileSha256Hex -Path $stagePath
        if (-not $stagedSha -or $stagedSha -ne $Sha256) {
            throw "$($script:Prog): SHA-256 verification failed after copying $FileName into $targetDir; refusing to finalize"
        }
        Move-Item -LiteralPath $stagePath -Destination $targetFile -Force
    } catch {
        if (Test-Path -LiteralPath $stagePath) {
            Remove-Item -LiteralPath $stagePath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    Write-Info "staged verified $FileName to $targetFile"
}

function Set-OfflineUserJs {
    param([Parameter(Mandatory = $true)][string]$ProfileDir)

    $userJsPath = Join-Path $ProfileDir 'user.js'
    $commentLine = '// Platonic Search offline install: block outbound model downloads.'
    $prefLine = 'user_pref("extensions.plato.egress.encoderFetch", "denied");'
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    if (Test-IsReparsePoint -Path $userJsPath) {
        throw "$($script:Prog): refusing to modify symlink or reparse point at $userJsPath"
    }
    if ((Test-Path -LiteralPath $userJsPath) -and (-not (Test-Path -LiteralPath $userJsPath -PathType Leaf))) {
        throw "$($script:Prog): refusing to modify non-regular file at $userJsPath"
    }

    $stagePath = Join-Path $ProfileDir ('.user.js.tmp.' + [System.Guid]::NewGuid().ToString('N'))
    $matchRegex = '^\s*user_pref\s*\(\s*["'']extensions\.plato\.egress\.encoderFetch["'']\s*,'
    $deniedRegex = '^\s*user_pref\s*\(\s*"extensions\.plato\.egress\.encoderFetch"\s*,\s*"denied"\s*\)\s*;\s*$'

    if (-not (Test-Path -LiteralPath $userJsPath -PathType Leaf)) {
        $content = "$commentLine`r`n$prefLine`r`n"
        try {
            [System.IO.File]::WriteAllText($stagePath, $content, $utf8NoBom)
            Move-Item -LiteralPath $stagePath -Destination $userJsPath -Force
        } catch {
            if (Test-Path -LiteralPath $stagePath) {
                Remove-Item -LiteralPath $stagePath -Force -ErrorAction SilentlyContinue
            }
            throw
        }
        Write-Info "locked offline egress policy in $userJsPath"
        return
    }

    $rawText = [System.IO.File]::ReadAllText($userJsPath, [System.Text.Encoding]::UTF8)
    $eol = if ($rawText.Contains("`r`n")) { "`r`n" } elseif ($rawText.Contains("`n")) { "`n" } else { "`r`n" }
    $existingLines = [System.IO.File]::ReadAllLines($userJsPath, [System.Text.Encoding]::UTF8)
    $matchCount = 0
    $deniedCount = 0
    foreach ($line in $existingLines) {
        if ($line -match $matchRegex) {
            $matchCount++
            if ($line -match $deniedRegex) {
                $deniedCount++
            }
        }
    }

    if ($matchCount -eq 1 -and $deniedCount -eq 1) {
        Write-Info "offline egress policy already set in $userJsPath"
        return
    }

    $outLines = New-Object System.Collections.ArrayList
    if ($matchCount -gt 0) {
        $emitted = $false
        foreach ($line in $existingLines) {
            if ($line -match $matchRegex) {
                if (-not $emitted) {
                    [void]$outLines.Add($prefLine)
                    $emitted = $true
                }
            } else {
                [void]$outLines.Add($line)
            }
        }
    } else {
        foreach ($line in $existingLines) {
            [void]$outLines.Add($line)
        }
        [void]$outLines.Add($commentLine)
        [void]$outLines.Add($prefLine)
    }

    $updatedContent = ($outLines.ToArray() -join $eol) + $eol
    try {
        [System.IO.File]::WriteAllText($stagePath, $updatedContent, $utf8NoBom)
        Move-Item -LiteralPath $stagePath -Destination $userJsPath -Force
    } catch {
        if (Test-Path -LiteralPath $stagePath) {
            Remove-Item -LiteralPath $stagePath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    Write-Info "locked offline egress policy in $userJsPath"
}

function Copy-FileAtomic {
    param(
        [Parameter(Mandatory = $true)][string]$SourcePath,
        [Parameter(Mandatory = $true)][string]$DestDir,
        [Parameter(Mandatory = $true)][string]$FileName
    )
    $target = Join-Path $DestDir $FileName
    if (Test-IsReparsePoint -Path $target) {
        throw "$($script:Prog): refusing to overwrite symlink or reparse point at $target"
    }
    $stage = Join-Path $DestDir (".$FileName.tmp." + [System.Guid]::NewGuid().ToString('N'))
    try {
        Copy-Item -LiteralPath $SourcePath -Destination $stage -Force
        Move-Item -LiteralPath $stage -Destination $target -Force
    } catch {
        if (Test-Path -LiteralPath $stage) {
            Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Invoke-TryDownloadOptionalFile {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Destination,
        [bool]$AllowLocal = $false
    )
    if ($script:OfflineMode) {
        throw "$($script:Prog): internal error: network fetch attempted in offline mode ($Url)"
    }
    try {
        Invoke-DownloadFile -Url $Url -Destination $Destination -AllowLocal $AllowLocal
        if ((Test-Path -LiteralPath $Destination -PathType Leaf) -and (Get-Item -LiteralPath $Destination).Length -gt 0) {
            return $true
        }
    } catch {
        if (Test-Path -LiteralPath $Destination) {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        }
    }
    return $false
}

function Invoke-DownloadAndVerifyModel {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$DestDir,
        [Parameter(Mandatory = $true)][string]$FileName,
        [Parameter(Mandatory = $true)][string]$ExpectedSha256,
        [int64]$ExpectedBytes = 0,
        [bool]$AllowLocal = $false
    )
    $target = Join-Path $DestDir $FileName
    if (Test-IsReparsePoint -Path $target) {
        throw "$($script:Prog): refusing to overwrite symlink or reparse point at $target"
    }
    if ((Test-Path -LiteralPath $target -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $target))) {
        $existingLen = (Get-Item -LiteralPath $target).Length
        if ($ExpectedBytes -le 0 -or $existingLen -eq $ExpectedBytes) {
            $existingSha = Get-FileSha256Hex -Path $target
            if ($existingSha -eq $ExpectedSha256) {
                Write-Info "verified existing $FileName in $DestDir"
                return
            }
        }
    }

    $stage = Join-Path $DestDir (".$FileName.tmp." + [System.Guid]::NewGuid().ToString('N'))
    Write-Info "downloading $FileName..."
    try {
        Invoke-DownloadFile -Url $Url -Destination $stage -AllowLocal $AllowLocal
        Assert-VerifiedPinnedModel -FilePath $stage -FileName $FileName -ExpectedSha256 $ExpectedSha256 -ExpectedBytes $ExpectedBytes
        Move-Item -LiteralPath $stage -Destination $target -Force
    } catch {
        if (Test-Path -LiteralPath $stage) {
            Remove-Item -LiteralPath $stage -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Invoke-DownloadOfflineBundle {
    param(
        [Parameter(Mandatory = $true)][string]$DestDir,
        [Parameter(Mandatory = $true)][string]$TempDir
    )

    if (Test-IsReparsePoint -Path $DestDir) {
        throw "$($script:Prog): refusing symlink or reparse point destination for -DownloadOffline: $DestDir"
    }
    if ((Test-Path -LiteralPath $DestDir) -and (-not (Test-Path -LiteralPath $DestDir -PathType Container))) {
        throw "$($script:Prog): -DownloadOffline target exists and is not a directory: $DestDir"
    }

    $modelSpecs = Resolve-PinnedModelSpecs
    $effectiveBase = if ($BaseUrl) { $BaseUrl } elseif ($env:PLATO_DOWNLOAD_BASE_URL) { $env:PLATO_DOWNLOAD_BASE_URL } else { '' }
    $allowLocal = $false
    $downloadBase = ''
    $sumsPath = Join-Path $TempDir 'SHA256SUMS'
    $resolvedVersion = ''

    if ($effectiveBase) {
        $allowLocal = $true
        $downloadBase = $effectiveBase.TrimEnd('/', '\')
        if ($Version) {
            $resolvedVersion = Resolve-NormalizedVersion -Raw $Version
        } else {
            Invoke-DownloadFile -Url "$downloadBase/SHA256SUMS" -Destination $sumsPath -AllowLocal $true
            $inferred = Find-VersionFromSums -SumsPath $sumsPath -Triple $script:Triple
            if (-not $inferred) {
                $inferred = Find-AnyVersionFromSums -SumsPath $sumsPath
            }
            if (-not $inferred) {
                throw "$($script:Prog): could not infer version from $downloadBase/SHA256SUMS; pass -Version <X.Y.Z>"
            }
            $resolvedVersion = Resolve-NormalizedVersion -Raw $inferred
        }
    } else {
        if ($Version) {
            $resolvedVersion = Resolve-NormalizedVersion -Raw $Version
        } else {
            $resolvedVersion = Resolve-LatestVersionFromGitHub -TempDir $TempDir
        }
        $downloadBase = "$($script:GitHubReleasesBase)/download/v$resolvedVersion"
        if ($env:PLATO_RELEASE_BASE) {
            $allowLocal = $true
        }
    }

    $cliArchives = New-Object System.Collections.ArrayList
    if (-not $PluginOnly) {
        if ($AllPlatforms) {
            [void]$cliArchives.Add("platonic-cli-v$resolvedVersion-x86_64-pc-windows-msvc.zip")
            [void]$cliArchives.Add("platonic-cli-v$resolvedVersion-x86_64-unknown-linux-gnu.tar.gz")
            [void]$cliArchives.Add("platonic-cli-v$resolvedVersion-aarch64-apple-darwin.tar.gz")
        } else {
            [void]$cliArchives.Add("platonic-cli-v$resolvedVersion-$($script:Triple).zip")
        }
    }

    $encoderUrl = $script:DefaultEncoderUrl
    $encoderAllowLocal = $false
    if ($env:PLATO_ENCODER_URL) {
        $encoderUrl = $env:PLATO_ENCODER_URL
        $encoderAllowLocal = $true
    }

    $visionUrl = $script:DefaultVisionUrl
    $visionAllowLocal = $false
    if ($env:PLATO_VISION_URL) {
        $visionUrl = $env:PLATO_VISION_URL
        $visionAllowLocal = $true
    }

    $rerankerUrl = $script:DefaultRerankerUrl
    $rerankerAllowLocal = $false
    if ($env:PLATO_RERANKER_URL) {
        $rerankerUrl = $env:PLATO_RERANKER_URL
        $rerankerAllowLocal = $true
    }

    if ($DryRun) {
        Write-Info "dry run: mode=download-offline version=v$resolvedVersion dest=$DestDir"
        Write-Info "dry run: release base=$downloadBase"
        Write-Info 'dry run: would download SHA256SUMS'
        foreach ($dryArch in $cliArchives) {
            Write-Info "dry run: would download and verify $dryArch"
        }
        if (-not $CliOnly) {
            if ($OfflineXpi) {
                Write-Info 'dry run: would download and verify plato-offline.xpi (self-contained; skips external encoder fetch)'
            } else {
                Write-Info 'dry run: would download and verify plato.xpi'
                Write-Info "dry run: would download and verify $($script:EncoderFileName) (sha256=$($modelSpecs.EncoderSha256))"
                Write-Info "dry run: would download and verify $($script:VisionFileName) (sha256=$($modelSpecs.VisionSha256))"
            }
            if ($IncludeReranker) {
                Write-Info "dry run: would download and verify $($script:RerankerFileName) (sha256=$($modelSpecs.RerankerSha256))"
            }
        }
        Write-Info 'dry run: would download and verify THIRD-PARTY-NOTICES.txt, SBOM.cdx.json, and INNER-BINARIES.sha256 against SHA256SUMS, and include install/uninstall scripts'
        Write-Info 'dry run complete; no files were modified'
        return
    }

    if (-not (Test-Path -LiteralPath $sumsPath -PathType Leaf)) {
        Invoke-DownloadFile -Url "$downloadBase/SHA256SUMS" -Destination $sumsPath -AllowLocal $allowLocal
    }
    if ((Get-Item -LiteralPath $sumsPath).Length -le 0) {
        throw "$($script:Prog): downloaded SHA256SUMS is empty"
    }

    $verifiedReleaseFiles = New-Object System.Collections.ArrayList
    foreach ($archName in $cliArchives) {
        $archTmp = Join-Path $TempDir $archName
        Write-Info "downloading $archName..."
        Invoke-DownloadFile -Url "$downloadBase/$archName" -Destination $archTmp -AllowLocal $allowLocal
        Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $archTmp -FileName $archName
        [void]$verifiedReleaseFiles.Add($archName)
    }

    if (-not $CliOnly) {
        $stageXpiName = if ($OfflineXpi) { 'plato-offline.xpi' } else { 'plato.xpi' }
        $xpiTmp = Join-Path $TempDir $stageXpiName
        Write-Info "downloading $stageXpiName..."
        Invoke-DownloadFile -Url "$downloadBase/$stageXpiName" -Destination $xpiTmp -AllowLocal $allowLocal
        Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $xpiTmp -FileName $stageXpiName
        [void]$verifiedReleaseFiles.Add($stageXpiName)
    }

    foreach ($optFile in @('THIRD-PARTY-NOTICES.txt', 'SBOM.cdx.json', 'INNER-BINARIES.sha256')) {
        $optTmp = Join-Path $TempDir $optFile
        if (Test-HasSha256Entry -SumsPath $sumsPath -FileName $optFile) {
            Write-Info "downloading $optFile..."
            Invoke-DownloadFile -Url "$downloadBase/$optFile" -Destination $optTmp -AllowLocal $allowLocal
            Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $optTmp -FileName $optFile
            [void]$verifiedReleaseFiles.Add($optFile)
        }
    }

    $scriptDir = Get-InstallerScriptDir
    $stagedScripts = New-Object System.Collections.ArrayList
    foreach ($scriptName in @('install.sh', 'install.ps1', 'uninstall.sh', 'uninstall.ps1')) {
        $scriptTmp = Join-Path $TempDir $scriptName
        if ($env:PLATO_SCRIPTS_BASE_URL) {
            $scriptsBase = $env:PLATO_SCRIPTS_BASE_URL.TrimEnd('/', '\')
            Invoke-DownloadFile -Url "$scriptsBase/$scriptName" -Destination $scriptTmp -AllowLocal $true
            [void]$stagedScripts.Add($scriptName)
        } elseif ($allowLocal) {
            if (Invoke-TryDownloadOptionalFile -Url "$downloadBase/$scriptName" -Destination $scriptTmp -AllowLocal $true) {
                [void]$stagedScripts.Add($scriptName)
            } elseif ($scriptDir) {
                $localSibling = Join-Path $scriptDir $scriptName
                if ((Test-Path -LiteralPath $localSibling -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $localSibling))) {
                    Copy-Item -LiteralPath $localSibling -Destination $scriptTmp -Force
                    [void]$stagedScripts.Add($scriptName)
                }
            }
        } else {
            Write-Info "downloading $scriptName..."
            Invoke-DownloadFile -Url "$($script:RawScriptsHost)/v$resolvedVersion/$scriptName" -Destination $scriptTmp -AllowLocal $false
            [void]$stagedScripts.Add($scriptName)
        }
    }

    if (-not (Test-Path -LiteralPath $DestDir -PathType Container)) {
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
    }

    if (-not $CliOnly) {
        if (-not $OfflineXpi) {
            Invoke-DownloadAndVerifyModel -Url $encoderUrl -DestDir $DestDir -FileName $script:EncoderFileName -ExpectedSha256 $modelSpecs.EncoderSha256 -ExpectedBytes $modelSpecs.EncoderBytes -AllowLocal $encoderAllowLocal
            Invoke-DownloadAndVerifyModel -Url $visionUrl -DestDir $DestDir -FileName $script:VisionFileName -ExpectedSha256 $modelSpecs.VisionSha256 -ExpectedBytes $modelSpecs.VisionBytes -AllowLocal $visionAllowLocal
        }
        if ($IncludeReranker) {
            Invoke-DownloadAndVerifyModel -Url $rerankerUrl -DestDir $DestDir -FileName $script:RerankerFileName -ExpectedSha256 $modelSpecs.RerankerSha256 -ExpectedBytes $modelSpecs.RerankerBytes -AllowLocal $rerankerAllowLocal
        }
    }

    foreach ($relFile in $verifiedReleaseFiles) {
        Copy-FileAtomic -SourcePath (Join-Path $TempDir $relFile) -DestDir $DestDir -FileName $relFile
    }

    foreach ($scriptName in $stagedScripts) {
        Copy-FileAtomic -SourcePath (Join-Path $TempDir $scriptName) -DestDir $DestDir -FileName $scriptName
    }

    # Place SHA256SUMS last so it acts as the atomic bundle-completion marker.
    Copy-FileAtomic -SourcePath $sumsPath -DestDir $DestDir -FileName 'SHA256SUMS'

    Write-Info "offline bundle ready in $DestDir"
    if ($AllPlatforms) {
        Write-Info "Copy this folder to an air-gapped computer and run 'powershell -ExecutionPolicy Bypass -File .\install.ps1' (Windows; under RemoteSigned GPOs run 'Unblock-File .\install.ps1' first) or 'bash install.sh' (macOS/Linux) with no extra flags and no internet access."
    } else {
        Write-Info "Copy this folder to an air-gapped Windows computer and run 'powershell -ExecutionPolicy Bypass -File .\install.ps1' (under RemoteSigned GPOs run 'Unblock-File .\install.ps1' first) with no extra flags and no internet access. Pass -AllPlatforms to stage macOS and Linux CLI archives for mixed-OS fleets."
    }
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
            $normIdef = $idef -replace '/', '\'
            $matched = $false
            foreach ($p in $profiles) {
                $normP = $p.Path -replace '/', '\'
                if ($normP.Equals($normIdef, [System.StringComparison]::OrdinalIgnoreCase)) {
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
    param([Parameter(Mandatory = $true)][string]$ProfileDir)

    if ((Test-ProfileLockHeld -LockPath (Join-Path $ProfileDir 'parent.lock')) -or
        (Test-ProfileLockHeld -LockPath (Join-Path $ProfileDir '.parentlock'))) {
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
    if ((Test-Path -LiteralPath $cachePath -PathType Leaf) -and (-not (Test-IsReparsePoint -Path $cachePath))) {
        Remove-Item -LiteralPath $cachePath -Force
        Write-Info "cleared Zotero's extension startup cache so it picks up Platonic Search on next launch"
    }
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

function Assert-SafeLicensesTarget {
    param([Parameter(Mandatory = $true)][string]$ConfigRoot)
    if (Test-IsReparsePoint -Path $ConfigRoot) {
        throw "$($script:Prog): refusing to install license notices through symlink or reparse point: $ConfigRoot"
    }
    if ((Test-Path -LiteralPath $ConfigRoot) -and (-not (Test-Path -LiteralPath $ConfigRoot -PathType Container))) {
        throw "$($script:Prog): expected directory at $ConfigRoot, found non-directory"
    }
    $licensesDir = Join-Path $ConfigRoot 'licenses'
    if (Test-IsReparsePoint -Path $licensesDir) {
        throw "$($script:Prog): refusing to install license notices through symlink or reparse point: $licensesDir"
    }
    if ((Test-Path -LiteralPath $licensesDir) -and (-not (Test-Path -LiteralPath $licensesDir -PathType Container))) {
        throw "$($script:Prog): expected directory at $licensesDir, found non-directory"
    }
    foreach ($noticeName in @('THIRD-PARTY-NOTICES.txt', 'LICENSE-FIRST-PARTY.txt')) {
        $noticeDest = Join-Path $licensesDir $noticeName
        if (Test-IsReparsePoint -Path $noticeDest) {
            throw "$($script:Prog): refusing to overwrite symlink or reparse point at $noticeDest"
        }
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
    $res = Invoke-NativeCommand -FilePath $PlatoExe -Arguments @($Group, $Verb, '--help')
    return ($res.ExitCode -eq 0)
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

function Update-CurrentProcessPath {
    param([Parameter(Mandatory = $true)][string]$TargetDir)
    $normalizedTarget = $TargetDir.Trim().TrimEnd('\', '/')
    $procHas = $false
    foreach ($part in ($env:Path -split ';')) {
        if ($part.Trim().TrimEnd('\', '/').Equals($normalizedTarget, [StringComparison]::OrdinalIgnoreCase)) {
            $procHas = $true
            break
        }
    }
    if (-not $procHas) {
        $env:Path = if ($env:Path) { "$TargetDir;$($env:Path)" } else { $TargetDir }
    }
}

function Add-DirToUserPath {
    param([Parameter(Mandatory = $true)][string]$TargetDir)

    $normalizedTarget = $TargetDir.Trim().TrimEnd('\', '/')
    $testPathFile = $env:PLATO_TEST_USER_PATH_FILE
    $regKind = 'ExpandString'

    if ($testPathFile) {
        $existing = if (Test-Path -LiteralPath $testPathFile -PathType Leaf) {
            $rawContent = Get-Content -LiteralPath $testPathFile -Raw -Encoding UTF8
            if ($null -eq $rawContent) { '' } else { $rawContent.Trim() }
        } else {
            ''
        }
    } elseif ($env:PLATO_SKIP_USER_PATH -eq '1') {
        return
    } else {
        $regState = Read-RawUserPathRegistry
        $existing = $regState.Value
        $regKind = $regState.Kind
    }

    $alreadyPresent = $false
    $entries = @(
        foreach ($part in ($existing -split ';')) {
            $trimmed = $part.Trim()
            if (-not $trimmed) { continue }
            if ($trimmed.TrimEnd('\', '/').Equals($normalizedTarget, [StringComparison]::OrdinalIgnoreCase)) {
                $alreadyPresent = $true
            }
            $trimmed
        }
    )

    if (-not $alreadyPresent) {
        $updatedEntries = @($entries) + @($TargetDir)
        $updated = ($updatedEntries -join ';')
        if ($testPathFile) {
            Set-Content -LiteralPath $testPathFile -Value $updated -NoNewline -Encoding UTF8
            Write-Info "added $TargetDir to test user PATH"
        } else {
            Write-RawUserPathRegistry -Value $updated -Kind $regKind
            Write-Info "added $TargetDir to your user PATH"
        }
    } else {
        Write-Info "$TargetDir is already on your user PATH"
    }

    if (-not $testPathFile -and (-not $env:PLATO_TEST_USER_ENV_KEY)) {
        Update-CurrentProcessPath -TargetDir $TargetDir
    }
}

function Install-CliArchive {
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$ArchiveFolder,
        [Parameter(Mandatory = $true)][string]$TargetBinDir
    )

    if (Test-IsReparsePoint -Path $TargetBinDir) {
        throw "$($script:Prog): refusing to install CLI into symlink or reparse point directory: $TargetBinDir"
    }
    if ((Test-Path -LiteralPath $TargetBinDir) -and (-not (Test-Path -LiteralPath $TargetBinDir -PathType Container))) {
        throw "$($script:Prog): expected directory at $TargetBinDir, found non-directory"
    }

    $targetExe = Join-Path $TargetBinDir 'platonic.exe'
    if (Test-IsReparsePoint -Path $targetExe) {
        throw "$($script:Prog): refusing to overwrite symlink or reparse point at $targetExe"
    }
    if (Test-Path -LiteralPath $targetExe) {
        if (-not (Test-IsPlatoOwnedExe -Path $targetExe)) {
            throw "$($script:Prog): refusing to overwrite non-Plato file at $targetExe (move/remove it or pass -BinDir <dir>)"
        }
    }

    $archiveTempDir = Split-Path -Parent $ArchivePath
    $noticeFileNames = @('THIRD-PARTY-NOTICES.txt', 'LICENSE-FIRST-PARTY.txt')
    $stagedNotices = @{}
    $configRoot = ''
    $stageExe = ''

    $zip = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        $wantedEntry = $null
        $preferred = "$ArchiveFolder/platonic.exe"
        $noticeEntries = @{}
        foreach ($entry in $zip.Entries) {
            $norm = $entry.FullName -replace '\\', '/'
            if ($norm.Contains('..') -or $norm.StartsWith('/')) { continue }
            if ($norm.Equals($preferred, [System.StringComparison]::OrdinalIgnoreCase)) {
                $wantedEntry = $entry
            } elseif ($null -eq $wantedEntry -and
                ($norm.Equals('platonic.exe', [System.StringComparison]::OrdinalIgnoreCase) -or
                 $norm.EndsWith('/platonic.exe', [System.StringComparison]::OrdinalIgnoreCase))) {
                $wantedEntry = $entry
            }
            if ($entry.Length -gt 0) {
                foreach ($noticeName in $noticeFileNames) {
                    $preferredNotice = "$ArchiveFolder/$noticeName"
                    if ($norm.Equals($preferredNotice, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $noticeEntries[$noticeName] = $entry
                    } elseif (-not $noticeEntries.ContainsKey($noticeName) -and
                        ($norm.Equals($noticeName, [System.StringComparison]::OrdinalIgnoreCase) -or
                         $norm.EndsWith("/$noticeName", [System.StringComparison]::OrdinalIgnoreCase))) {
                        $noticeEntries[$noticeName] = $entry
                    }
                }
            }
        }
        if ($null -eq $wantedEntry -or $wantedEntry.Length -le 0) {
            throw "$($script:Prog): verified CLI archive did not contain a valid 'platonic.exe' binary"
        }

        if ($noticeEntries.Count -gt 0) {
            $configRoot = Resolve-PlatoConfigRoot
            if ($configRoot) {
                Assert-SafeLicensesTarget -ConfigRoot $configRoot
            }
        }

        if (-not (Test-Path -LiteralPath $TargetBinDir -PathType Container)) {
            New-Item -ItemType Directory -Path $TargetBinDir -Force | Out-Null
        }
        $stageExe = Join-Path $TargetBinDir ('.platonic.exe.tmp.' + [System.Guid]::NewGuid().ToString('N'))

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

        foreach ($noticeName in $noticeFileNames) {
            if (-not $noticeEntries.ContainsKey($noticeName)) { continue }
            $noticeEntry = $noticeEntries[$noticeName]
            $tmpNotice = Join-Path $archiveTempDir ('.notice-' + [System.Guid]::NewGuid().ToString('N') + '-' + $noticeName)
            $nIn = $noticeEntry.Open()
            try {
                $nOut = [System.IO.File]::Open($tmpNotice, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                try {
                    $nIn.CopyTo($nOut)
                } finally {
                    $nOut.Dispose()
                }
            } finally {
                $nIn.Dispose()
            }
            $stagedNotices[$noticeName] = $tmpNotice
        }
    } catch {
        if ($stageExe -and (Test-Path -LiteralPath $stageExe)) {
            Remove-Item -LiteralPath $stageExe -Force -ErrorAction SilentlyContinue
        }
        throw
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

    if ($stagedNotices.Count -gt 0) {
        if ($configRoot) {
            $licensesDir = Join-Path $configRoot 'licenses'
            if (-not (Test-Path -LiteralPath $licensesDir -PathType Container)) {
                New-Item -ItemType Directory -Path $licensesDir -Force | Out-Null
            }
            foreach ($noticeName in $noticeFileNames) {
                if (-not $stagedNotices.ContainsKey($noticeName)) { continue }
                Copy-FileAtomic -SourcePath $stagedNotices[$noticeName] -DestDir $licensesDir -FileName $noticeName
                Write-Info "installed $noticeName to $(Join-Path $licensesDir $noticeName)"
            }
        } else {
            Write-InstallerWarning 'could not determine Platonic Search config directory; skipping installation of license notices'
        }
    }

    $installedPathViaCli = $false
    if (Test-PlatoSubcommand -PlatoExe $targetExe -Group 'self' -Verb 'install-path') {
        $pathRes = Invoke-NativeCommand -FilePath $targetExe -Arguments @('self', 'install-path', '--bin-dir', $TargetBinDir)
        if ($pathRes.ExitCode -eq 0) {
            $installedPathViaCli = $true
            Write-Info "configured user PATH via 'platonic.exe self install-path'"
        }
    }

    if ((-not $installedPathViaCli) -or $env:PLATO_TEST_USER_PATH_FILE) {
        Add-DirToUserPath -TargetDir $TargetBinDir
    } elseif ($env:PLATO_SKIP_USER_PATH -ne '1' -and (-not $env:PLATO_TEST_USER_ENV_KEY)) {
        Update-CurrentProcessPath -TargetDir $TargetBinDir
    }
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
        Write-InstallerWarning 'Zotero is currently running. Cannot install the plugin while Zotero is open, because Zotero only loads new extensions on startup.'
        throw "$($script:Prog): close Zotero and re-run the installer, or drag plato.xpi onto Tools $arrow Plugins while Zotero is open to install without restarting"
    }

    $alreadyEnabled = Test-AddonAlreadyEnabled -ProfileDir $ProfileDir -AddonId $AddonId

    $platoExe = Join-Path $TargetBinDir 'platonic.exe'
    if (Test-PlatoSubcommand -PlatoExe $platoExe -Group 'plugin' -Verb 'install') {
        $delegateArgs = @('plugin', 'install', $XpiPath)
        if ($RequestedProfile) {
            $delegateArgs += @('--profile', $RequestedProfile)
        }
        $instRes = Invoke-NativeCommand -FilePath $platoExe -Arguments $delegateArgs
        if ($instRes.ExitCode -eq 0) {
            if ($instRes.StdOut) {
                Write-Output $instRes.StdOut
            }
            Write-Info "installed Platonic Search plugin via 'platonic.exe plugin install'"
            Clear-AddonStartupCache -ProfileDir $ProfileDir
            Write-PluginInstallStatus -AlreadyEnabled $alreadyEnabled
            return
        }
    }

    $extDir = Join-Path $ProfileDir 'extensions'
    if (Test-IsReparsePoint -Path $extDir) {
        throw "$($script:Prog): refusing to install plugin through symlinked extensions directory: $extDir"
    }
    if (-not (Test-Path -LiteralPath $extDir -PathType Container)) {
        New-Item -ItemType Directory -Path $extDir -Force | Out-Null
    }

    $targetXpi = Join-Path $extDir "$AddonId.xpi"
    if (Test-IsReparsePoint -Path $targetXpi) {
        throw "$($script:Prog): refusing to overwrite symlink or reparse point at $targetXpi"
    }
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

if ($Help) {
    Show-Usage
    return
}

if ($CliOnly -and $PluginOnly) {
    throw "$($script:Prog): -CliOnly and -PluginOnly cannot be used together"
}

$offlineExplicit = ($Offline.IsPresent -or (-not [string]::IsNullOrWhiteSpace($OfflineDir)))
if ($DownloadOffline -and $offlineExplicit) {
    throw "$($script:Prog): -DownloadOffline cannot be used with -Offline or -OfflineDir"
}

if ($offlineExplicit -and $BaseUrl) {
    throw "$($script:Prog): -Offline/-OfflineDir cannot be used together with -BaseUrl"
}

if (-not $DownloadOffline -and $IncludeReranker) {
    throw "$($script:Prog): -IncludeReranker can only be used with -DownloadOffline <dir>"
}

if (-not $DownloadOffline -and $AllPlatforms) {
    throw "$($script:Prog): -AllPlatforms can only be used with -DownloadOffline <dir>"
}

if ($DownloadOffline -and $AllowEncoderDownload) {
    throw "$($script:Prog): -AllowEncoderDownload cannot be used with -DownloadOffline"
}

if ($CliOnly -and $IncludeReranker) {
    throw "$($script:Prog): -IncludeReranker cannot be used with -CliOnly"
}

if ($CliOnly -and $OfflineXpi) {
    throw "$($script:Prog): -OfflineXpi cannot be used with -CliOnly"
}

if ($ProxyUseDefaultCredentials.IsPresent -and [string]::IsNullOrWhiteSpace($Proxy)) {
    throw "$($script:Prog): -ProxyUseDefaultCredentials requires -Proxy <url>"
}
if (-not [string]::IsNullOrWhiteSpace($Proxy)) {
    $trimmedProxy = $Proxy.Trim()
    $parsedProxyUri = $null
    if (-not [System.Uri]::TryCreate($trimmedProxy, [System.UriKind]::Absolute, [ref]$parsedProxyUri) -or
        ($parsedProxyUri.Scheme -ne 'http' -and $parsedProxyUri.Scheme -ne 'https') -or
        [string]::IsNullOrWhiteSpace($parsedProxyUri.Host)) {
        throw "$($script:Prog): -Proxy must be an absolute http:// or https:// URL"
    }
    $script:ProxyUrl = $trimmedProxy
}
$script:UseDefaultProxyCredentials = [bool]$ProxyUseDefaultCredentials.IsPresent

Assert-SupportedArchitecture

if (-not $DownloadOffline -and -not $BinDir) {
    if (-not $env:LOCALAPPDATA) {
        throw "$($script:Prog): LOCALAPPDATA is unset; pass -BinDir <dir>"
    }
    $BinDir = Join-Path $env:LOCALAPPDATA 'Platonic-Search\bin'
}

$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ('plato-install-' + [System.Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null

try {
    if ($DownloadOffline) {
        Invoke-DownloadOfflineBundle -DestDir $DownloadOffline -TempDir $tmpDir
        return
    }

    $resolvedOfflineDir = ''
    if ($offlineExplicit) {
        if ($OfflineDir) {
            if (-not (Test-Path -LiteralPath $OfflineDir -PathType Container)) {
                throw "$($script:Prog): offline bundle directory not found: $OfflineDir"
            }
            $resolvedOfflineDir = (Resolve-Path -LiteralPath $OfflineDir).Path
            $explicitSums = Join-Path $resolvedOfflineDir 'SHA256SUMS'
            if (Test-IsReparsePoint -Path $explicitSums) {
                throw "$($script:Prog): refusing symlink or reparse point in offline bundle for SHA256SUMS: $explicitSums"
            }
            if (-not (Test-Path -LiteralPath $explicitSums -PathType Leaf) -or (Get-Item -LiteralPath $explicitSums).Length -le 0) {
                throw "$($script:Prog): SHA256SUMS not found in offline bundle directory: $resolvedOfflineDir"
            }
        } else {
            $detected = Find-LocalOfflineDir -AllowPwd
            if (-not $detected) {
                throw "$($script:Prog): -Offline was requested, but no local bundle (SHA256SUMS plus plato-offline.xpi, plato.xpi, or CLI archive) was found next to the script or in the current directory; pass -OfflineDir <dir> or prepare one with -DownloadOffline <dir>"
            }
            $resolvedOfflineDir = $detected
        }
        $script:OfflineMode = $true
        Write-Info "installing offline from $resolvedOfflineDir (no network requests)"
    } elseif (-not $BaseUrl -and -not $env:PLATO_DOWNLOAD_BASE_URL) {
        $autoDir = Find-LocalOfflineDir
        if ($autoDir) {
            $script:OfflineMode = $true
            $resolvedOfflineDir = $autoDir
            Write-Info "detected local offline bundle at $resolvedOfflineDir; installing offline (no network requests)"
        }
    }

    $allowLocal = $false
    $downloadBase = ''
    $sumsPath = Join-Path $tmpDir 'SHA256SUMS'
    $resolvedVersion = ''
    $xpiName = if ($OfflineXpi) { 'plato-offline.xpi' } else { 'plato.xpi' }
    $usingOfflineXpi = $false
    $modelSpecs = $null
    $encoderSrc = ''
    $visionSrc = ''
    $rerankerSrc = ''

    if ($script:OfflineMode) {
        $modelSpecs = Resolve-PinnedModelSpecs
        Copy-OfflineBundleFile -SourcePath (Join-Path $resolvedOfflineDir 'SHA256SUMS') -Destination $sumsPath -Label 'SHA256SUMS'
        if ((Get-Item -LiteralPath $sumsPath).Length -le 0) {
            throw "$($script:Prog): offline SHA256SUMS is empty"
        }

        if ($Version) {
            $resolvedVersion = Resolve-NormalizedVersion -Raw $Version
        } elseif (-not $PluginOnly) {
            $inferred = Find-VersionFromSums -SumsPath $sumsPath -Triple $script:Triple
            if (-not $inferred) {
                throw "$($script:Prog): could not infer version for $($script:Triple) from $resolvedOfflineDir\SHA256SUMS; pass -Version <X.Y.Z>"
            }
            $resolvedVersion = Resolve-NormalizedVersion -Raw $inferred
        } else {
            $inferred = Find-VersionFromSums -SumsPath $sumsPath -Triple $script:Triple
            if (-not $inferred) {
                $inferred = Find-AnyVersionFromSums -SumsPath $sumsPath
            }
            $resolvedVersion = if ($inferred) { Resolve-NormalizedVersion -Raw $inferred } else { 'offline' }
        }

        if (-not $CliOnly) {
            $offlineXpiCandidate = Join-Path $resolvedOfflineDir 'plato-offline.xpi'
            if (Test-IsReparsePoint -Path $offlineXpiCandidate) {
                throw "$($script:Prog): refusing symlink or reparse point in offline bundle for plato-offline.xpi: $offlineXpiCandidate"
            }
            if (Test-Path -LiteralPath $offlineXpiCandidate) {
                if (-not (Test-Path -LiteralPath $offlineXpiCandidate -PathType Leaf)) {
                    throw "$($script:Prog): expected regular file for plato-offline.xpi in offline bundle: $offlineXpiCandidate"
                }
                $xpiName = 'plato-offline.xpi'
                $usingOfflineXpi = $true
            } elseif ($OfflineXpi) {
                throw "$($script:Prog): required file 'plato-offline.xpi' not found in offline bundle: $offlineXpiCandidate"
            } else {
                $encoderSrc = Find-OfflineModelFile -BundleDir $resolvedOfflineDir -FileName $script:EncoderFileName -ExpectedSha256 $modelSpecs.EncoderSha256
                $visionSrc = Find-OfflineModelFile -BundleDir $resolvedOfflineDir -FileName $script:VisionFileName -ExpectedSha256 $modelSpecs.VisionSha256
            }
            $rerankerSrc = Find-OfflineModelFile -BundleDir $resolvedOfflineDir -FileName $script:RerankerFileName -ExpectedSha256 $modelSpecs.RerankerSha256
        }
    } else {
        $effectiveBase = if ($BaseUrl) { $BaseUrl } elseif ($env:PLATO_DOWNLOAD_BASE_URL) { $env:PLATO_DOWNLOAD_BASE_URL } else { '' }
        if ($effectiveBase) {
            $allowLocal = $true
            $downloadBase = $effectiveBase.TrimEnd('/', '\')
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
            if ($env:PLATO_RELEASE_BASE) {
                $allowLocal = $true
            }
        }
    }

    $cliFolder = "platonic-cli-v$resolvedVersion-$($script:Triple)"
    $cliArchive = "$cliFolder.zip"

    if ($DryRun) {
        $displayVer = if ($resolvedVersion -eq 'offline') { 'offline' } else { "v$resolvedVersion" }
        Write-Info "dry run: platform=Windows/$($script:Triple) version=$displayVer"
        if ($script:OfflineMode) {
            Write-Info "dry run: mode=offline bundle=$resolvedOfflineDir (zero network requests)"
            if (-not $PluginOnly) {
                Write-Info "dry run: would verify $cliArchive from $resolvedOfflineDir and install to $(Join-Path $BinDir 'platonic.exe')"
            }
            if (-not $CliOnly) {
                $dryProfile = Resolve-ZoteroProfileDir -Requested $ProfileName
                $dryDataDir = Resolve-ZoteroDataDir -ProfileDir $dryProfile
                Write-Info "dry run: would verify $xpiName from $resolvedOfflineDir, install into $(Join-Path $dryProfile 'extensions'), and refresh Zotero's extension cache"
                if ($usingOfflineXpi) {
                    Write-Info "dry run: $xpiName bundles $($script:EncoderFileName) and $($script:VisionFileName); would skip external semantic encoder staging"
                } elseif ($dryDataDir) {
                    if ($encoderSrc) {
                        $dryEncDest = Join-Path (Join-Path (Join-Path (Join-Path $dryDataDir 'plato') 'encoders') $modelSpecs.EncoderSha256) $script:EncoderFileName
                        Write-Info "dry run: would verify and stage $($script:EncoderFileName) to $dryEncDest"
                    }
                    if ($visionSrc) {
                        $dryVisDest = Join-Path (Join-Path (Join-Path (Join-Path $dryDataDir 'plato') 'encoders') $modelSpecs.VisionSha256) $script:VisionFileName
                        Write-Info "dry run: would verify and stage $($script:VisionFileName) to $dryVisDest"
                    }
                }
                if ($rerankerSrc -and $dryDataDir) {
                    $dryRrDest = Join-Path (Join-Path (Join-Path (Join-Path $dryDataDir 'plato') 'encoders') $modelSpecs.RerankerSha256) $script:RerankerFileName
                    Write-Info "dry run: would verify and stage $($script:RerankerFileName) to $dryRrDest"
                }
                if (-not $AllowEncoderDownload) {
                    Write-Info "dry run: would set extensions.plato.egress.encoderFetch to `"denied`" in $(Join-Path $dryProfile 'user.js')"
                }
                if (Test-ZoteroRunning -ProfileDir $dryProfile) {
                    $arrow = [char]0x2192
                    Write-InstallerWarning "Zotero is currently running; close Zotero before installing the plugin, or drag $xpiName onto Tools $arrow Plugins while Zotero is open."
                }
            }
        } else {
            Write-Info "dry run: release base=$downloadBase"
            Write-Info "dry run: would download and verify SHA256SUMS ($downloadBase/SHA256SUMS)"
            if (-not $PluginOnly) {
                Write-Info "dry run: would download $cliArchive, verify SHA-256, and install to $(Join-Path $BinDir 'platonic.exe')"
            }
            if (-not $CliOnly) {
                $dryProfile = Resolve-ZoteroProfileDir -Requested $ProfileName
                Write-Info "dry run: would download $xpiName, verify SHA-256, install into $(Join-Path $dryProfile 'extensions'), and refresh Zotero's extension cache"
                if (Test-ZoteroRunning -ProfileDir $dryProfile) {
                    $arrow = [char]0x2192
                    Write-InstallerWarning "Zotero is currently running; close Zotero before installing the plugin, or drag $xpiName onto Tools $arrow Plugins while Zotero is open."
                }
            }
        }
        Write-Info 'dry run complete; no files were modified'
        return
    }

    $cliArchivePath = Join-Path $tmpDir $cliArchive
    $xpiPath = Join-Path $tmpDir $xpiName

    if ($script:OfflineMode) {
        if (-not $PluginOnly) {
            Copy-OfflineBundleFile -SourcePath (Join-Path $resolvedOfflineDir $cliArchive) -Destination $cliArchivePath -Label $cliArchive
        }
        if (-not $CliOnly) {
            Copy-OfflineBundleFile -SourcePath (Join-Path $resolvedOfflineDir $xpiName) -Destination $xpiPath -Label $xpiName
        }
    } else {
        if (-not (Test-Path -LiteralPath $sumsPath -PathType Leaf)) {
            Invoke-DownloadFile -Url "$downloadBase/SHA256SUMS" -Destination $sumsPath -AllowLocal $allowLocal
        }
        if ((Get-Item -LiteralPath $sumsPath).Length -le 0) {
            throw "$($script:Prog): downloaded SHA256SUMS is empty"
        }

        if (-not $PluginOnly) {
            Write-Info "downloading $cliArchive..."
            Invoke-DownloadFile -Url "$downloadBase/$cliArchive" -Destination $cliArchivePath -AllowLocal $allowLocal
        }

        if (-not $CliOnly) {
            Write-Info "downloading $xpiName..."
            Invoke-DownloadFile -Url "$downloadBase/$xpiName" -Destination $xpiPath -AllowLocal $allowLocal
        }
    }

    # Fail-closed verification: verify EVERY artifact (and any local offline model)
    # BEFORE extracting or writing anything to the user's machine.
    if (-not $PluginOnly) {
        Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $cliArchivePath -FileName $cliArchive
    }
    if (-not $CliOnly) {
        Assert-VerifiedSha256 -SumsPath $sumsPath -FilePath $xpiPath -FileName $xpiName
    }
    if ($script:OfflineMode -and -not $CliOnly) {
        if ($encoderSrc) {
            Assert-VerifiedPinnedModel -FilePath $encoderSrc -FileName $script:EncoderFileName -ExpectedSha256 $modelSpecs.EncoderSha256 -ExpectedBytes $modelSpecs.EncoderBytes
        }
        if ($visionSrc) {
            Assert-VerifiedPinnedModel -FilePath $visionSrc -FileName $script:VisionFileName -ExpectedSha256 $modelSpecs.VisionSha256 -ExpectedBytes $modelSpecs.VisionBytes
        }
        if ($rerankerSrc) {
            Assert-VerifiedPinnedModel -FilePath $rerankerSrc -FileName $script:RerankerFileName -ExpectedSha256 $modelSpecs.RerankerSha256 -ExpectedBytes $modelSpecs.RerankerBytes
        }
    }

    # Validate manifest.json, Zotero profile, and closed-profile lock state BEFORE writing either target.
    $addonId = ''
    $profileDir = ''
    $zoteroDataDir = ''
    if (-not $CliOnly) {
        $addonId = Read-AddonIdFromXpi -XpiPath $xpiPath
        $profileDir = Resolve-ZoteroProfileDir -Requested $ProfileName
        if (Test-ZoteroRunning -ProfileDir $profileDir) {
            $arrow = [char]0x2192
            Write-InstallerWarning 'Zotero is currently running. Cannot install the plugin while Zotero is open, because Zotero only loads new extensions on startup.'
            throw "$($script:Prog): close Zotero and re-run the installer, pass -CliOnly for the CLI alone, or drag plato.xpi onto Tools $arrow Plugins while Zotero is open"
        }
        $extDirCandidate = Join-Path $profileDir 'extensions'
        if (Test-IsReparsePoint -Path $extDirCandidate) {
            throw "$($script:Prog): refusing to install plugin through symlinked extensions directory: $extDirCandidate"
        }
        $targetXpiCandidate = Join-Path $extDirCandidate "$addonId.xpi"
        if (Test-IsReparsePoint -Path $targetXpiCandidate) {
            throw "$($script:Prog): refusing to overwrite symlink or reparse point at $targetXpiCandidate"
        }
        if ($script:OfflineMode) {
            if ($encoderSrc -or $visionSrc -or $rerankerSrc) {
                $zoteroDataDir = Resolve-ZoteroDataDir -ProfileDir $profileDir
                if (-not $zoteroDataDir) {
                    throw "$($script:Prog): could not determine Zotero data directory; set PLATO_ZOTERO_DATA_DIR or USERPROFILE"
                }
                if ($zoteroDataDir -notmatch '^[A-Za-z]:[\\/]$') {
                    $zoteroDataDir = $zoteroDataDir.TrimEnd('\', '/')
                }
                if ($encoderSrc) {
                    Assert-NoReparseTargetChain -DataDir $zoteroDataDir -Sha256 $modelSpecs.EncoderSha256 -FileName $script:EncoderFileName
                }
                if ($visionSrc) {
                    Assert-NoReparseTargetChain -DataDir $zoteroDataDir -Sha256 $modelSpecs.VisionSha256 -FileName $script:VisionFileName
                }
                if ($rerankerSrc) {
                    Assert-NoReparseTargetChain -DataDir $zoteroDataDir -Sha256 $modelSpecs.RerankerSha256 -FileName $script:RerankerFileName
                }
            }
            if (-not $AllowEncoderDownload) {
                $userJsCandidate = Join-Path $profileDir 'user.js'
                if (Test-IsReparsePoint -Path $userJsCandidate) {
                    throw "$($script:Prog): refusing to modify symlink or reparse point at $userJsCandidate"
                }
                if ((Test-Path -LiteralPath $userJsCandidate) -and (-not (Test-Path -LiteralPath $userJsCandidate -PathType Leaf))) {
                    throw "$($script:Prog): refusing to modify non-regular file at $userJsCandidate"
                }
            }
        }
    }

    if (-not $PluginOnly) {
        Install-CliArchive -ArchivePath $cliArchivePath -ArchiveFolder $cliFolder -TargetBinDir $BinDir
    }
    if (-not $CliOnly) {
        Install-ZoteroPlugin -XpiPath $xpiPath -AddonId $addonId -ProfileDir $profileDir -TargetBinDir $BinDir -RequestedProfile $ProfileName
        if ($script:OfflineMode) {
            if ($usingOfflineXpi) {
                Write-Info "using self-contained $xpiName (bundles $($script:EncoderFileName) and $($script:VisionFileName)); skipping external semantic encoder staging"
            } else {
                if ($encoderSrc) {
                    Install-StagedModel -SourcePath $encoderSrc -DataDir $zoteroDataDir -Sha256 $modelSpecs.EncoderSha256 -FileName $script:EncoderFileName
                } else {
                    Write-Info "no local semantic encoder ($($script:EncoderFileName)) found in $resolvedOfflineDir; skipping model pre-staging (prepare a complete bundle with -DownloadOffline <dir>, or pass -AllowEncoderDownload to permit in-Zotero downloads)"
                }
                if ($visionSrc) {
                    Install-StagedModel -SourcePath $visionSrc -DataDir $zoteroDataDir -Sha256 $modelSpecs.VisionSha256 -FileName $script:VisionFileName
                } elseif ($encoderSrc) {
                    Write-Info "no page-image weights ($($script:VisionFileName)) found in $resolvedOfflineDir; prepare a complete bundle with -DownloadOffline <dir>"
                }
            }
            if ($rerankerSrc) {
                Install-StagedModel -SourcePath $rerankerSrc -DataDir $zoteroDataDir -Sha256 $modelSpecs.RerankerSha256 -FileName $script:RerankerFileName
            }
            if (-not $AllowEncoderDownload) {
                Set-OfflineUserJs -ProfileDir $profileDir
            }
        }
    }
    if (-not $PluginOnly) {
        Write-Info "Next step: run 'platonic status' (or 'platonic doctor') to verify your setup."
    }
} finally {
    if ($tmpDir -and (Test-Path -LiteralPath $tmpDir)) {
        Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
