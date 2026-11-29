#requires -Version 5.1

$ErrorActionPreference = "Stop"

$fontsToInstall = @(
    @{
        Name = "Geist"
        Url = "https://github.com/vercel/geist-font/releases/download/1.5.0/geist-font-1.5.0.zip"
    },
    @{
        Name = "JetBrainsMono"
        Url = "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/JetBrainsMono.zip"
    },
    @{
        Name = "CascadiaCode"
        Url = "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/CascadiaCode.zip"
    },
    @{
        Name = "FiraCode"
        Url = "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/FiraCode.zip"
    }
)

function Test-UserFontInstalled {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FontName,

        [Parameter(Mandatory = $true)]
        [string]$FontDirectory,

        [Parameter(Mandatory = $true)]
        [string]$RegistryPath
    )

    $normalizedFontName = [regex]::Replace($FontName, '[^A-Za-z0-9]', '')
    if (Test-Path -LiteralPath $FontDirectory -PathType Container) {
        $matchingFontFile = Get-ChildItem -LiteralPath $FontDirectory -File -ErrorAction Stop |
            Where-Object {
                $normalizedFileName = [regex]::Replace($_.BaseName, '[^A-Za-z0-9]', '')
                $normalizedFileName.StartsWith($normalizedFontName, [StringComparison]::OrdinalIgnoreCase)
            } |
            Select-Object -First 1

        if ($matchingFontFile) {
            return $true
        }
    }

    if (-not (Test-Path -LiteralPath $RegistryPath)) {
        return $false
    }

    $registeredFonts = Get-ItemProperty -LiteralPath $RegistryPath -ErrorAction Stop

    foreach ($registeredFont in $registeredFonts.PSObject.Properties) {
        if ($registeredFont.Name -like "PS*") {
            continue
        }

        $registeredFileName = [System.IO.Path]::GetFileName([string]$registeredFont.Value)
        $normalizedRegistryName = [regex]::Replace($registeredFont.Name, '[^A-Za-z0-9]', '')
        $normalizedFileName = [regex]::Replace($registeredFileName, '[^A-Za-z0-9]', '')

        if (-not $normalizedRegistryName.StartsWith($normalizedFontName, [StringComparison]::OrdinalIgnoreCase) -and
            -not $normalizedFileName.StartsWith($normalizedFontName, [StringComparison]::OrdinalIgnoreCase)) {
            continue
        }

        if (Test-Path -LiteralPath (Join-Path $FontDirectory $registeredFileName) -PathType Leaf) {
            return $true
        }
    }

    return $false
}

function Install-UserFonts {
    param(
        [Parameter(Mandatory = $true)]
        [array]$Fonts
    )

    $fontDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
    $registryPath = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts"
    $temporaryDirectory = Join-Path $env:TEMP ("FontInstall_" + [guid]::NewGuid().ToString("N"))
    $failures = @()
    $installedCount = 0
    $unchangedCount = 0
    $skippedFontCount = 0

    Write-Host "Installing fonts for the current user (no administrator rights required)." -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $fontDirectory -Force -ErrorAction Stop | Out-Null
    New-Item -Path $registryPath -Force -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path $temporaryDirectory -Force -ErrorAction Stop | Out-Null

    try {
        foreach ($font in $Fonts) {
            $fontName = [string]$font.Name

            if (Test-UserFontInstalled `
                -FontName $fontName `
                -FontDirectory $fontDirectory `
                -RegistryPath $registryPath) {
                Write-Host "$fontName is already installed for this user; skipping." -ForegroundColor Yellow
                $skippedFontCount++
                continue
            }

            $zipPath = Join-Path $temporaryDirectory "$fontName.zip"
            $extractPath = Join-Path $temporaryDirectory $fontName

            try {
                Write-Host "Downloading and extracting $fontName..."
                Invoke-WebRequest -Uri $font.Url -OutFile $zipPath -UseBasicParsing -ErrorAction Stop
                Expand-Archive -LiteralPath $zipPath -DestinationPath $extractPath -Force -ErrorAction Stop

                $fontFiles = @(
                    Get-ChildItem -LiteralPath $extractPath -Recurse -File |
                        Where-Object { $_.Extension -in @(".ttf", ".otf") }
                )
                if ($fontFiles.Count -eq 0) {
                    throw "The archive contained no .ttf or .otf font files."
                }

                foreach ($fontFile in $fontFiles) {
                    $destination = Join-Path $fontDirectory $fontFile.Name
                    $copyRequired = $true

                    if (Test-Path -LiteralPath $destination -PathType Leaf) {
                        $sourceHash = (Get-FileHash -LiteralPath $fontFile.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
                        $destinationHash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256 -ErrorAction Stop).Hash

                        if ([string]::Equals($sourceHash, $destinationHash, [StringComparison]::OrdinalIgnoreCase)) {
                            $copyRequired = $false
                            $unchangedCount++
                        }
                    }

                    if ($copyRequired) {
                        try {
                            Copy-Item -LiteralPath $fontFile.FullName -Destination $destination -Force -ErrorAction Stop
                        }
                        catch {
                            throw "Could not copy '$($fontFile.Name)' to the user font directory. If Windows or an application is using the existing font, close font-using applications or restart Windows, then rerun this script. Details: $($_.Exception.Message)"
                        }
                    }

                    $fontFormat = if ($fontFile.Extension -eq ".ttf") { "TrueType" } else { "OpenType" }
                    $registryValueName = "$($fontFile.BaseName) ($fontFormat)"
                    New-ItemProperty `
                        -Path $registryPath `
                        -Name $registryValueName `
                        -Value $fontFile.Name `
                        -PropertyType String `
                        -Force `
                        -ErrorAction Stop | Out-Null

                    $installedCount++
                }

                Write-Host "Processed $($fontFiles.Count) font files from $fontName." -ForegroundColor Green
            }
            catch {
                $failures += "$fontName - $($_.Exception.Message)"
                Write-Warning "Failed to install $fontName."
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $temporaryDirectory) {
            Remove-Item -LiteralPath $temporaryDirectory -Recurse -Force -ErrorAction Stop
        }
    }

    if ($failures.Count -gt 0) {
        throw "One or more font archives failed. Installed $installedCount font files. Details: $($failures -join '; ')"
    }

    if ($installedCount -eq 0 -and $skippedFontCount -eq 0) {
        throw "No font files were installed."
    }

    Write-Host "Font files installed or verified: $installedCount; unchanged files: $unchangedCount; font families skipped: $skippedFontCount." -ForegroundColor Green
    Write-Host "Restart open applications to make the fonts available." -ForegroundColor Yellow
}

function Main {
    Write-Host "=== Start Per-User Font Setup ===" -ForegroundColor Cyan
    Write-Host "Fonts: $($fontsToInstall.Name -join ', ')"
    Write-Host "Existing font files are checked before downloads; installed families are skipped."
    Install-UserFonts -Fonts $fontsToInstall
    Write-Host "Font setup completed." -ForegroundColor Green
}

try {
    Main
}
catch {
    Write-Error "Font setup failed: $($_.Exception.Message)"
    exit 1
}
