#requires -Version 5.1

$ErrorActionPreference = "Stop"

$AZ_CLI_EXTENSIONS = @(
    "azure-devops"
)

$az = Get-Command az -ErrorAction SilentlyContinue
if (-not $az) {
    throw "Azure CLI was not found. Install az_cli before az_cli_extension."
}

$installedExtensionsJson = & $az.Source extension list --output json
if ($LASTEXITCODE -ne 0) {
    throw "Failed to list installed Azure CLI extensions (exit code $LASTEXITCODE)."
}

try {
    $installedExtensions = @($installedExtensionsJson | ConvertFrom-Json -ErrorAction Stop)
}
catch {
    throw "Azure CLI returned invalid JSON while listing extensions: $($_.Exception.Message)"
}

foreach ($extension in $AZ_CLI_EXTENSIONS) {
    if ([string]::IsNullOrWhiteSpace($extension)) {
        continue
    }

    $isInstalled = $installedExtensions |
        Where-Object { $_.name -eq $extension } |
        Select-Object -First 1

    if ($isInstalled) {
        Write-Host "Azure CLI extension '$extension' is already installed; skipping." -ForegroundColor Yellow
        continue
    }

    Write-Host "Installing Azure CLI extension '$extension'..."
    & $az.Source extension add --name $extension
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to install Azure CLI extension '$extension' (exit code $LASTEXITCODE)."
    }

    Write-Host "Installed Azure CLI extension '$extension'." -ForegroundColor Green
}
