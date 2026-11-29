#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

$kubectl = Get-Command kubectl.exe -ErrorAction SilentlyContinue
if (-not $kubectl) {
    throw "kubectl is required before installing kubectl plugins. Select 'kubectl' in the TOOLS array or install it first."
}

$architecture = $env:PROCESSOR_ARCHITECTURE
if ($architecture -notin @("AMD64")) {
    throw "Krew installation currently supports Windows AMD64 only; detected '$architecture'."
}

$krewRoot = Join-Path $HOME ".krew"
$krewBin = Join-Path $krewRoot "bin"
$krewCommand = Join-Path $krewBin "kubectl-krew.exe"

if (-not (Test-Path -LiteralPath $krewCommand -PathType Leaf)) {
    $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if (-not $tar) {
        throw "tar.exe is required to extract Krew. Use a current Windows 10/11 installation."
    }

    $temporaryDirectory = Join-Path $env:TEMP ("krew-" + [guid]::NewGuid().ToString("N"))
    $archivePath = Join-Path $temporaryDirectory "krew-windows_amd64.tar.gz"
    $downloadUrl = "https://github.com/kubernetes-sigs/krew/releases/latest/download/krew-windows_amd64.tar.gz"

    try {
        New-Item -ItemType Directory -Path $temporaryDirectory -Force -ErrorAction Stop | Out-Null
        Write-Host "Downloading Krew..."
        Invoke-WebRequest -Uri $downloadUrl -OutFile $archivePath -UseBasicParsing -ErrorAction Stop
        & $tar.Source -xzf $archivePath -C $temporaryDirectory
        if ($LASTEXITCODE -ne 0) {
            throw "tar.exe failed to extract Krew (exit code $LASTEXITCODE)."
        }

        $installer = Join-Path $temporaryDirectory "krew-windows_amd64.exe"
        if (-not (Test-Path -LiteralPath $installer -PathType Leaf)) {
            throw "Krew installer was not found in the downloaded archive."
        }

        & $installer install krew
        if ($LASTEXITCODE -ne 0) {
            throw "Krew installation failed (exit code $LASTEXITCODE)."
        }
    }
    finally {
        if (Test-Path -LiteralPath $temporaryDirectory) {
            Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force
        }
    }
}
else {
    Write-Host "Krew is already installed."
}

Add-UserPathEntry -Path $krewBin
Update-ProcessPath

Write-Host "Installing kubectl plugins: tree, view-secret, node-shell..."
& $kubectl.Source krew install tree view-secret node-shell
if ($LASTEXITCODE -ne 0) {
    throw "Krew failed to install one or more kubectl plugins (exit code $LASTEXITCODE)."
}

Write-Host "kubectl plugins installed." -ForegroundColor Green
