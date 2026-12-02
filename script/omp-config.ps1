#requires -Version 5.1

# OMP Theme Configuration

$ErrorActionPreference = "Stop"

$ThemeName = "dark-poimandres"
$ThemeKeys = @("theme.dark", "theme.light")

function Test-OmpInstalled {
    if (-not (Get-Command omp -ErrorAction SilentlyContinue)) {
        throw "The 'omp' command was not found. Install Oh My Pi before configuring it."
    }
}

function Get-OmpConfigValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Key
    )

    $value = (& omp config get $Key 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to read omp setting '$Key'."
    }

    return $value
}

function Set-OmpConfigValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Key,

        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    & omp config set $Key $Value
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to set omp setting '$Key' to '$Value'."
    }
}

function Set-OmpTheme {
    foreach ($key in $ThemeKeys) {
        if ((Get-OmpConfigValue -Key $key) -eq $ThemeName) {
            Write-Host "omp $key already uses '$ThemeName'."
            continue
        }

        Set-OmpConfigValue -Key $key -Value $ThemeName

        $applied = Get-OmpConfigValue -Key $key
        if ($applied -ne $ThemeName) {
            throw "omp $key is '$applied' after setting it to '$ThemeName'."
        }
    }
}

function Main {
    Write-Host "=== Start OMP Configuration ===" -ForegroundColor Cyan

    Test-OmpInstalled
    Set-OmpTheme

    Write-Host "Oh My Pi will start with the '$ThemeName' theme." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to configure the omp theme: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
