#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

$KUBECTL_PLUGINS = @(
    "tree"
    "view-secret"
    "node-shell"
)

$kubectl = Get-Command kubectl.exe -ErrorAction SilentlyContinue
if (-not $kubectl) {
    throw "'kubectl' is required before installing kubectl plugins."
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

$installedPluginsOutput = & $kubectl.Source krew list
if ($LASTEXITCODE -ne 0) {
    throw "Failed to list installed kubectl plugins (exit code $LASTEXITCODE)."
}

$installedPlugins = @{}
foreach ($line in $installedPluginsOutput) {
    $pluginName = ($line -split '\s+', 2)[0]
    if ($pluginName -and $pluginName -notmatch '^(NAME|PLUGIN)$') {
        $installedPlugins[$pluginName] = $true
    }
}

foreach ($plugin in $KUBECTL_PLUGINS) {
    if ([string]::IsNullOrWhiteSpace($plugin)) {
        continue
    }

    if ($installedPlugins.ContainsKey($plugin)) {
        Write-Host "kubectl plugin '$plugin' is already installed; skipping." -ForegroundColor Yellow
        continue
    }

    Write-Host "Installing kubectl plugin '$plugin'..."
    & $kubectl.Source krew install $plugin
    if ($LASTEXITCODE -ne 0) {
        throw "Krew failed to install kubectl plugin '$plugin' (exit code $LASTEXITCODE)."
    }

    Write-Host "Installed kubectl plugin '$plugin'." -ForegroundColor Green
}
