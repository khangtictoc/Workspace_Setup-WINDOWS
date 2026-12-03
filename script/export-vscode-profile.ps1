#requires -Version 5.1

# Exports a VS Code profile to a GitHub gist using VS Code's native .code-profile format.
# https://gist.github.com/khangtictoc/b647ab8c220c5d39f23f41737a7ea8f1

param(
    [string]$GistId = "b647ab8c220c5d39f23f41737a7ea8f1",
    [string]$FileName = "VSCode Window Profile",
    [string]$ProfileName,
    [string]$UserDataDir,
    [string]$Token,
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

function Get-PlatformNumber {
    if ($env:APPDATA) {
        return 3
    }

    if ($PSVersionTable.PSVersion.Major -ge 6 -and $IsMacOS) {
        return 1
    }

    return 2
}

function Read-TextFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Get-ProfileTemplate {
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Profile
    )

    $template = [ordered]@{ name = $Profile.Name }

    $settings = Read-TextFile -Path (Join-Path $Profile.Path "settings.json")
    if ($null -ne $settings) {
        $template.settings = ConvertTo-Json -InputObject ([ordered]@{ settings = $settings }) -Compress -Depth 3
    }

    $keybindings = Read-TextFile -Path (Join-Path $Profile.Path "keybindings.json")
    if ($null -ne $keybindings) {
        $template.keybindings = ConvertTo-Json -InputObject ([ordered]@{
                keybindings = $keybindings
                platform    = (Get-PlatformNumber)
            }) -Compress -Depth 3
    }

    $tasks = Read-TextFile -Path (Join-Path $Profile.Path "tasks.json")
    if ($null -ne $tasks) {
        $template.tasks = ConvertTo-Json -InputObject ([ordered]@{ tasks = $tasks }) -Compress -Depth 3
    }

    $snippetsPath = Join-Path $Profile.Path "snippets"
    if (Test-Path -LiteralPath $snippetsPath -PathType Container) {
        $snippets = [ordered]@{}
        foreach ($snippetFile in Get-ChildItem -LiteralPath $snippetsPath -File) {
            $snippets[$snippetFile.Name] = Read-TextFile -Path $snippetFile.FullName
        }

        if ($snippets.Count -gt 0) {
            $template.snippets = ConvertTo-Json -InputObject ([ordered]@{ snippets = $snippets }) -Compress -Depth 4
        }
    }

    $extensionsPath = Join-Path $Profile.Path "extensions.json"
    if (Test-Path -LiteralPath $extensionsPath -PathType Leaf) {
        $installed = [System.IO.File]::ReadAllText($extensionsPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        if (-not $installed) {
            return $template
        }

        $exported = foreach ($extension in $installed) {
            $identifier = [ordered]@{ id = $extension.identifier.id }
            if ($extension.identifier.uuid) {
                $identifier.uuid = $extension.identifier.uuid
            }

            [ordered]@{
                identifier       = $identifier
                displayName      = $extension.displayName
                disabled         = $false
                applicationScoped = $false
            }
        }

        $template.extensions = ConvertTo-Json -InputObject @($exported) -Compress -Depth 5
    }

    return $template
}

function Get-Gist {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id
    )

    $cacheBuster = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    return Invoke-RestMethod `
        -Uri "https://api.github.com/gists/${Id}?cb=$cacheBuster" `
        -Headers @{
            Accept         = "application/vnd.github+json"
            "User-Agent"   = "AI-Bootstrap"
            "Cache-Control" = "no-cache"
        } `
        -TimeoutSec 30
}

function Resolve-Token {
    if ($Token) {
        return $Token
    }

    if ($env:GITHUB_TOKEN) {
        return $env:GITHUB_TOKEN
    }

    if (Get-Command gh -ErrorAction SilentlyContinue) {
        $ghToken = (& gh auth token 2>$null | Select-Object -First 1)
        if ($ghToken) {
            return ([string]$ghToken).Trim()
        }
    }

    throw "No GitHub token found. Set GITHUB_TOKEN or run 'gh auth login' (needs the gist scope)."
}

function Save-GistFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Id,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [string]$Content,

        [Parameter(Mandatory = $true)]
        [string]$AccessToken
    )

    $payload = [ordered]@{
        files = [ordered]@{
            $Name = [ordered]@{ content = $Content }
        }
    }

    $body = ConvertTo-Json -InputObject $payload -Compress -Depth 5
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)

    return Invoke-RestMethod `
        -Method Patch `
        -Uri "https://api.github.com/gists/$Id" `
        -Headers @{
            Authorization  = "Bearer $AccessToken"
            Accept         = "application/vnd.github+json"
            "User-Agent"   = "AI-Bootstrap"
        } `
        -ContentType "application/json; charset=utf-8" `
        -Body $bytes `
        -TimeoutSec 60
}

function Main {
    Write-Host "=== Export VS Code Profile ===" -ForegroundColor Cyan

    if (-not $UserDataDir) {
        $UserDataDir = Get-DefaultUserDataDir
    }

    if (-not [System.IO.Path]::IsPathRooted($UserDataDir)) {
        $UserDataDir = Join-Path (Get-Location).Path $UserDataDir
    }

    $UserDataDir = [System.IO.Path]::GetFullPath($UserDataDir)

    $profiles = @(Get-Profiles -UserDir $UserDataDir)
    if ($profiles.Count -eq 0) {
        throw "No named VS Code profiles found under '$UserDataDir'. Pass -UserDataDir or create a profile in VS Code."
    }

    if ($ProfileName) {
        $selected = @($profiles | Where-Object { $_.Name -eq $ProfileName })
        if ($selected.Count -eq 0) {
            throw "VS Code profile '$ProfileName' was not found. Available profiles: $($profiles.Name -join ', ')."
        }
        $profile = $selected[0]
    }
    elseif ($profiles.Count -eq 1) {
        $profile = $profiles[0]
    }
    else {
        throw "Multiple profiles found ($($profiles.Name -join ', ')). Pass -ProfileName."
    }

    Write-Host "Exporting profile '$($profile.Name)' from '$($profile.Path)'..."

    $template = Get-ProfileTemplate -Profile $profile

    $existing = Get-Gist -Id $GistId
    $existingFile = $existing.files.PSObject.Properties[$FileName]
    if ($existingFile -and $existingFile.Value.content) {
        try {
            $previous = $existingFile.Value.content | ConvertFrom-Json
            if ($previous.globalState) {
                $template.globalState = [string]$previous.globalState
                Write-Host "Keeping the existing globalState from the gist."
            }
        }
        catch {
            Write-Warning "Could not parse the existing gist content; globalState will be omitted."
        }
    }

    $json = ConvertTo-Json -InputObject $template -Compress -Depth 10
    Write-Host "Profile payload: $($json.Length) characters, $($template.Keys.Count) fields."

    if ($DryRun) {
        Write-Host "[dry run] Would write '$FileName' in gist $GistId."
        return
    }

    $accessToken = Resolve-Token
    $response = Save-GistFile -Id $GistId -Name $FileName -Content $json -AccessToken $accessToken
    $written = $response.files.PSObject.Properties[$FileName]

    if (-not $written) {
        throw "The gist update returned no file '$FileName'."
    }

    Write-Host ""
    Write-Host "Exported '$($profile.Name)' to gist $GistId ('$FileName', $($written.Value.size) bytes)." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Host "Failed to export the VS Code profile: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
