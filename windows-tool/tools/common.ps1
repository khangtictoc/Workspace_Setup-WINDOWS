#requires -Version 5.1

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

    Write-Host "Installing $Name with winget..."
    & $winget.Source install `
        --id $PackageId `
        --exact `
        --source winget `
        --accept-source-agreements `
        --accept-package-agreements `
        --disable-interactivity

    if ($LASTEXITCODE -ne 0) {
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
