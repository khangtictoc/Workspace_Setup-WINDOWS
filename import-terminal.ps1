#requires -Version 5.1

# Imports the Windows Terminal settings.json from the Workspace GENERAL repo
# into the Windows Terminal LocalState directory (overwrites, with a backup).

param(
    [string]$Source,
    [string]$Target,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

if (-not $Source) {
    $workspaceRoot = Join-Path (Split-Path $PSScriptRoot -Parent) "6. Workspace GENERAL"
    $Source = Join-Path $workspaceRoot "windows-terminal\config\settings.json"
}

if (-not $Target) {
    $Target = Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
}

function Main {
    Write-Host "=== Import Windows Terminal Settings ===" -ForegroundColor Cyan

    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "Source settings.json was not found at '$Source'."
    }

    $content = [System.IO.File]::ReadAllText($Source)

    if ($DryRun) {
        Write-Host "[dry run] Would write $($content.Length) characters to '$Target'."
        return
    }

    if (Get-Process -Name WindowsTerminal -ErrorAction SilentlyContinue) {
        Write-Warning "Windows Terminal is running. It reloads settings.json live; close it first if you have unsaved settings edits."
    }

    $directory = Split-Path -Parent $Target
    New-Item -ItemType Directory -Path $directory -Force | Out-Null

    if (Test-Path -LiteralPath $Target -PathType Leaf) {
        $backup = "$Target.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')"
        Copy-Item -LiteralPath $Target -Destination $backup -Force
        Write-Host "Existing settings backed up to '$backup'."
    }

    [System.IO.File]::WriteAllText(
        $Target,
        $content,
        (New-Object System.Text.UTF8Encoding($false))
    )
    Write-Host "Imported settings to '$Target'." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to import Windows Terminal settings: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
