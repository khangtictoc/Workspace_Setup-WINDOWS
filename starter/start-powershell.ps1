#requires -Version 5.1

# ================================================================
# PowerShell prompt + startup configuration.
#
# Prerequisites — install these FIRST (via starter\start-tools.ps1, which runs
# the matching installer in installation\tools):
#   - oh-my-posh  -> installation\tools\install_ohmyposh.ps1
#   - fastfetch   -> installation\tools\install_fastfetch.ps1
#
# This script then installs fzf + PSReadLine + PSFzf, downloads the
# Oh My Posh theme and the fastfetch config/ASCII art, registers command
# completions (kubectl, helm, aws, az), imports the Windows Terminal
# settings, and writes the managed blocks into the PowerShell profile.
# ================================================================

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path $PSScriptRoot -Parent
$toolsDirectory = Join-Path $RepoRoot "installation\tools"
. (Join-Path $toolsDirectory "common.ps1")

$FastfetchRepoBaseUrl = "https://raw.githubusercontent.com/khangtictoc/DevOps-Tools-Installation-Scripts/main/linux/installation/terminal/ui/startup/fastfetch"
$MotdDirectory = Join-Path $HOME ".my_motd"
$AsciiArtPath = Join-Path $MotdDirectory "ascii_image.txt"
$FastfetchConfigPath = Join-Path $HOME ".config\fastfetch\config.jsonc"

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
        "    } else { Write-Warning 'fzf is installed, but PSFzf is not. Run start-powershell.ps1 to install it.' }"
        "} else { Write-Warning 'fzf.exe is not available in PATH; PSFzf key bindings were skipped.' }"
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

function Download-File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $directory = Split-Path -Parent $Destination
    New-Item -ItemType Directory -Path $directory -Force | Out-Null

    Write-Host "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
}

function Set-FastfetchProfile {
    $profilePath = $PROFILE.CurrentUserAllHosts
    $profileDirectory = Split-Path -Parent $profilePath
    New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null

    $startMarker = "# >>> AI Bootstrap Fastfetch MOTD >>>"
    $endMarker   = "# <<< AI Bootstrap Fastfetch MOTD <<<"

    if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
        $profileContent = [System.IO.File]::ReadAllText($profilePath)
    }
    else {
        $profileContent = ""
    }

    $escapedConfig = $FastfetchConfigPath.Replace("'", "''")
    $escapedAscii  = $AsciiArtPath.Replace("'", "''")

    $block = @(
        $startMarker
        "if (Get-Command fastfetch -ErrorAction SilentlyContinue) {"
        "    fastfetch --config '$escapedConfig' --logo '$escapedAscii' --logo-type file"
        "}"
        $endMarker
    ) -join [Environment]::NewLine

    $startIndex = $profileContent.IndexOf($startMarker, [StringComparison]::Ordinal)
    $endIndex = $profileContent.IndexOf($endMarker, [StringComparison]::Ordinal)

    if ($startIndex -ge 0 -and $endIndex -lt $startIndex) {
        throw "The Fastfetch profile block is incomplete in $profilePath."
    }

    if ($startIndex -ge 0) {
        $afterEnd = $endIndex + $endMarker.Length
        $profileContent = $profileContent.Substring(0, $startIndex) + $block + $profileContent.Substring($afterEnd)
    }
    else {
        if (-not [string]::IsNullOrWhiteSpace($profileContent)) {
            $profileContent = $profileContent.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine
        }
        $profileContent += $block + [Environment]::NewLine
    }

    [System.IO.File]::WriteAllText(
        $profilePath,
        $profileContent,
        (New-Object System.Text.UTF8Encoding($false))
    )

    Write-Host "Updated PowerShell profile with fastfetch MOTD: $profilePath" -ForegroundColor Green
}

function Set-CompletionsProfile {
    $profilePath = $PROFILE.CurrentUserAllHosts
    $profileDirectory = Split-Path -Parent $profilePath
    New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null

    $startMarker = "# >>> AI Bootstrap Command Completions >>>"
    $endMarker   = "# <<< AI Bootstrap Command Completions <<<"

    if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
        $profileContent = [System.IO.File]::ReadAllText($profilePath)
    }
    else {
        $profileContent = ""
    }

    $block = @'
# >>> AI Bootstrap Command Completions >>>
if (Get-Command kubectl -ErrorAction SilentlyContinue) { kubectl completion powershell | Out-String | Invoke-Expression }
if (Get-Command helm -ErrorAction SilentlyContinue) { helm completion powershell | Out-String | Invoke-Expression }
if (Get-Command aws_completer -ErrorAction SilentlyContinue) {
    Register-ArgumentCompleter -Native -CommandName aws -ScriptBlock {
        param($commandName, $wordToComplete, $cursorPosition)
        $env:COMP_LINE = $wordToComplete
        if ($env:COMP_LINE.Length -lt $cursorPosition) { $env:COMP_LINE = $env:COMP_LINE + ' ' }
        $env:COMP_POINT = $cursorPosition
        aws_completer.exe | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
        Remove-Item Env:\COMP_LINE
        Remove-Item Env:\COMP_POINT
    }
}
if (Get-Command az -ErrorAction SilentlyContinue) {
    Register-ArgumentCompleter -Native -CommandName az -ScriptBlock {
        param($commandName, $wordToComplete, $cursorPosition)
        $completion_file = New-TemporaryFile
        $env:ARGCOMPLETE_USE_TEMPFILES = 1
        $env:_ARGCOMPLETE_STDOUT_FILENAME = $completion_file
        $env:COMP_LINE = $wordToComplete
        $env:COMP_POINT = $cursorPosition
        $env:_ARGCOMPLETE = 1
        $env:_ARGCOMPLETE_SUPPRESS_SPACE = 0
        $env:_ARGCOMPLETE_IFS = "`n"
        $env:_ARGCOMPLETE_SHELL = 'powershell'
        az 2>&1 | Out-Null
        Get-Content $completion_file | Sort-Object | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
        Remove-Item $completion_file, Env:\_ARGCOMPLETE_STDOUT_FILENAME, Env:\ARGCOMPLETE_USE_TEMPFILES, Env:\COMP_LINE, Env:\COMP_POINT, Env:\_ARGCOMPLETE, Env:\_ARGCOMPLETE_SUPPRESS_SPACE, Env:\_ARGCOMPLETE_IFS, Env:\_ARGCOMPLETE_SHELL
    }
}
# <<< AI Bootstrap Command Completions <<<
'@

    $startIndex = $profileContent.IndexOf($startMarker, [StringComparison]::Ordinal)
    $endIndex = $profileContent.IndexOf($endMarker, [StringComparison]::Ordinal)

    if ($startIndex -ge 0 -and $endIndex -lt $startIndex) {
        throw "The command completions profile block is incomplete in $profilePath."
    }

    if ($startIndex -ge 0) {
        $afterEnd = $endIndex + $endMarker.Length
        $profileContent = $profileContent.Substring(0, $startIndex) + $block + $profileContent.Substring($afterEnd)
    }
    else {
        if (-not [string]::IsNullOrWhiteSpace($profileContent)) {
            $profileContent = $profileContent.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine
        }
        $profileContent += $block + [Environment]::NewLine
    }

    [System.IO.File]::WriteAllText(
        $profilePath,
        $profileContent,
        (New-Object System.Text.UTF8Encoding($false))
    )

    Write-Host "Updated PowerShell profile with command completions: $profilePath" -ForegroundColor Green
}

function Set-WindowsTerminalSettings {
    $workspaceRoot = Join-Path (Split-Path $RepoRoot -Parent) "6. Workspace GENERAL"
    $sourcePath = Join-Path $workspaceRoot "windows-terminal\config\settings.json"
    $targetPath = Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"

    if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
        Write-Warning "Windows Terminal settings source was not found at '$sourcePath'; skipping terminal settings import."
        return
    }

    if (Get-Process -Name WindowsTerminal -ErrorAction SilentlyContinue) {
        Write-Warning "Windows Terminal is running. It reloads settings.json live; close it first if you have unsaved settings edits."
    }

    $content = [System.IO.File]::ReadAllText($sourcePath)
    $directory = Split-Path -Parent $targetPath
    New-Item -ItemType Directory -Path $directory -Force | Out-Null

    if (Test-Path -LiteralPath $targetPath -PathType Leaf) {
        $backup = "$targetPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')"
        Copy-Item -LiteralPath $targetPath -Destination $backup -Force
        Write-Host "Existing Windows Terminal settings backed up to '$backup'."
    }

    [System.IO.File]::WriteAllText(
        $targetPath,
        $content,
        (New-Object System.Text.UTF8Encoding($false))
    )
    Write-Host "Imported Windows Terminal settings to '$targetPath'." -ForegroundColor Green
}

function Main {
    Write-Host "=== Configure PowerShell + Windows Terminal ===" -ForegroundColor Cyan

    Update-ProcessPath

    if (-not (Get-Command oh-my-posh.exe -ErrorAction SilentlyContinue)) {
        throw "Oh My Posh is not installed. Run 'installation\tools\install_ohmyposh.ps1' (or starter\start-tools.ps1) first."
    }
    Write-Host "Oh My Posh is already installed."

    if (-not (Get-Command fastfetch.exe -ErrorAction SilentlyContinue)) {
        throw "fastfetch is not installed. Run 'installation\tools\install_fastfetch.ps1' (or starter\start-tools.ps1) first."
    }
    Write-Host "fastfetch is already installed."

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

    Download-File -Url "$FastfetchRepoBaseUrl/config.jsonc" -Destination $FastfetchConfigPath
    Download-File -Url "$FastfetchRepoBaseUrl/cat_in_the_box.txt" -Destination $AsciiArtPath

    Set-PowerShellProfile -ThemePath $themePath -ConfigureOhMyPosh $themeAvailable
    Set-CompletionsProfile
    Set-FastfetchProfile
    Set-WindowsTerminalSettings

    Write-Host ""
    Write-Host "PowerShell startup configured: Oh My Posh prompt + fastfetch ASCII art." -ForegroundColor Green
}

try {
    Main
    exit 0
}
catch {
    Write-Error "Failed to configure PowerShell: $($_.Exception.Message)"
    exit 1
}
