#requires -Version 5.1

function Get-WinGetPackageVersion {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId
    )

    $versionKeys = @{
        "Amazon.AWSCLI"       = "AWS_CLI"
        "Microsoft.AzureCLI"  = "AZ_CLI"
        "Git.Git"             = "GIT"
        "GitHub.cli"          = "GH_CLI"
        "Helm.Helm"           = "HELM"
        "Derailed.k9s"        = "K9S"
        "Kubernetes.kubectl"  = "KUBECTL"
        "OpenJS.NodeJS.LTS"   = "NODEJS"
        "Notion.ntn"           = "NOTION_CLI"
        "Hashicorp.Terraform" = "TERRAFORM"
        "Gruntwork.Terragrunt" = "TERRAGRUNT"
        "JanDeDobbeleer.OhMyPosh" = "OH_MY_POSH"
        "junegunn.fzf"           = "FZF"
        "RubyInstallerTeam.Ruby.3.4" = "RUBY"
        "astral-sh.uv"          = "UV"
        "Fastfetch-cli.Fastfetch" = "FASTFETCH"
        "Gyan.FFmpeg"             = "FFMPEG"
        "Discord.Discord"         = "DISCORD"
        "Docker.DockerDesktop"    = "DOCKER_DESKTOP"
        "OBSProject.OBSStudio"    = "OBS"
        "Google.Chrome"           = "CHROME"
        "Valve.Steam"             = "STEAM"
        "Telegram.TelegramDesktop" = "TELEGRAM"
        "Notion.Notion"           = "NOTION"
        "Microsoft.VisualStudioCode" = "VSCODE"
        "Stremio.Stremio"         = "STREMIO"
        "JAMSoftware.TreeSize.Free" = "TREESIZE"
        "Mozilla.Thunderbird"     = "THUNDERBIRD"
        "Microsoft.PowerToys"     = "POWERTOYS"
        "VideoLAN.VLC"            = "VLC"
        "RARLab.WinRAR"           = "WINRAR"
        "VNGCorp.Zalo"            = "ZALO"
        "qBittorrent.qBittorrent" = "QBITTORRENT"
    }

    if (-not $versionKeys.ContainsKey($PackageId)) {
        throw "No tool_versions.txt key is mapped for winget package '$PackageId'."
    }

    $versionFile = Join-Path (Split-Path -Parent $PSScriptRoot) "tool_versions.txt"
    if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
        throw "Tool version file was not found: $versionFile"
    }

    $configuredVersions = @{}
    foreach ($line in Get-Content -LiteralPath $versionFile -ErrorAction Stop) {
        if ([string]::IsNullOrWhiteSpace($line) -or $line -match '^\s*#') {
            continue
        }

        if ($line -notmatch '^\s*([A-Z][A-Z0-9_]*)\s*=\s*(?:"([^"]*)"|''([^'']*)'')\s*(?:#.*)?$') {
            throw "Invalid entry in ${versionFile}: $line. Use KEY=`"version`" or KEY=`"`"."
        }

        $key = $Matches[1]
        if ($configuredVersions.ContainsKey($key)) {
            throw "Duplicate tool version key '$key' in $versionFile."
        }

        if ($versionKeys.Values -notcontains $key) {
            throw "Unknown tool version key '$key' in $versionFile."
        }

        if ($Matches[2] -ne $null) {
            $configuredVersions[$key] = $Matches[2]
        }
        else {
            $configuredVersions[$key] = $Matches[3]
        }
    }

    $versionKey = $versionKeys[$PackageId]
    if (-not $configuredVersions.ContainsKey($versionKey)) {
        Write-Warning "$versionKey is not defined in tool_versions.txt; winget will install the latest version."
        return $null
    }

    return $configuredVersions[$versionKey]
}

function Install-WinGetPackage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PackageId,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
    if (-not $winget) {
        throw "winget is required to install $Name. Install or update App Installer from the Microsoft Store, then rerun this script."
    }

    $version = Get-WinGetPackageVersion -PackageId $PackageId
    $wingetArguments = @(
        "install"
        "--id"
        $PackageId
        "--exact"
        "--source"
        "winget"
        "--accept-source-agreements"
        "--accept-package-agreements"
        "--disable-interactivity"
    )

    if ([string]::IsNullOrWhiteSpace($version)) {
        Write-Host "Installing latest $Name with winget..."
    }
    else {
        Write-Host "Installing $Name $version with winget..."
        $wingetArguments += @("--version", $version)
    }

    & $winget.Source @wingetArguments

    if ($LASTEXITCODE -ne 0) {
        if ($LASTEXITCODE -eq -1978335189) {
            Update-ProcessPath
            Write-Warning "$Name is already installed. No available upgrade."
            $global:LASTEXITCODE = 0
            return
        }

        throw "winget failed to install $Name (package '$PackageId', exit code $LASTEXITCODE)."
    }

    Update-ProcessPath
    Write-Host "$Name installation completed." -ForegroundColor Green
}

function Update-ProcessPath {
    $processEntries = @($env:Path -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $persistedEntries = @(
        [Environment]::GetEnvironmentVariable("Path", "Machine")
        [Environment]::GetEnvironmentVariable("Path", "User")
    )

    foreach ($entry in $persistedEntries) {
        foreach ($pathEntry in ($entry -split ';')) {
            if ([string]::IsNullOrWhiteSpace($pathEntry)) {
                continue
            }

            $normalizedPath = $pathEntry.Trim().TrimEnd('\')
            $exists = $false
            foreach ($processEntry in $processEntries) {
                if ([string]::Equals(
                    $processEntry.Trim().TrimEnd('\'),
                    $normalizedPath,
                    [StringComparison]::OrdinalIgnoreCase
                )) {
                    $exists = $true
                    break
                }
            }

            if (-not $exists) {
                $processEntries += $pathEntry.Trim()
            }
        }
    }

    $env:Path = $processEntries -join ';'
}

function Add-UserPathEntry {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $normalizedPath = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $userEntries = @($userPath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $alreadyPresent = $false

    foreach ($entry in $userEntries) {
        if ([string]::Equals(
            $entry.Trim().TrimEnd('\'),
            $normalizedPath,
            [StringComparison]::OrdinalIgnoreCase
        )) {
            $alreadyPresent = $true
            break
        }
    }

    if (-not $alreadyPresent) {
        if ([string]::IsNullOrWhiteSpace($userPath)) {
            $userPath = $Path
        }
        else {
            $userPath = "$userPath;$Path"
        }
        [Environment]::SetEnvironmentVariable("Path", $userPath, "User")
    }

    if (-not ($env:Path -split ';' | Where-Object {
        [string]::Equals(
            $_.Trim().TrimEnd('\'),
            $normalizedPath,
            [StringComparison]::OrdinalIgnoreCase
        )
    })) {
        $env:Path = "$env:Path;$Path"
    }
}
