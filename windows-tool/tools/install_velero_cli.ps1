#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

if ($env:PROCESSOR_ARCHITECTURE -notin @("AMD64")) {
    throw "The Velero Windows CLI installer currently supports AMD64 only; detected '$env:PROCESSOR_ARCHITECTURE'."
}

$release = Invoke-RestMethod `
    -Uri "https://api.github.com/repos/velero-io/velero/releases/latest" `
    -UseBasicParsing `
    -ErrorAction Stop

$asset = $release.assets |
    Where-Object { $_.name -match '^velero-v.+-windows-amd64\.tar\.gz$' } |
    Select-Object -First 1

if (-not $asset) {
    throw "No Windows AMD64 Velero archive was found in the latest release."
}

if ($asset.digest -notmatch '^sha256:([a-fA-F0-9]{64})$') {
    throw "The latest Velero release does not provide a SHA-256 digest for '$($asset.name)'."
}
$expectedHash = $Matches[1]

$tar = Get-Command tar.exe -ErrorAction SilentlyContinue
if (-not $tar) {
    throw "tar.exe is required to extract Velero. Use a current Windows 10/11 installation."
}

$temporaryDirectory = Join-Path $env:TEMP ("velero-" + [guid]::NewGuid().ToString("N"))
$archivePath = Join-Path $temporaryDirectory $asset.name
$installDirectory = Join-Path $HOME "bin"
$veleroPath = Join-Path $installDirectory "velero.exe"

try {
    New-Item -ItemType Directory -Path $temporaryDirectory -Force -ErrorAction Stop | Out-Null
    Write-Host "Downloading Velero $($release.tag_name)..."
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archivePath -UseBasicParsing -ErrorAction Stop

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

Write-Host "Velero $($release.tag_name) installed at $veleroPath." -ForegroundColor Green
