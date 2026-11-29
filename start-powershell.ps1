#requires -Version 5.1

$ErrorActionPreference = "Stop"

function Main {
    Write-Host "=== Start Windows PowerShell Setup ===" -ForegroundColor Cyan
    Write-Host "This setup installs selected Windows tools, configures Oh My Posh, and imports compatible Linux aliases."
    Write-Host "Run start-fonts.ps1 separately to install fonts."
    Write-Host ""

    $confirmation = Read-Host "Continue? (y/N)"
    if ($confirmation -notmatch '^[Yy]$') {
        Write-Host "Setup cancelled."
        return
    }

    $ohMyPoshInstaller = Join-Path $PSScriptRoot "start-omposh.ps1"
    $aliasImporter = Join-Path $PSScriptRoot "windows-script\import-linux-aliases.ps1"
    $aliasRoot = Join-Path `
        (Split-Path -Parent $PSScriptRoot) `
        "1.1 Productive Workspace\linux\alias"
    $toolInstaller = Join-Path $PSScriptRoot "windows-tool\install.ps1"

    foreach ($requiredPath in @($ohMyPoshInstaller, $aliasImporter, $toolInstaller)) {
        if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
            throw "Required setup script was not found: $requiredPath"
        }
    }

    Write-Host ""
    Write-Host "=== Installing selected Windows tools ===" -ForegroundColor Cyan
    $arguments = "-NoLogo -NoProfile -ExecutionPolicy Bypass -File `"$toolInstaller`""
    $process = Start-Process `
        -FilePath "powershell.exe" `
        -ArgumentList $arguments `
        -Wait `
        -PassThru `
        -NoNewWindow `
        -ErrorAction Stop

    if ($process.ExitCode -ne 0) {
        throw "Windows tool installation failed with exit code $($process.ExitCode)."
    }

    Write-Host ""
    Write-Host "=== Installing Oh My Posh and configuring the PowerShell profile ===" -ForegroundColor Cyan
    & $ohMyPoshInstaller
    if (-not $?) {
        throw "Oh My Posh setup failed."
    }

    Write-Host ""
    Write-Host "=== Importing compatible aliases ===" -ForegroundColor Cyan
    & $aliasImporter -AliasRoot $aliasRoot
    if (-not $?) {
        throw "Linux alias import failed."
    }

    Write-Host ""
    Write-Host "Windows PowerShell setup completed. Restart PowerShell to load profile changes." -ForegroundColor Green
}

try {
    Main
}
catch {
    Write-Error "Windows PowerShell setup failed: $($_.Exception.Message)"
    exit 1
}