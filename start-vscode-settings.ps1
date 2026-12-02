#requires -Version 5.1

# Applies the shared VS Code user settings from the remote raw GitHub file to the
# default profile and every named profile.
# https://raw.githubusercontent.com/khangtictoc/Workspace_Setup-GENERAL/main/vscode/config/settings.json

param(
    [string]$Url = "https://raw.githubusercontent.com/khangtictoc/Workspace_Setup-GENERAL/main/vscode/config/settings.json",
    [string]$UserDataDir,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Get-DefaultUserDataDir {
    if ($env:APPDATA) {
        return (Join-Path $env:APPDATA "Code\User")
    }

    if ($PSVersionTable.PSVersion.Major -ge 6 -and $IsMacOS) {
        return (Join-Path $HOME "Library/Application Support/Code/User")
    }

    if ($HOME) {
        return (Join-Path $HOME ".config/Code/User")
    }

    throw "Could not determine the VS Code user directory. Pass -UserDataDir explicitly."
}

function Get-SettingsTargets {
    param(
        [Parameter(Mandatory = $true)]
        [string]$UserDir
    )

    $targets = @(
        [pscustomobject]@{
            Name = "Default"
            Path = Join-Path $UserDir "settings.json"
        }
    )

    $profileRoot = Join-Path $UserDir "profiles"
    if (-not (Test-Path -LiteralPath $profileRoot -PathType Container)) {
        return $targets
    }

    $profileNames = @{}
    $storagePath = Join-Path $UserDir "globalStorage\storage.json"

    if (Test-Path -LiteralPath $storagePath -PathType Leaf) {
        try {
            $storage = Get-Content -LiteralPath $storagePath -Raw | ConvertFrom-Json
            foreach ($entry in @($storage.userDataProfiles)) {
                if ($entry.location) {
                    $profileNames[[string]$entry.location] = [string]$entry.name
                }
            }
        }
        catch {
            Write-Warning "Could not read profile names from '$storagePath': $($_.Exception.Message)"
        }
    }

    foreach ($directory in Get-ChildItem -LiteralPath $profileRoot -Directory) {
        $name = if ($profileNames.ContainsKey($directory.Name)) {
            $profileNames[$directory.Name]
        }
        else {
            $directory.Name
        }

        $targets += [pscustomobject]@{
            Name = $name
            Path = Join-Path $directory.FullName "settings.json"
        }
    }

    return $targets
}

function Get-RemoteContent {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri
    )

    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $attempts = 3
    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        try {
            Write-Host "Downloading settings from $Uri (attempt $attempt/$attempts)..."
            $response = Invoke-WebRequest -Uri $Uri -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop

            if ($response.Content -is [byte[]]) {
                return [System.Text.Encoding]::UTF8.GetString($response.Content)
            }

            return [string]$response.Content
        }
        catch {
            if ($attempt -eq $attempts) {
                throw "Could not download settings from '$Uri': $($_.Exception.Message)"
            }

            Start-Sleep -Seconds (2 * $attempt)
        }
    }
}

function Set-SettingsFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Content
    )

    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $backup = $null
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $backup = "$Path.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')"
        Copy-Item -LiteralPath $Path -Destination $backup -Force
    }

    $temporary = "$Path.tmp-$PID"
    try {
        [System.IO.File]::WriteAllText(
            $temporary,
            $Content,
            (New-Object System.Text.UTF8Encoding($false))
        )
        Move-Item -LiteralPath $temporary -Destination $Path -Force
    }
    finally {
        if (Test-Path -LiteralPath $temporary) {
            Remove-Item -LiteralPath $temporary -Force
        }
    }

    return $backup
}

function Main {
    Write-Host "=== Apply VS Code Settings ===" -ForegroundColor Cyan

    if (-not $UserDataDir) {
        $UserDataDir = Get-DefaultUserDataDir
    }

    if (-not [System.IO.Path]::IsPathRooted($UserDataDir)) {
        $UserDataDir = Join-Path (Get-Location).Path $UserDataDir
    }

    $UserDataDir = [System.IO.Path]::GetFullPath($UserDataDir)

    $targets = @(Get-SettingsTargets -UserDir $UserDataDir)
    $content = Get-RemoteContent -Uri $Url

    if (Get-Process -Name Code -ErrorAction SilentlyContinue) {
        Write-Warning "VS Code is running. It reloads settings.json automatically; close it first if you have unsaved settings edits."
    }

    foreach ($target in $targets) {
        if ($DryRun) {
            Write-Host "[dry run] Would write '$($target.Path)' ($($target.Name))."
            continue
        }

        $backup = Set-SettingsFile -Path $target.Path -Content $content
        if ($backup) {
            Write-Host "Updated '$($target.Path)' ($($target.Name)); previous file backed up to '$backup'." -ForegroundColor Green
        }
        else {
            Write-Host "Created '$($target.Path)' ($($target.Name))." -ForegroundColor Green
        }
    }

    if ($DryRun) {
        Write-Host ""
        Write-Host "Dry run completed; $($targets.Count) target(s) would be written, no files were written." -ForegroundColor Cyan
        return
    }

    Write-Host ""
    Write-Host "VS Code settings applied to $($targets.Count) target(s)." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to apply VS Code settings: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
