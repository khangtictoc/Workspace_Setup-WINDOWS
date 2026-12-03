#requires -Version 5.1

# Shortcut: imports (restores) the VS Code profile from the GitHub gist.
# Calls script/import-vscode-profile.ps1.

$ErrorActionPreference = "Stop"

$importScript = Join-Path $PSScriptRoot "script\import-vscode-profile.ps1"

if (-not (Test-Path -LiteralPath $importScript -PathType Leaf)) {
    throw "Missing '$importScript'."
}

& $importScript @args
exit $LASTEXITCODE
