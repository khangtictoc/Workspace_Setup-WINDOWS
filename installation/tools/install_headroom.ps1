#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command headroom -ErrorAction SilentlyContinue) {
    Write-Warning "Headroom is already installed. No available upgrade."
    $global:LASTEXITCODE = 0
    return
}

$uv = Get-Command uv -ErrorAction SilentlyContinue
if (-not $uv) {
    throw "uv was not found. Install 'uv' first."
}

Write-Host "Installing Headroom with uv tool..."
& $uv.Source tool install --python 3.13 "headroom-ai[all]"
if ($LASTEXITCODE -ne 0) {
    throw "uv tool install failed to install Headroom (exit code $LASTEXITCODE)."
}

# uv places tool shims under %USERPROFILE%\.local\bin.
Add-UserPathEntry -Path (Join-Path $HOME ".local\bin")
Update-ProcessPath

if (-not (Get-Command headroom -ErrorAction SilentlyContinue)) {
    throw "Headroom installer completed, but the 'headroom' command was not found on PATH."
}

Write-Host "Headroom installation completed." -ForegroundColor Green
