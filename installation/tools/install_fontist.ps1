#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

$gem = Get-Command gem.cmd -ErrorAction SilentlyContinue
if (-not $gem) {
    throw "gem was not found. Install 'gem' first."
}

if (-not (Get-Command git.exe -ErrorAction SilentlyContinue)) {
    throw "git was not found. Fontist needs Git to fetch formulas. Install 'git' first."
}

& $gem.Source list --installed --exact fontist | Out-Null
if ($LASTEXITCODE -eq 0) {
    Write-Host "fontist is already installed."
}
else {
    Write-Host "Installing fontist with gem..."
    & $gem.Source install fontist --no-document
    if ($LASTEXITCODE -ne 0) {
        throw "gem failed to install fontist (exit code $LASTEXITCODE). Make sure the MSYS2 toolchain from 'gem' is installed."
    }
}

Update-ProcessPath

$fontist = Get-Command fontist -ErrorAction SilentlyContinue
if (-not $fontist) {
    throw "fontist was installed but is not on PATH. Restart PowerShell and rerun."
}

Write-Host "Updating fontist formulas..."
& $fontist.Source update
if ($LASTEXITCODE -ne 0) {
    throw "fontist update failed (exit code $LASTEXITCODE)."
}

Write-Host "fontist installation completed." -ForegroundColor Green
