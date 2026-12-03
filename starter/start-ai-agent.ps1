$RepoRoot = Split-Path $PSScriptRoot -Parent

# OMP Configuration

function Configure-Omp {
    $configScript = Join-Path $RepoRoot "script\omp-config.ps1"

    if (-not (Test-Path -LiteralPath $configScript -PathType Leaf)) {
        throw "OMP configuration script was not found: $configScript"
    }

    & $configScript
    if ($LASTEXITCODE -ne 0) {
        throw "OMP configuration failed with exit code $LASTEXITCODE."
    }
}

# Model Configuration

function Copy-ModelConfiguration {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) {
        throw "Source model configuration was not found: $SourcePath"
    }

    if (Test-Path -LiteralPath $DestinationPath) {
        $answer = Read-Host "Model configuration already exists. Overwrite it? (Y/N)"
        if ($answer -notmatch '^[Yy]') {
            Write-Host "Configuration was kept."
            return
        }
    }

    $destinationDirectory = Split-Path -Parent $DestinationPath
    New-Item -ItemType Directory -Force -Path $destinationDirectory -ErrorAction Stop | Out-Null

    Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -Force -ErrorAction Stop

    Write-Host "Model configuration has been updated!"
}

function Main {
    Write-Host "=== Start AI Agent Set up ===" -ForegroundColor Cyan

    $source = Join-Path $RepoRoot ".omp\agent\models.yaml"
    $destination = Join-Path $HOME ".omp\agent\models.yml"

    try {
        Configure-Omp
        Copy-ModelConfiguration `
            -SourcePath $source `
            -DestinationPath $destination
    }
    catch {
        Write-Error "Failed to update OMP configuration: $($_.Exception.Message)"
        exit 1
    }
}

Main
