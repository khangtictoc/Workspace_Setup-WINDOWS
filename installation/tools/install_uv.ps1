#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

Install-WinGetPackage -PackageId "astral-sh.uv" -Name "uv"
