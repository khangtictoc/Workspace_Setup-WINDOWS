#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

# Add fonts here. ArchiveUrl is only needed when the font is missing from Fontist's catalog.
$FONTS = @(
    [pscustomobject]@{ Name = "Geist Mono Nerd Font"; ArchiveUrl = "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/GeistMono.zip" }
    [pscustomobject]@{ Name = "JetBrainsMono Nerd Font"; ArchiveUrl = "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" }
    [pscustomobject]@{ Name = "CaskaydiaCove Nerd Font"; ArchiveUrl = "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/CascadiaCode.zip" }
    [pscustomobject]@{ Name = "FiraCode Nerd Font"; ArchiveUrl = "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/FiraCode.zip" }
)

Update-ProcessPath

$fontist = Get-Command fontist -ErrorAction SilentlyContinue
if (-not $fontist) {
    throw "fontist was not found. Install 'gem' and 'fontist' first."
}

$nerdFontCatalog = Join-Path $env:LOCALAPPDATA "Fontist\NerdFonts"
New-Item -ItemType Directory -Path $nerdFontCatalog -Force -ErrorAction Stop | Out-Null

# Fontist only copies font files; Windows apps see per-user fonts once they are listed here.
$userFontRegistryPath = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts"

if (-not ("Win32.UserFonts" -as [type])) {
    Add-Type -Namespace Win32 -Name UserFonts -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
public static extern int AddFontResource(string lpFileName);

[DllImport("user32.dll", SetLastError = true)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
}

# Loads fonts into the current session now (the registry alone only applies at next sign-in)
# and tells running applications that the font list changed.
function Update-LoadedFonts {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Path
    )

    foreach ($fontFile in $Path) {
        [void][Win32.UserFonts]::AddFontResource($fontFile)
    }

    $result = [UIntPtr]::Zero
    $HWND_BROADCAST = [IntPtr]0xFFFF
    $WM_FONTCHANGE = 0x001D
    $SMTO_ABORTIFHUNG = 0x0002
    [void][Win32.UserFonts]::SendMessageTimeout($HWND_BROADCAST, $WM_FONTCHANGE, [UIntPtr]::Zero, [IntPtr]::Zero, $SMTO_ABORTIFHUNG, 1000, [ref]$result)
}

function Register-UserFontFiles {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Path
    )

    # Never use `New-Item -Force` on an existing registry key: it clears the key's existing values.
    if (-not (Test-Path -LiteralPath $userFontRegistryPath)) {
        New-Item -Path $userFontRegistryPath -ErrorAction Stop | Out-Null
    }

    $fontFiles = @(
        $Path |
            ForEach-Object { [System.IO.Path]::GetFullPath($_) } |
            Where-Object { $_ -match '\.(ttf|otf)$' -and (Test-Path -LiteralPath $_ -PathType Leaf) } |
            Sort-Object -Unique
    )

    $registeredFiles = @()

    foreach ($fontFile in $fontFiles) {
        $extension = [System.IO.Path]::GetExtension($fontFile)
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($fontFile)

        # Skip an .otf when the same font also exists as .ttf, to avoid registering duplicates.
        if ($extension -ieq ".otf" -and (Test-Path -LiteralPath ([System.IO.Path]::ChangeExtension($fontFile, ".ttf")))) {
            continue
        }

        $fontFormat = if ($extension -ieq ".ttf") { "TrueType" } else { "OpenType" }
        New-ItemProperty `
            -Path $userFontRegistryPath `
            -Name "$baseName ($fontFormat)" `
            -Value $fontFile `
            -PropertyType String `
            -Force `
            -ErrorAction Stop | Out-Null

        $registeredFiles += $fontFile
    }

    Update-LoadedFonts -Path $registeredFiles
    return $registeredFiles.Count
}

# True when the font is already registered for this user and its files exist. Installed fonts are
# loaded (locked) by Windows, so fontist cannot overwrite them and must not be run again for them.
function Test-UserFontRegistered {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $userFontRegistryPath)) {
        return $false
    }

    $normalizedName = [regex]::Replace($Name, '[^A-Za-z0-9]', '')
    $registryKey = Get-Item -LiteralPath $userFontRegistryPath

    # Value names look like "JetBrainsMono-Bold (TrueType)" or
    # "JetBrainsMonoNerdFontMono-Regular (TrueType)".
    if ($normalizedName -match 'NerdFont$') {
        $familyPattern = '^' + [regex]::Escape($normalizedName) + '[A-Za-z]*(-|\[|\s)'
    }
    else {
        # Require a separator after the family name so "JetBrainsMono" does not match Nerd Font families.
        $familyPattern = '^' + [regex]::Escape($normalizedName) + '(-|\[|\s)'
    }

    foreach ($valueName in $registryKey.GetValueNames()) {
        if ($valueName -match $familyPattern) {
            $fontFile = [string]$registryKey.GetValue($valueName)
            if (Test-Path -LiteralPath $fontFile -PathType Leaf) {
                return $true
            }
        }
    }

    return $false
}

function Invoke-Fontist {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = @(& $fontist.Source @Arguments 2>&1 | ForEach-Object { [string]$_ })
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    foreach ($line in $output) {
        Write-Host $line
    }

    return [pscustomobject]@{
        Output = $output
        ExitCode = $exitCode
    }
}

foreach ($fontEntry in $FONTS) {
    $font = $fontEntry.Name
    $archiveUrl = $fontEntry.ArchiveUrl
    $formulaName = [regex]::Replace($font.ToLowerInvariant(), '[^a-z0-9]+', '_').Trim('_')
    $registryName = [regex]::Replace($font, '[^A-Za-z0-9]', '')
    Write-Host ""
    Write-Host "=== Font: $font ===" -ForegroundColor Cyan

    if (Test-UserFontRegistered -Name $registryName) {
        Write-Host "$font is already installed and registered for this user; skipping." -ForegroundColor Yellow
        continue
    }

    $formulaPath = Join-Path $nerdFontCatalog "$formulaName.yml"
    if (Test-Path -LiteralPath $formulaPath -PathType Leaf) {
        $result = Invoke-Fontist -Arguments @(
            "install", "--formula", $formulaName,
            "--accept-all-licenses", "--location=user", "--no-interactive",
            "--formulas-path=$nerdFontCatalog"
        )
        if ($result.ExitCode -ne 0) {
            throw "Fontist failed to install '$font' from its generated formula (exit code $($result.ExitCode))."
        }
        $fontistOutput = $result.Output
    }
    else {
        Write-Host "Checking the Fontist catalog for '$font'..." -ForegroundColor Cyan
        $result = Invoke-Fontist -Arguments @(
            "install", $font,
            "--accept-all-licenses", "--location=user", "--no-interactive"
        )

        $fontistMessage = $result.Output -join [Environment]::NewLine
        $fontistDoesNotHaveFont = $fontistMessage -match 'not found locally nor available in the Fontist formula repository'
        if ($result.ExitCode -ne 0 -and -not $fontistDoesNotHaveFont) {
            throw "Fontist failed while checking/installing '$font' (exit code $($result.ExitCode))."
        }

        if ($fontistDoesNotHaveFont) {
            if ([string]::IsNullOrWhiteSpace($archiveUrl)) {
                throw "'$font' is not in the Fontist catalog. Add an ArchiveUrl to its entry in `$FONTS to build a custom formula."
            }

            Write-Host "'$font' is not in the Fontist catalog; building a formula from its archive..." -ForegroundColor Cyan
            $previousLocation = Get-Location
            try {
                Set-Location -LiteralPath $nerdFontCatalog
                $result = Invoke-Fontist -Arguments @(
                    "create-formula", $archiveUrl,
                    "--name=$font", "--preferred-family", "--no-interactive",
                    "--formulas-path=$nerdFontCatalog"
                )
            }
            finally {
                Set-Location -LiteralPath $previousLocation
            }
            if ($result.ExitCode -ne 0) {
                throw "Fontist failed to build the formula for '$font' (exit code $($result.ExitCode))."
            }

            if (-not (Test-Path -LiteralPath $formulaPath -PathType Leaf)) {
                throw "Fontist formula '$formulaName.yml' was not created in '$nerdFontCatalog'."
            }

            $result = Invoke-Fontist -Arguments @(
                "install", "--formula", $formulaName,
                "--accept-all-licenses", "--location=user", "--no-interactive",
                "--formulas-path=$nerdFontCatalog"
            )
            if ($result.ExitCode -ne 0) {
                throw "Fontist failed to install '$font' from its generated formula (exit code $($result.ExitCode))."
            }
            $fontistOutput = $result.Output
        }
        else {
            $fontistOutput = $result.Output
        }
    }

    $fontPaths = @(
        $fontistOutput |
            ForEach-Object { if ($_ -match '^\s*(?:-|Installed:)\s+(.+\.(?:ttf|otf))\s*$') { $Matches[1] } }
    )

    if ($fontPaths.Count -eq 0) {
        throw "Fontist installed '$font' but reported no font file paths to register."
    }

    $registered = Register-UserFontFiles -Path $fontPaths
    Write-Host "Registered $registered font files for $font." -ForegroundColor Green
}

Write-Host ""
Write-Host "Fonts installed: $(($FONTS | ForEach-Object { $_.Name }) -join ', '). Restart open applications to use them." -ForegroundColor Green
