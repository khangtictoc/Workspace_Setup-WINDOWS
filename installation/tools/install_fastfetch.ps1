#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command fastfetch.exe -ErrorAction SilentlyContinue) {
    Write-Host "fastfetch is already installed."
}
else {
    Install-WinGetPackage -PackageId "Fastfetch-cli.Fastfetch" -Name "fastfetch"
}
