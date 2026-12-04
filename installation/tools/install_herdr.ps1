#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command herdr -ErrorAction SilentlyContinue) {
    Write-Host "Herdr is already installed."
    return
}

[Net.ServicePointManager]::SecurityProtocol =
    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

Write-Host "Installing Herdr..."
$installerScript = Invoke-RestMethod -Uri "https://herdr.dev/install.ps1" -ErrorAction Stop
if ([string]::IsNullOrWhiteSpace([string]$installerScript)) {
    throw "The Herdr installer returned an empty script."
}

Invoke-Expression $installerScript
Update-ProcessPath

if (-not (Get-Command herdr -ErrorAction SilentlyContinue)) {
    throw "Herdr installer completed, but the 'herdr' command was not found on PATH."
}

Write-Host "Herdr installation completed." -ForegroundColor Green
