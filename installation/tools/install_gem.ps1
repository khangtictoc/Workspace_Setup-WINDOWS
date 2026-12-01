#requires -Version 5.1

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

# Ruby ships RubyGems, which provides the `gem` command.
Install-WinGetPackage -PackageId "RubyInstallerTeam.Ruby.3.4" -Name "Ruby (gem)"
Update-ProcessPath

# Some gems (for example brotli, used by fontist) compile native extensions on Windows,
# which needs the MSYS2/MinGW toolchain installed by `ridk install`.
$ridk = Get-Command ridk.cmd -ErrorAction SilentlyContinue
if (-not $ridk) {
    throw "ridk was not found after installing Ruby. Restart PowerShell and rerun."
}

$rubyRoot = Split-Path -Parent (Split-Path -Parent $ridk.Source)
$gcc = Join-Path $rubyRoot "msys64\ucrt64\bin\gcc.exe"

if (Test-Path -LiteralPath $gcc -PathType Leaf) {
    Write-Host "MSYS2 toolchain is already installed; skipping."
}
else {
    Write-Host "Installing MSYS2 and the MinGW development toolchain (large download, this can take several minutes)..."

    & $ridk.Source install 1 3
    if ($LASTEXITCODE -ne 0) {
        throw "ridk install failed (exit code $LASTEXITCODE)."
    }

    if (-not (Test-Path -LiteralPath $gcc -PathType Leaf)) {
        throw "ridk install finished but the MinGW compiler was not found: $gcc"
    }

    Write-Host "MSYS2 toolchain installation completed." -ForegroundColor Green
}
