#requires -Version 5.1
. (Join-Path $PSScriptRoot "common.ps1")
Install-WinGetPackage -PackageId "Microsoft.VisualStudioCode" -Name "Visual Studio Code"
