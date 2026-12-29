#requires -Version 5.1

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path $PSScriptRoot -Parent
$toolScriptsDirectory = Join-Path $RepoRoot "installation\tools"

$TOOLS = @(
    # --- DEV TOOLS ---
    "aws_cli"
    "az_cli"
    "az_cli_extension"
    "git"
    "gem"
    "fontist"
    "fonts"
    "helm"
    "omp"
    "ohmyposh"
    "fastfetch"
    "gh_cli"
    "k9s"
    "kubectl"
    "kubectl_plugins"
    "nodejs"
    "caveman"
    "notion_cli"
    "terraform"
    "terragrunt"
    "velero_cli"
    "uv"
    "headroom"
    "herdr"
    "ffmpeg"

    # --- DESKTOP TOOLS ---
    "discord"
    # "docker_desktop"  # disabled by default; test separately
    "obs"
    "chrome"
    "steam"
    "telegram"
    "notion"
    "vscode"
    "stremio"
    "treesize"
    "thunderbird"
    "powertoys"
    "vlc"
    "winrar"
    "zalo"
    "qbittorrent"
)

$toolScripts = @{
    aws_cli        = "install_aws_cli.ps1"
    az_cli         = "install_az_cli.ps1"
    az_cli_extension = "install_az_cli_extension.ps1"
    git            = "install_git.ps1"
    gem            = "install_gem.ps1"
    fontist        = "install_fontist.ps1"
    fonts          = "install_fonts.ps1"
    omp            = "install_omp.ps1"
    ohmyposh       = "install_ohmyposh.ps1"
    fastfetch      = "install_fastfetch.ps1"
    gh_cli         = "install_gh_cli.ps1"
    helm           = "install_helm.ps1"
    k9s            = "install_k9s.ps1"
    kubectl        = "install_kubectl.ps1"
    kubectl_plugins = "install_kubectl_plugins.ps1"
    nodejs         = "install_nodejs.ps1"
    caveman        = "install_caveman.ps1"
    notion_cli     = "install_notion_cli.ps1"
    terraform      = "install_terraform.ps1"
    terragrunt     = "install_terragrunt.ps1"
    velero_cli     = "install_velero_cli.ps1"
    uv             = "install_uv.ps1"
    headroom       = "install_headroom.ps1"
    herdr          = "install_herdr.ps1"
    ffmpeg         = "install_ffmpeg.ps1"
    discord        = "install_discord.ps1"
    docker_desktop = "install_docker_desktop.ps1"
    obs            = "install_obs.ps1"
    chrome         = "install_chrome.ps1"
    steam          = "install_steam.ps1"
    telegram       = "install_telegram.ps1"
    notion         = "install_notion.ps1"
    vscode         = "install_vscode.ps1"
    stremio        = "install_stremio.ps1"
    treesize       = "install_treesize.ps1"
    thunderbird    = "install_thunderbird.ps1"
    powertoys      = "install_powertoys.ps1"
    vlc            = "install_vlc.ps1"
    winrar         = "install_winrar.ps1"
    zalo           = "install_zalo.ps1"
    qbittorrent    = "install_qbittorrent.ps1"
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    finally {
        $identity.Dispose()
    }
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

        $toolScript = Join-Path $toolScriptsDirectory $toolScripts[$tool]
        if (-not (Test-Path -LiteralPath $toolScript -PathType Leaf)) {
            throw "Installer script was not found for '$tool': $toolScript"
        }

        Write-Host ""
        Write-Host "=== Installing $tool ===" -ForegroundColor Cyan

        if ($tool -eq "kubectl_plugins" -and -not (Test-IsAdministrator)) {
            Write-Host "Krew requires symlink privileges on Windows. Requesting elevation for kubectl plugins only." -ForegroundColor Yellow
            $powerShell = Join-Path $PSHOME "powershell.exe"
            $logPath = Join-Path $env:TEMP ("kubectl-plugins-" + [guid]::NewGuid().ToString("N") + ".log")
            $toolScriptArgument = $toolScript.Replace("'", "''")
            $logPathArgument = $logPath.Replace("'", "''")
            $command = @(
                "`$ErrorActionPreference = 'Continue'"
                "`$transcriptStarted = `$false"
                "`$installerExitCode = 0"
                "try {"
                "    Start-Transcript -Path '$logPathArgument' -Force | Out-Null"
                "    `$transcriptStarted = `$true"
                "    & '$toolScriptArgument'"
                "    if (`$LASTEXITCODE -ne 0) { `$installerExitCode = `$LASTEXITCODE }"
                "}"
                "catch {"
                "    Write-Error (`$_ | Out-String)"
                "    `$installerExitCode = 1"
                "}"
                "finally {"
                "    if (`$transcriptStarted) { Stop-Transcript | Out-Null }"
                "}"
                "exit `$installerExitCode"
            ) -join [Environment]::NewLine
            $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
            $arguments = "-NoLogo -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encodedCommand"

            try {
                $elevatedProcess = Start-Process `
                    -FilePath $powerShell `
                    -ArgumentList $arguments `
                    -Verb RunAs `
                    -Wait `
                    -PassThru `
                    -ErrorAction Stop
            }
            catch {
                throw "Could not start the elevated kubectl plugin installer. Approve the UAC prompt. Details: $($_.Exception.Message)"
            }

            if (Test-Path -LiteralPath $logPath -PathType Leaf) {
                Get-Content -LiteralPath $logPath | ForEach-Object { Write-Host $_ }
            }

            if ($elevatedProcess.ExitCode -ne 0) {
                throw "Elevated kubectl plugin installer returned exit code $($elevatedProcess.ExitCode). Captured output is above and remains in '$logPath'."
            }

            Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
            $global:LASTEXITCODE = 0
        }
        else {
            & $toolScript
            if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
                throw "Installer for '$tool' returned exit code $LASTEXITCODE."
            }
        }
    }

    Write-Host ""
    Write-Host "Windows tools setup completed." -ForegroundColor Green
}

try {
    Main
}
catch {
    Write-Error "Windows tools setup failed: $($_.Exception.Message)"
    exit 1
}
