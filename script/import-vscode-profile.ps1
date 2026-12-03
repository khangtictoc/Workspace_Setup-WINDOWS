#requires -Version 5.1

# Imports a VS Code profile from a GitHub gist exported in VS Code's native .code-profile format.
# https://gist.github.com/khangtictoc/b647ab8c220c5d39f23f41737a7ea8f1

param(
    [string]$GistId = "b647ab8c220c5d39f23f41737a7ea8f1",
    [string]$FileName = "VSCode Window Profile",
    [string]$ProfileName,
    [string]$UserDataDir,
    [switch]$SkipExtensions,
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

function Get-Profiles {
    param(
        [Parameter(Mandatory = $true)]
        [string]$UserDir
    )

    $profileRoot = Join-Path $UserDir "profiles"
    if (-not (Test-Path -LiteralPath $profileRoot -PathType Container)) {
        return @()
    }

    $names = @{}
    $storagePath = Join-Path $UserDir "globalStorage\storage.json"

    if (Test-Path -LiteralPath $storagePath -PathType Leaf) {
        try {
            $storage = Get-Content -LiteralPath $storagePath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($entry in @($storage.userDataProfiles)) {
                if ($entry.location) {
                    $names[[string]$entry.location] = [string]$entry.name
                }
            }
        }
        catch {
            Write-Warning "Could not read profile names from '$storagePath': $($_.Exception.Message)"
        }
    }

    $profiles = foreach ($directory in Get-ChildItem -LiteralPath $profileRoot -Directory) {
        [pscustomobject]@{
            Location = $directory.Name
            Name     = if ($names.ContainsKey($directory.Name)) { $names[$directory.Name] } else { $directory.Name }
            Path     = $directory.FullName
        }
    }

    return @($profiles)
}

function Write-TextFile {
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

    [System.IO.File]::WriteAllText(
        $Path,
        $Content,
        (New-Object System.Text.UTF8Encoding($false))
    )
}

function Add-ProfileRegistration {
    param(
        [Parameter(Mandatory = $true)]
        [string]$UserDir,

        [Parameter(Mandatory = $true)]
        [string]$Location,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $storagePath = Join-Path $UserDir "globalStorage\storage.json"
    $entry = [ordered]@{
        location        = $Location
        name            = $Name
        useDefaultFlags = [ordered]@{}
    }

    if (Test-Path -LiteralPath $storagePath -PathType Leaf) {
        $storage = Get-Content -LiteralPath $storagePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $profiles = @($storage.userDataProfiles) + $entry
        $storage | Add-Member -NotePropertyName userDataProfiles -NotePropertyValue $profiles -Force
    }
    else {
        $storage = [ordered]@{
            userDataProfiles = @($entry)
        }
    }

    Write-TextFile -Path $storagePath -Content (ConvertTo-Json -InputObject $storage -Depth 100)
}

function Get-GistFileContent {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id,

        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $cacheBuster = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $gist = Invoke-RestMethod `
        -Uri "https://api.github.com/gists/${Id}?cb=$cacheBuster" `
        -Headers @{
            Accept         = "application/vnd.github+json"
            "User-Agent"   = "AI-Bootstrap"
            "Cache-Control" = "no-cache"
        } `
        -TimeoutSec 30

    $file = $gist.files.PSObject.Properties[$Name]
    if (-not $file) {
        $available = @($gist.files.PSObject.Properties.Name) -join ", "
        throw "Gist '$Id' has no file '$Name'. Available files: $available."
    }

    if ($file.Value.truncated) {
        throw "Gist file '$Name' is truncated by the GitHub API; fetch its raw_url instead."
    }

    return [string]$file.Value.content
}

function Main {
    Write-Host "=== Import VS Code Profile ===" -ForegroundColor Cyan

    if (-not $UserDataDir) {
        $UserDataDir = Get-DefaultUserDataDir
    }

    if (-not [System.IO.Path]::IsPathRooted($UserDataDir)) {
        $UserDataDir = Join-Path (Get-Location).Path $UserDataDir
    }

    $UserDataDir = [System.IO.Path]::GetFullPath($UserDataDir)
    $liveUserDataDir = [System.IO.Path]::GetFullPath((Get-DefaultUserDataDir))

    $content = Get-GistFileContent -Id $GistId -Name $FileName
    $template = $content | ConvertFrom-Json

    $targetName = if ($ProfileName) { $ProfileName } elseif ($template.name) { [string]$template.name } else { "Imported Profile" }

    $settings = $null
    if ($template.settings) {
        $settings = ($template.settings | ConvertFrom-Json).settings
    }

    $keybindings = $null
    if ($template.keybindings) {
        $keybindings = ($template.keybindings | ConvertFrom-Json).keybindings
    }

    $tasks = $null
    if ($template.tasks) {
        $tasks = ($template.tasks | ConvertFrom-Json).tasks
    }

    $snippets = $null
    if ($template.snippets) {
        $snippets = ($template.snippets | ConvertFrom-Json).snippets
    }

    $extensions = @()
    if ($template.extensions) {
        foreach ($extension in ($template.extensions | ConvertFrom-Json)) {
            $extensions += $extension
        }
    }

    $existing = @(Get-Profiles -UserDir $UserDataDir | Where-Object { $_.Name -eq $targetName })
    if ($existing.Count -gt 0) {
        $profileLocation = $existing[0].Location
        $profilePath = $existing[0].Path
        Write-Host "Using existing profile '$targetName' ($profileLocation)."
    }
    else {
        if (-not $DryRun -and ($UserDataDir -eq $liveUserDataDir) -and (Get-Process -Name Code -ErrorAction SilentlyContinue)) {
            throw "Close VS Code before creating profile '$targetName'; VS Code rewrites the profile registry while running."
        }

        $profileLocation = [guid]::NewGuid().ToString("N").Substring(0, 8)
        $profilePath = Join-Path (Join-Path $UserDataDir "profiles") $profileLocation
        Write-Host "Creating profile '$targetName' ($profileLocation)."
    }

    $snippetCount = if ($snippets) { @($snippets.PSObject.Properties).Count } else { 0 }

    Write-Host "Profile payload: settings=$($null -ne $settings), keybindings=$($null -ne $keybindings), tasks=$($null -ne $tasks), snippets=$snippetCount, extensions=$($extensions.Count)."

    if ($DryRun) {
        Write-Host "[dry run] Would write to '$profilePath' and install $($extensions.Count) extension(s)."
        return
    }

    if ($existing.Count -eq 0) {
        New-Item -ItemType Directory -Path $profilePath -Force | Out-Null
        Add-ProfileRegistration -UserDir $UserDataDir -Location $profileLocation -Name $targetName
    }

    if ($null -ne $settings) {
        Write-TextFile -Path (Join-Path $profilePath "settings.json") -Content $settings
    }

    if ($null -ne $keybindings) {
        Write-TextFile -Path (Join-Path $profilePath "keybindings.json") -Content $keybindings
    }

    if ($null -ne $tasks) {
        Write-TextFile -Path (Join-Path $profilePath "tasks.json") -Content $tasks
    }

    if ($snippets) {
        foreach ($property in $snippets.PSObject.Properties) {
            $safeName = [System.IO.Path]::GetFileName($property.Name)
            if ($safeName -ne $property.Name) {
                Write-Warning "Skipping snippet '$($property.Name)' because it escapes the snippets folder."
                continue
            }

            Write-TextFile -Path (Join-Path (Join-Path $profilePath "snippets") $safeName) -Content ([string]$property.Value)
        }
    }

    $failedExtensions = @()

    if (-not $SkipExtensions -and $extensions.Count -gt 0) {
        if (-not (Get-Command code -ErrorAction SilentlyContinue)) {
            throw "The 'code' command was not found on PATH; cannot install extensions. Re-run with -SkipExtensions to skip them."
        }

        Write-Host "Installing $($extensions.Count) extension(s)..."
        foreach ($extension in $extensions) {
            $extensionId = $null
            if ($extension.identifier -and $extension.identifier.id) {
                $extensionId = [string]$extension.identifier.id
            }
            elseif ($extension.id) {
                $extensionId = [string]$extension.id
            }

            if (-not $extensionId) {
                continue
            }

            Write-Host "  $extensionId"
            & code --profile $targetName --install-extension $extensionId --force
            if ($LASTEXITCODE -ne 0) {
                $failedExtensions += $extensionId
            }
        }
    }

    Write-Host ""
    Write-Host "Imported profile '$targetName' into '$profilePath'." -ForegroundColor Green

    if ($failedExtensions.Count -gt 0) {
        Write-Warning "Failed to install $($failedExtensions.Count) extension(s): $($failedExtensions -join ', ')"
    }

    Write-Host "Start VS Code and select the '$targetName' profile." -ForegroundColor Cyan
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to import the VS Code profile: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
