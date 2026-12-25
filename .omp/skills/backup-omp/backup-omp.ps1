#requires -Version 5.1

# Backs up the OMP user config.yml from ~/.omp/agent into this repo (.omp/agent).

param(
    [string]$Source,
    [string]$Target,
    [switch]$DryRun,
    [switch]$AllowSecrets
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent

if (-not $Source) {
    $Source = Join-Path $HOME ".omp\agent\config.yml"
}

if (-not $Target) {
    $Target = Join-Path $RepoRoot ".omp\agent\config.yml"
}

# Values allowed without `-AllowSecrets`: empty, literal null, env var
# references, or ALL_CAPS env var names.
$SafeSecretValues = @(
    '^\s*$',
    '^null$',
    '^""$',
    "^''$",
    '^\$\{?[A-Za-z_][A-Za-z0-9_]*\}?$',
    '^[A-Z][A-Z0-9_]*$'
)

function Find-SecretLines {
    param([string]$Content)

    $hits = @()
    $lines = $Content -split "`r?`n"

    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*#') {
            continue
        }
        if ($line -match '^[A-Za-z0-9_.-]*(api[-_]?key|token|secret|password)[A-Za-z0-9_.-]*\s*:\s*(.*?)\s*$') {
            $value = $Matches[2]
            $safe = $false
            foreach ($pattern in $SafeSecretValues) {
                if ($value -match $pattern) {
                    $safe = $true
                    break
                }
            }
            if (-not $safe) {
                $hits += "config.yml:$($i + 1): $($line.Trim())"
            }
        }
    }

    if ($Content -match '(sk-|ghp_|github_pat_|xox[baprs]-|AKIA)[A-Za-z0-9_-]{16,}') {
        $hits += "config.yml: contains a token-like literal"
    }

    $hits
}

function Main {
    Write-Host "=== Back up OMP Configuration ===" -ForegroundColor Cyan

    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "OMP config.yml was not found at '$Source'."
    }

    $content = [System.IO.File]::ReadAllText($Source)

    if (-not $AllowSecrets) {
        $secrets = @(Find-SecretLines -Content $content)
        if ($secrets.Count -gt 0) {
            throw "Possible secrets found; backup aborted. Use -AllowSecrets to override.`n$($secrets -join "`n")"
        }
    }

    if ($DryRun) {
        Write-Host "[dry run] Would copy $Source to $Target."
        Write-Host ""
        Write-Host "Dry run completed; no files were written." -ForegroundColor Cyan
        return
    }

    $directory = Split-Path -Parent $Target
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    [System.IO.File]::WriteAllText($Target, $content, (New-Object System.Text.UTF8Encoding($false)))

    Write-Host "backed up  config.yml -> $Target" -ForegroundColor Green
    Write-Host ""
    Write-Host "OMP configuration backed up." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to back up OMP configuration: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
