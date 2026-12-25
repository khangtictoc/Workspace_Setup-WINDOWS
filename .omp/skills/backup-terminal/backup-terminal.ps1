#requires -Version 5.1

# Backs up the Windows Terminal settings.json from its LocalState directory to
# this repo and to the Workspace GENERAL repo.

param(
    [string]$Source,
    [string]$BootstrapTarget,
    [string]$WorkspaceTarget,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent

if (-not $Source) {
    $Source = Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
}

if (-not $BootstrapTarget) {
    $BootstrapTarget = Join-Path $RepoRoot "configuration\Window Terminal Settings\settings.json"
}

if (-not $WorkspaceTarget) {
    $workspaceRoot = Join-Path (Split-Path $RepoRoot -Parent) "6. Workspace GENERAL"
    $WorkspaceTarget = Join-Path $workspaceRoot "windows-terminal\config\settings.json"
}

function Main {
    Write-Host "=== Backup Windows Terminal Settings ===" -ForegroundColor Cyan

    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "Windows Terminal settings.json was not found at '$Source'."
    }

    $content = [System.IO.File]::ReadAllText($Source)
    $targets = @($BootstrapTarget, $WorkspaceTarget)

    foreach ($target in $targets) {
        if ($DryRun) {
            Write-Host "[dry run] Would write $($content.Length) characters to '$target'."
            continue
        }

        $directory = Split-Path -Parent $target
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        [System.IO.File]::WriteAllText(
            $target,
            $content,
            (New-Object System.Text.UTF8Encoding($false))
        )
        Write-Host "Backed up to '$target'." -ForegroundColor Green
    }

    if ($DryRun) {
        Write-Host ""
        Write-Host "Dry run completed; no files were written." -ForegroundColor Cyan
        return
    }

    Write-Host ""
    Write-Host "Windows Terminal settings backed up to $($targets.Count) location(s)." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to back up Windows Terminal settings: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
