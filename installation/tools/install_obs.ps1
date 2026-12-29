#requires -Version 5.1
. (Join-Path $PSScriptRoot "common.ps1")
Install-WinGetPackage -PackageId "OBSProject.OBSStudio" -Name "OBS Studio"
