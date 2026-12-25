#requires -Version 5.1

# Restores the OMP user configuration snapshot (.omp/agent) into ~/.omp/agent.

param(
    [string]$Destination,
    [switch]$Force,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path $PSScriptRoot -Parent

$Source = Join-Path $RepoRoot ".omp\agent"

if (-not $Destination) {
    $Destination = Join-Path $HOME ".omp\agent"
}

function Get-RelativeFiles {
    param([string]$Root)

    $files = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force)
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($Root.Length)
        if ($relative.StartsWith('\') -or $relative.StartsWith('/')) {
            $relative = $relative.Substring(1)
        }
        $relative
    }
}

function Main {
    Write-Host "=== Start AI Agent Set up ===" -ForegroundColor Cyan

    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "OMP configuration snapshot was not found at '$Source'."
    }

    $relativeFiles = @(Get-RelativeFiles -Root $Source)
    if ($relativeFiles.Count -eq 0) {
        throw "OMP configuration snapshot is empty: $Source"
    }

    $conflicts = @($relativeFiles | Where-Object { Test-Path -LiteralPath (Join-Path $Destination $_) -PathType Leaf })
    if (($conflicts.Count -gt 0) -and -not $Force -and -not $DryRun) {
        $answer = Read-Host "OMP configuration already exists. Overwrite it? (Y/N)"
        if ($answer -notmatch '^[Yy]') {
            Write-Host "Configuration was kept."
            return
        }
    }

    foreach ($relative in $relativeFiles) {
        $from = Join-Path $Source $relative
        $to = Join-Path $Destination $relative
        if ($DryRun) {
            Write-Host "[dry run] Would copy $relative to '$to'."
            continue
        }
        $directory = Split-Path -Parent $to
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Copy-Item -LiteralPath $from -Destination $to -Force
        Write-Host "Copied $relative." -ForegroundColor Green
    }

    if ($DryRun) {
        Write-Host ""
        Write-Host "Dry run completed; no files were copied." -ForegroundColor Cyan
        return
    }

    Write-Host ""
    Write-Host "OMP configuration has been updated!" -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Error "Failed to update OMP configuration: $($_.Exception.Message)"
    exit 1
}
