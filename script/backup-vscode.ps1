#requires -Version 5.1

# Shortcut: backs up (exports) the VS Code profile to the GitHub gist.
# Calls script/export-vscode-profile.ps1.

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path $PSScriptRoot -Parent

$exportScript = Join-Path $RepoRoot "script\export-vscode-profile.ps1"

if (-not (Test-Path -LiteralPath $exportScript -PathType Leaf)) {
    throw "Missing '$exportScript'."
}

& $exportScript @args
exit $LASTEXITCODE
