#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command omp -ErrorAction SilentlyContinue) {
    Write-Host "OMP is already installed."
    return
}

[Net.ServicePointManager]::SecurityProtocol =
    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

Write-Host "Installing OMP..."
$installerScript = Invoke-RestMethod -Uri "https://omp.sh/install.ps1" -ErrorAction Stop
if ([string]::IsNullOrWhiteSpace([string]$installerScript)) {
    throw "The OMP installer returned an empty script."
}

Invoke-Expression $installerScript
Update-ProcessPath

if (-not (Get-Command omp -ErrorAction SilentlyContinue)) {
    throw "OMP installer completed, but the 'omp' command was not found on PATH."
}

Write-Host "OMP installation completed." -ForegroundColor Green
