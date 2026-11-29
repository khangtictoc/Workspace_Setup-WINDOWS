#requires -Version 5.1

$ErrorActionPreference = "Stop"
$scriptDirectory = $PSScriptRoot

$TOOLS = @(
    "aws_cli"
    "az_cli"
    "git"
    "helm"
    "k9s"
    "kubectl"
    "kubectl_plugins"
    "nodejs"
    "terraform"
    "terragrunt"
    "velero_cli"
)

$toolScripts = @{
    aws_cli        = "install_aws_cli.ps1"
    az_cli         = "install_az_cli.ps1"
    git            = "install_git.ps1"
    helm           = "install_helm.ps1"
    k9s            = "install_k9s.ps1"
    kubectl        = "install_kubectl.ps1"
    kubectl_plugins = "install_kubectl_plugins.ps1"
    nodejs         = "install_nodejs.ps1"
    terraform      = "install_terraform.ps1"
    terragrunt     = "install_terragrunt.ps1"
    velero_cli     = "install_velero_cli.ps1"
}

function Main {
    Write-Host "=== Start Windows Tools Setup ===" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Selected tools: $($TOOLS -join ', ')"
    Write-Host "PowerShell: $($PSVersionTable.PSVersion)"
    Write-Host ""

    $confirmation = Read-Host "Continue with these setup values? (y/N)"
    if ($confirmation -notmatch '^[Yy]$') {
        Write-Host "Setup cancelled."
        return
    }

    foreach ($tool in $TOOLS) {
        if (-not $toolScripts.ContainsKey($tool)) {
            throw "Unknown tool '$tool'. Check the TOOLS array."
        }

        $toolScript = Join-Path (Join-Path $scriptDirectory "tools") $toolScripts[$tool]
        if (-not (Test-Path -LiteralPath $toolScript -PathType Leaf)) {
            throw "Installer script was not found for '$tool': $toolScript"
        }

        Write-Host ""
        Write-Host "=== Installing $tool ===" -ForegroundColor Cyan
        & $toolScript
        if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
            throw "Installer for '$tool' returned exit code $LASTEXITCODE."
        }
    }

    Write-Host ""
    Write-Host "=== Configuring PowerShell and Oh My Posh ===" -ForegroundColor Cyan
    & (Join-Path $scriptDirectory "configure-powershell.ps1")
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        throw "PowerShell configuration returned exit code $LASTEXITCODE."
    }

    Write-Host ""
    Write-Host "Windows tools setup completed. Restart PowerShell to load profile changes." -ForegroundColor Green
}

try {
    Main
}
catch {
    Write-Error "Windows tools setup failed: $($_.Exception.Message)"
    exit 1
}
