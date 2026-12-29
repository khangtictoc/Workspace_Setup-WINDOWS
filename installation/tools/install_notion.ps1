#requires -Version 5.1
. (Join-Path $PSScriptRoot "common.ps1")
Install-WinGetPackage -PackageId "Notion.Notion" -Name "Notion"
