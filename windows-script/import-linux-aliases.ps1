#requires -Version 5.1

param(
    [string]$AliasRoot = (Join-Path `
        (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) `
        "1.1 Productive Workspace\linux\alias")
)

$ErrorActionPreference = "Stop"

function Convert-ShellAliasToCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    $value = $Value.Trim()
    if ($value -match '^([''"])(.*)\1$') {
        $value = $Matches[2]
    }

    if ($value -notmatch '^[A-Za-z0-9_./:=+%@-]+(?:\s+[A-Za-z0-9_./:=+%@-]+)*$') {
        return $null
    }

    $tokens = @($value -split '\s+')
    $supportedCommands = @(
        "aws", "az", "bat", "docker", "git", "helm", "kubectl",
        "ls_extended", "terraform", "terragrunt", "vagrant",
        "cd", "clear", "pwd", "ls", "cat"
    )

    if ($supportedCommands -notcontains $tokens[0]) {
        return $null
    }

    return ,$tokens
}

function Add-ProfileImportBlock {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ImportScriptPath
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

    $startMarker = "# >>> Imported compatible Linux aliases >>>"
    $endMarker = "# <<< Imported compatible Linux aliases <<<"
    $escapedPath = $ImportScriptPath.Replace("'", "''")
    $block = @(
        $startMarker
        ". '$escapedPath'"
        $endMarker
    ) -join [Environment]::NewLine

    $startIndex = $profileContent.IndexOf($startMarker, [StringComparison]::Ordinal)
    $endIndex = $profileContent.IndexOf($endMarker, [StringComparison]::Ordinal)
    if ($startIndex -ge 0 -and $endIndex -lt $startIndex) {
        throw "The managed alias import block is incomplete in $profilePath."
    }

    if ($startIndex -ge 0) {
        $afterBlock = $endIndex + $endMarker.Length
        $profileContent = $profileContent.Substring(0, $startIndex) +
            $block +
            $profileContent.Substring($afterBlock)
    }
    else {
        if (-not [string]::IsNullOrWhiteSpace($profileContent)) {
            $profileContent += [Environment]::NewLine + [Environment]::NewLine
        }
        $profileContent += $block + [Environment]::NewLine
    }

    [System.IO.File]::WriteAllText(
        $profilePath,
        $profileContent,
        (New-Object System.Text.UTF8Encoding($false))
    )
}

if (-not (Test-Path -LiteralPath $AliasRoot -PathType Container)) {
    throw "Alias source folder was not found: $AliasRoot"
}

$aliasFiles = @(
    Get-ChildItem -LiteralPath $AliasRoot -File -Recurse |
        Where-Object {
            $_.Name.StartsWith(".") -and
            $_.Name -notmatch '(\.fish|_fish)$'
        } |
        Sort-Object -Property FullName
)

$aliasMap = @{}
$unsupportedCount = 0
$duplicateCount = 0
$conflictCount = 0
$unsupportedExamples = @()
$conflictExamples = @()

foreach ($file in $aliasFiles) {
    foreach ($line in Get-Content -LiteralPath $file.FullName -ErrorAction Stop) {
        if ($line -notmatch '^\s*alias\s+([A-Za-z_][A-Za-z0-9_.-]*)\s*=\s*(.*?)\s*$') {
            continue
        }

        $aliasName = $Matches[1]
        $command = Convert-ShellAliasToCommand -Value $Matches[2]
        if ($null -eq $command) {
            $unsupportedCount++
            if ($unsupportedExamples.Count -lt 8) {
                $unsupportedExamples += "$($file.Name): $aliasName"
            }
            continue
        }

        if ($aliasMap.ContainsKey($aliasName)) {
            $duplicateCount++
            continue
        }

        $existingCommand = Get-Command -Name $aliasName -ErrorAction SilentlyContinue
        if ($existingCommand -and
            -not ($existingCommand.CommandType -eq "Alias" -and
                  $existingCommand.Definition -eq "Invoke-LinuxShellAlias")) {
            $conflictCount++
            if ($conflictExamples.Count -lt 8) {
                $conflictExamples += $aliasName
            }
            continue
        }

        $aliasMap[$aliasName] = $command
    }
}

if ($aliasMap.Count -eq 0) {
    throw "No compatible aliases were found under $AliasRoot."
}

$profileDirectory = Split-Path -Parent $PROFILE.CurrentUserAllHosts
New-Item -ItemType Directory -Path $profileDirectory -Force -ErrorAction Stop | Out-Null
$mapPath = Join-Path $profileDirectory "linux-aliases.json"
$importScriptPath = Join-Path $profileDirectory "linux-aliases.ps1"

$json = ConvertTo-Json -InputObject $aliasMap -Depth 4
[System.IO.File]::WriteAllText(
    $mapPath,
    $json,
    (New-Object System.Text.UTF8Encoding($false))
)

$escapedMapPath = $mapPath.Replace("'", "''")
$importScript = @"
`$global:LinuxShellAliasMap = Get-Content -LiteralPath '$escapedMapPath' -Raw | ConvertFrom-Json

function global:Invoke-LinuxShellAlias {
    `$aliasName = `$MyInvocation.InvocationName
    `$property = `$global:LinuxShellAliasMap.PSObject.Properties[`$aliasName]
    if (-not `$property) {
        throw "No imported Linux alias mapping exists for '`$aliasName'."
    }

    `$commandParts = @(`$property.Value)
    `$executable = `$commandParts[0]
    `$fixedArguments = @()
    if (`$commandParts.Count -gt 1) {
        `$fixedArguments = @(`$commandParts[1..(`$commandParts.Count - 1)])
    }

    & `$executable @fixedArguments @args
}

foreach (`$property in `$global:LinuxShellAliasMap.PSObject.Properties) {
    Set-Alias -Name `$property.Name -Value Invoke-LinuxShellAlias -Scope Global -Force
}
"@

$tokens = $null
$parseErrors = $null
[System.Management.Automation.Language.Parser]::ParseInput(
    $importScript,
    [ref]$tokens,
    [ref]$parseErrors
) | Out-Null
if ($parseErrors.Count -gt 0) {
    throw "Generated alias loader is invalid: $($parseErrors[0].Message)"
}

[System.IO.File]::WriteAllText(
    $importScriptPath,
    $importScript,
    (New-Object System.Text.UTF8Encoding($false))
)
Add-ProfileImportBlock -ImportScriptPath $importScriptPath

Write-Host "Converted $($aliasMap.Count) aliases from $($aliasFiles.Count) shell alias files." -ForegroundColor Green
Write-Host "Skipped $unsupportedCount aliases with unsupported shell syntax or non-Windows commands; skipped $duplicateCount duplicates and $conflictCount PowerShell name conflicts."
if ($unsupportedExamples.Count -gt 0) {
    Write-Host "Unsupported examples: $($unsupportedExamples -join ', ')"
}
if ($conflictExamples.Count -gt 0) {
    Write-Host "PowerShell conflict examples: $($conflictExamples -join ', ')"
}
Write-Host "Fish files and shell functions were not imported. Restart PowerShell to load the aliases."
