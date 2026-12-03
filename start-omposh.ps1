#requires -Version 5.1

$ErrorActionPreference = "Stop"
$toolsDirectory = Join-Path $PSScriptRoot "installation\tools"
. (Join-Path $toolsDirectory "common.ps1")

function Install-PowerShellModule {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [version]$MinimumVersion
    )

    $installedModule = Get-Module -ListAvailable -Name $Name |
        Sort-Object Version -Descending |
        Select-Object -First 1

    if ($installedModule -and $installedModule.Version -ge $MinimumVersion) {
        Write-Host "$Name $($installedModule.Version) is already installed."
        return
    }

    Write-Host "Installing PowerShell module $Name..."
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
        Install-PackageProvider -Name NuGet -Scope CurrentUser -Force -ErrorAction Stop | Out-Null
    }

    Install-Module `
        -Name $Name `
        -MinimumVersion $MinimumVersion `
        -Scope CurrentUser `
        -Repository PSGallery `
        -Force `
        -AllowClobber `
        -SkipPublisherCheck `
        -Confirm:$false `
        -ErrorAction Stop
}

function Set-PowerShellProfile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ThemePath,

        [Parameter(Mandatory = $true)]
        [bool]$ConfigureOhMyPosh
    )

    $profilePath = $PROFILE.CurrentUserAllHosts
    $profileDirectory = Split-Path -Parent $profilePath
    New-Item -ItemType Directory -Path $profileDirectory -Force -ErrorAction Stop | Out-Null

    if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
        $profileContent = [System.IO.File]::ReadAllText($profilePath)
    }
    else {
        $profileContent = ""
    }

    $markers = @(
        "# >>> AI Bootstrap PowerShell setup >>>"
        "# <<< AI Bootstrap PowerShell setup <<<"
    )

    $profileLines = @(
        $markers[0]
        "Import-Module PSReadLine"
        "Set-PSReadLineOption -PredictionSource History -PredictionViewStyle ListView"
        "Set-PSReadLineOption -Colors @{ Command = 'Yellow'; Parameter = 'Gray'; String = 'DarkCyan'; Operator = 'Magenta'; Variable = 'Green'; Number = 'White'; Type = 'Gray'; Comment = 'DarkGreen' }"
        "`$fzfInstallDirectory = Join-Path `$env:ProgramFiles 'fzf\bin'"
        "if (-not (Get-Command fzf.exe -ErrorAction SilentlyContinue) -and (Test-Path (Join-Path `$fzfInstallDirectory 'fzf.exe'))) { `$env:Path = `"`$fzfInstallDirectory;`$env:Path`" }"
        "if (Get-Command fzf.exe -ErrorAction SilentlyContinue) {"
        "    if (Get-Module -ListAvailable -Name PSFzf) {"
        "        Import-Module PSFzf"
        "        Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'"
        "    } else { Write-Warning 'fzf is installed, but PSFzf is not. Run start-omposh.ps1 to install it.' }"
        "} else { Write-Warning 'fzf.exe is not available in PATH; PSFzf key bindings were skipped.' }"
        "if (Get-Command kubectl -ErrorAction SilentlyContinue) { kubectl completion powershell | Out-String | Invoke-Expression }"
        "if (Get-Command helm -ErrorAction SilentlyContinue) { helm completion powershell | Out-String | Invoke-Expression }"
    )

    if ($ConfigureOhMyPosh) {
        $escapedThemePath = $ThemePath.Replace("'", "''")
        $profileLines += "oh-my-posh init pwsh --config '$escapedThemePath' | Invoke-Expression"
    }

    $profileLines += $markers[1]
    $profileBlock = $profileLines -join [Environment]::NewLine
    $startIndex = $profileContent.IndexOf($markers[0], [StringComparison]::Ordinal)
    $endIndex = $profileContent.IndexOf($markers[1], [StringComparison]::Ordinal)

    if ($startIndex -ge 0 -and $endIndex -lt $startIndex) {
        throw "The managed PowerShell profile block is incomplete in $profilePath."
    }

    if ($startIndex -ge 0) {
        $afterBlock = $endIndex + $markers[1].Length
        $profileContent = $profileContent.Substring(0, $startIndex) +
            $profileBlock +
            $profileContent.Substring($afterBlock)
    }
    else {
        $hasExistingOhMyPosh = $false
        $profilePaths = @($PROFILE.CurrentUserAllHosts, $PROFILE.CurrentUserCurrentHost)
        foreach ($path in $profilePaths) {
            if ((Test-Path -LiteralPath $path -PathType Leaf) -and
                (Select-String -LiteralPath $path -Pattern 'oh-my-posh init pwsh' -Quiet)) {
                $hasExistingOhMyPosh = $true
            }
        }

        if ($ConfigureOhMyPosh -and $hasExistingOhMyPosh) {
            Write-Warning "An Oh My Posh initialization already exists in your profile. It was left unchanged to avoid initializing the prompt twice; check that it uses the kushal theme."
            $profileLines = @($profileLines | Where-Object { $_ -notmatch "^oh-my-posh init pwsh" })
            $profileBlock = $profileLines -join [Environment]::NewLine
        }

        if (-not [string]::IsNullOrWhiteSpace($profileContent)) {
            $profileContent += [Environment]::NewLine + [Environment]::NewLine
        }
        $profileContent += $profileBlock + [Environment]::NewLine
    }

    [System.IO.File]::WriteAllText(
        $profilePath,
        $profileContent,
        (New-Object System.Text.UTF8Encoding($false))
    )

    Write-Host "Updated PowerShell profile: $profilePath" -ForegroundColor Green
}

try {
    Update-ProcessPath

    if (-not (Get-Command oh-my-posh.exe -ErrorAction SilentlyContinue)) {
        throw "Oh My Posh is not installed. Run 'installation\tools\install_ohmyposh.ps1' (or start-tools.ps1) first."
    }

    Write-Host "Oh My Posh is already installed."

    if (-not (Get-Command fzf.exe -ErrorAction SilentlyContinue)) {
        Install-WinGetPackage -PackageId "junegunn.fzf" -Name "fzf"
    }
    else {
        Write-Host "fzf is already installed."
    }
    Update-ProcessPath

    Install-PowerShellModule -Name "PSReadLine" -MinimumVersion ([version]"2.2.0")
    Install-PowerShellModule -Name "PSFzf" -MinimumVersion ([version]"2.0.0")

    $themeName = "kushal"
    $themeDirectory = Join-Path $HOME ".poshthemes"
    $themePath = Join-Path $themeDirectory "$themeName.omp.json"
    $themeUrl = "https://raw.githubusercontent.com/JanDeDobbeleer/oh-my-posh/main/themes/$themeName.omp.json"
    $themeAvailable = $false

    try {
        New-Item -ItemType Directory -Path $themeDirectory -Force -ErrorAction Stop | Out-Null
        Invoke-WebRequest -Uri $themeUrl -OutFile $themePath -UseBasicParsing -ErrorAction Stop
        $null = [System.IO.File]::ReadAllText($themePath) | ConvertFrom-Json -ErrorAction Stop
        $themeAvailable = $true
        Write-Host "Downloaded Oh My Posh theme '$themeName'."
    }
    catch {
        Write-Warning "Could not download or validate the Oh My Posh theme '$themeName'. Oh My Posh is installed, but this theme was not configured: $($_.Exception.Message)"
    }

    Set-PowerShellProfile -ThemePath $themePath -ConfigureOhMyPosh $themeAvailable
}
catch {
    Write-Error "Failed to configure PowerShell enhancements: $($_.Exception.Message)"
    exit 1
}
