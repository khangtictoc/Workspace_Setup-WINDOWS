#requires -Version 5.1
. (Join-Path $PSScriptRoot "common.ps1")
Install-WinGetPackage -PackageId "Telegram.TelegramDesktop" -Name "Telegram Desktop"
