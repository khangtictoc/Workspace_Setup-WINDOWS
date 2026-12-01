#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

# Fonts to install with fontist (names as in its formulas; check with: fontist list "<name>").
$FONTS = @(
    "Geist"
    "JetBrains Mono"
    "Cascadia Code"
    "Fira Code"
)

Update-ProcessPath

$fontist = Get-Command fontist -ErrorAction SilentlyContinue
if (-not $fontist) {
    throw "fontist was not found. Install 'gem' and 'fontist' first."
}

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

    # Value names look like "JetBrainsMono-Bold (TrueType)". Require a separator after the family name so
    # "JetBrainsMono" does not match other families such as "JetBrainsMonoNerdFont-Bold".
    $familyPattern = '^' + [regex]::Escape($normalizedName) + '(-|\[|\s)'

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

foreach ($font in $FONTS) {
    Write-Host ""
    Write-Host "=== Font: $font ===" -ForegroundColor Cyan

    if (Test-UserFontRegistered -Name $font) {
        Write-Host "$font is already installed and registered for this user; skipping." -ForegroundColor Yellow
        continue
    }

    $fontistOutput = @()
    & $fontist.Source install $font --accept-all-licenses --location=user |
        ForEach-Object {
            Write-Host $_
            $fontistOutput += [string]$_
        }
    if ($LASTEXITCODE -ne 0) {
        throw "fontist failed to install '$font' (exit code $LASTEXITCODE)."
    }

    # Fontist lists files as "- <path>" (found) or "Installed: <path>".
    $fontPaths = @(
        $fontistOutput |
            ForEach-Object { if ($_ -match '^\s*(?:-|Installed:)\s+(.+\.(?:ttf|otf))\s*$') { $Matches[1] } }
    )
    if ($fontPaths.Count -eq 0) {
        throw "fontist reported no font files for '$font'."
    }

    $registered = Register-UserFontFiles -Path $fontPaths
    Write-Host "Registered $registered font files for $font." -ForegroundColor Green
}

Write-Host ""
Write-Host "Fonts installed: $($FONTS -join ', '). Restart open applications to use them." -ForegroundColor Green
