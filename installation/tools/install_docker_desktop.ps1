#requires -Version 5.1
. (Join-Path $PSScriptRoot "common.ps1")
Install-WinGetPackage -PackageId "Docker.DockerDesktop" -Name "Docker Desktop"
