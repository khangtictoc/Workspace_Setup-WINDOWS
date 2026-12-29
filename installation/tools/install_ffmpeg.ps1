#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Update-ProcessPath

if (Get-Command ffmpeg.exe -ErrorAction SilentlyContinue) {
    Write-Host "ffmpeg is already installed."
}
else {
    Install-WinGetPackage -PackageId "Gyan.FFmpeg" -Name "ffmpeg"
}
