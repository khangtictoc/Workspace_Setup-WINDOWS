#requires -Version 5.1
. (Join-Path $PSScriptRoot "common.ps1")
Install-WinGetPackage -PackageId "OpenJS.NodeJS.LTS" -Name "Node.js LTS"
