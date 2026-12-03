#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command oh-my-posh.exe -ErrorAction SilentlyContinue) {
    Write-Host "Oh My Posh is already installed."
}
else {
    Install-WinGetPackage -PackageId "JanDeDobbeleer.OhMyPosh" -Name "Oh My Posh"
}
