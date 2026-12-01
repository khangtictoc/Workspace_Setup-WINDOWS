#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

if ($env:PROCESSOR_ARCHITECTURE -notin @("AMD64")) {
    throw "The Velero Windows CLI installer currently supports AMD64 only; detected '$env:PROCESSOR_ARCHITECTURE'."
}

[Net.ServicePointManager]::SecurityProtocol =
    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$latestReleasePage = Invoke-WebRequest `
    -Uri "https://github.com/velero-io/velero/releases/latest" `
    -UseBasicParsing `
    -ErrorAction Stop
$releaseUri = $latestReleasePage.BaseResponse.ResponseUri
$releaseTagMatch = [regex]::Match(
    $releaseUri.AbsolutePath,
    '^/velero-io/velero/releases/tag/(?<tag>[^/]+)$'
)
if (-not $releaseTagMatch.Success) {
    throw "Could not determine the latest Velero release tag from '$($releaseUri.AbsoluteUri)'."
}

$releaseTag = [Uri]::UnescapeDataString($releaseTagMatch.Groups["tag"].Value)
if ($releaseTag -notmatch '^[A-Za-z0-9][A-Za-z0-9._+-]*$') {
    throw "The latest Velero release tag has an unsupported format: '$releaseTag'."
}

$archiveName = "velero-$releaseTag-windows-amd64.tar.gz"
$checksumContent = Invoke-RestMethod `
    -Uri "https://github.com/velero-io/velero/releases/download/$releaseTag/CHECKSUM" `
    -UseBasicParsing `
    -ErrorAction Stop
$checksumPattern = '^\s*([a-fA-F0-9]{64})\s+\*?' + [regex]::Escape($archiveName) + '\s*$'
$checksumLine = @(
    $checksumContent -split '\r?\n' |
        Where-Object { $_ -match $checksumPattern } |
        Select-Object -First 1
)
if ($checksumLine.Count -eq 0) {
    throw "The Velero release CHECKSUM file did not contain a SHA-256 entry for '$archiveName'."
}
if ([string]$checksumLine[0] -notmatch $checksumPattern) {
    throw "The Velero release CHECKSUM entry for '$archiveName' was invalid."
}
$expectedHash = $Matches[1]

$installDirectory = Join-Path $HOME "bin"
$veleroPath = Join-Path $installDirectory "velero.exe"

# Skip the download when the installed client already matches the latest release.
$installedVersion = $null
if (Test-Path -LiteralPath $veleroPath -PathType Leaf) {
    try {
        $versionOutput = (& $veleroPath version --client-only 2>$null | Out-String)
        if ($LASTEXITCODE -eq 0 -and $versionOutput -match 'Version:\s*(v?[0-9][^\s]*)') {
            $installedVersion = $Matches[1]
        }
    }
    catch {
        $installedVersion = $null
    }
}

if ($installedVersion -and [string]::Equals($installedVersion, $releaseTag, [StringComparison]::OrdinalIgnoreCase)) {
    Add-UserPathEntry -Path $installDirectory
    Write-Warning "Velero $installedVersion is already installed at $veleroPath. No available upgrade."
    $global:LASTEXITCODE = 0
    return
}

$tar = Get-Command tar.exe -ErrorAction SilentlyContinue
if (-not $tar) {
    throw "tar.exe is required to extract Velero. Use a current Windows 10/11 installation."
}

$temporaryDirectory = Join-Path $env:TEMP ("velero-" + [guid]::NewGuid().ToString("N"))
$archivePath = Join-Path $temporaryDirectory $archiveName

try {
    New-Item -ItemType Directory -Path $temporaryDirectory -Force -ErrorAction Stop | Out-Null
    Write-Host "Downloading Velero $releaseTag..."
    Invoke-WebRequest `
        -Uri "https://github.com/velero-io/velero/releases/download/$releaseTag/$archiveName" `
        -OutFile $archivePath `
        -UseBasicParsing `
        -ErrorAction Stop

    $actualHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256 -ErrorAction Stop).Hash
    if (-not [string]::Equals($actualHash, $expectedHash, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Velero archive SHA-256 verification failed."
    }

    & $tar.Source -xzf $archivePath -C $temporaryDirectory
    if ($LASTEXITCODE -ne 0) {
        throw "tar.exe failed to extract Velero (exit code $LASTEXITCODE)."
    }

    $downloadedExecutable = Get-ChildItem -LiteralPath $temporaryDirectory -Filter "velero.exe" -Recurse |
        Select-Object -First 1
    if (-not $downloadedExecutable) {
        throw "velero.exe was not found in the downloaded archive."
    }

    New-Item -ItemType Directory -Path $installDirectory -Force -ErrorAction Stop | Out-Null
    Copy-Item -LiteralPath $downloadedExecutable.FullName -Destination $veleroPath -Force -ErrorAction Stop
    Add-UserPathEntry -Path $installDirectory
}
finally {
    if (Test-Path -LiteralPath $temporaryDirectory) {
        Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force
    }
}

if (-not (Test-Path -LiteralPath $veleroPath -PathType Leaf)) {
    throw "Velero installation did not create '$veleroPath'."
}

Write-Host "Velero $releaseTag installed at $veleroPath." -ForegroundColor Green
