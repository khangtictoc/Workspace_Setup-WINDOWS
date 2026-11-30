#requires -Version 5.1

$ErrorActionPreference = "Stop"

$AliasSources = @(
    @{
        Name = ".kubectl_aliases"
        Url  = "https://raw.githubusercontent.com/khangtictoc/Productive-Workspace-Set-Up/main/linux/alias/kubernetes/kubectl-aliases/.kubectl_aliases"
    }
    @{
        Name = ".helm_aliases"
        Url  = "https://raw.githubusercontent.com/khangtictoc/Productive-Workspace-Set-Up/main/linux/alias/kubernetes/helm-aliases/.helm_aliases"
    }
    @{
        Name = ".docker_aliases"
        Url  = "https://raw.githubusercontent.com/khangtictoc/Productive-Workspace-Set-Up/main/linux/alias/kubernetes/docker/.docker_aliases"
    }
    @{
        Name = ".terraform_aliases"
        Url  = "https://raw.githubusercontent.com/khangtictoc/Productive-Workspace-Set-Up/main/linux/alias/iac/terraform/.terraform_aliases"
    }
    @{
        Name = ".vagrant_aliases"
        Url  = "https://raw.githubusercontent.com/khangtictoc/Productive-Workspace-Set-Up/main/linux/alias/iac/vagrant/.vagrant_aliases"
    }
    @{
        Name = ".git_aliases"
        Url  = "https://raw.githubusercontent.com/khangtictoc/Productive-Workspace-Set-Up/main/linux/alias/git/.git_aliases"
    }
)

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

function Get-RemoteAliasFiles {
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    foreach ($source in $AliasSources) {
        Write-Host "Reading $($source.Name) from GitHub..."
        $response = Invoke-WebRequest `
            -Uri $source.Url `
            -UseBasicParsing `
            -TimeoutSec 30 `
            -ErrorAction Stop
        $content = [string]$response.Content

        if ($content -notmatch '(?m)^\s*alias\s+[A-Za-z_][A-Za-z0-9_.-]*\s*=') {
            throw "Content from '$($source.Url)' does not contain shell aliases."
        }

        [pscustomobject]@{
            Name    = $source.Name
            Content = $content
        }
    }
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

$aliasFiles = @(Get-RemoteAliasFiles)
Write-Host "Converting aliases from $($aliasFiles.Count) remote files..."

$aliasMap = @{}
$existingCommandNames = @{}
$importedAliasNames = @{}
foreach ($existingCommand in Get-Command -All) {
    $existingCommandNames[$existingCommand.Name] = $true
    if ($existingCommand.CommandType -eq "Alias" -and
        $existingCommand.Definition -eq "Invoke-LinuxShellAlias") {
        $importedAliasNames[$existingCommand.Name] = $true
    }
}

$unsupportedCount = 0
$duplicateCount = 0
$conflictCount = 0
$unsupportedExamples = @()
$conflictExamples = @()

foreach ($file in $aliasFiles) {
    foreach ($line in ($file.Content -split '\r?\n')) {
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

        if ($existingCommandNames.ContainsKey($aliasName) -and
            -not $importedAliasNames.ContainsKey($aliasName)) {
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
    throw "No compatible aliases were found in the configured remote alias files."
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

Write-Host "Converted $($aliasMap.Count) aliases from $($aliasFiles.Count) remote shell alias files." -ForegroundColor Green
Write-Host ""
Write-Host "Skipped $unsupportedCount aliases with unsupported shell syntax or non-Windows commands; skipped $duplicateCount duplicates and $conflictCount PowerShell name conflicts."
if ($unsupportedExamples.Count -gt 0) {
    Write-Host "Unsupported examples: $($unsupportedExamples -join ', ')"
}
if ($conflictExamples.Count -gt 0) {
    Write-Host "PowerShell conflict examples: $($conflictExamples -join ', ')"
}

Write-Host ""
Write-Host "Restart PowerShell to load the aliases." -ForegroundColor Cyan
