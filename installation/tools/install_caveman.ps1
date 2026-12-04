#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command caveman -ErrorAction SilentlyContinue) {
    Write-Host "Caveman CLI is already installed."
    return
}

$npm = Get-Command npm -ErrorAction SilentlyContinue
if (-not $npm) {
    throw "npm was not found. Install Node.js first."
}

Write-Host "Installing Caveman CLI with npm..."
& $npm.Source install --global "@caveman-ai/cli@latest"
if ($LASTEXITCODE -ne 0) {
    throw "npm failed to install the Caveman CLI (exit code $LASTEXITCODE)."
}

Update-ProcessPath

if (-not (Get-Command caveman -ErrorAction SilentlyContinue)) {
    $npmPrefix = & $npm.Source prefix --global
    if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($npmPrefix)) {
        Add-UserPathEntry -Path $npmPrefix.Trim()
        Update-ProcessPath
    }
}

if (-not (Get-Command caveman -ErrorAction SilentlyContinue)) {
    throw "Caveman CLI installation completed, but the 'caveman' command was not found on PATH."
}

Write-Host "Caveman CLI installation completed." -ForegroundColor Green
Write-Host "Install the agent skill with: caveman skills install --agent claude --user"
