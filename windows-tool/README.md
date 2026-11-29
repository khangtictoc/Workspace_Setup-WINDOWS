# Windows Tool Setup

Run `install.ps1` with Windows PowerShell 5.1. Edit the `$TOOLS` array near the top of that script to choose which tools to install. Each tool has a corresponding script in `tools\`.

The setup uses winget for AWS CLI, Azure CLI, Git, Helm, k9s, kubectl, Node.js LTS, Terraform, and Terragrunt. Set a version for any of these in `tool_versions.txt`, for example `AWS_CLI="2.42.5"`. An empty value such as `AWS_CLI=""` installs the latest version. The shared winget helper reads this file, so the individual tool installers do not need version-specific edits. Winget can only install versions available in its configured source.

The kubectl plugins script installs Krew and the `tree`, `view-secret`, and `node-shell` plugins. Velero is downloaded from its latest GitHub release and its SHA-256 digest is verified before installation; these non-winget tools are not controlled by `tool_versions.txt`.

PowerShell enhancements are configured separately from the `$TOOLS` list: Oh My Posh with the `kushal` theme, fzf with PSFzf bindings, PSReadLine syntax highlighting and history predictions, and kubectl/Helm tab completion where those tools are installed. The setup updates the current-user, all-hosts PowerShell profile. Restart PowerShell to load profile changes.

winget, Windows `tar.exe`, internet access, and a compatible Windows AMD64 system are required. Some package installations may request elevation. If the `kushal` theme cannot be downloaded, setup warns and leaves Oh My Posh installed without adding its theme initialization to the profile.

Run `..\start-powershell.ps1` for the Windows tool, Oh My Posh, and alias setup. It runs `install.ps1`, configures Oh My Posh and PowerShell enhancements, then imports compatible aliases from the sibling `1.1 Productive Workspace\linux\alias` tree. Fonts are separate: run `..\start-fonts.ps1`. To install tools only, run `install.ps1` directly. Alias import supports simple command aliases for Windows-compatible tools; Bash/Fish syntax, shell functions, Linux-only commands, duplicate names, and PowerShell name conflicts are skipped and summarized. The imported alias map and loader are written to the current user's PowerShell profile directory. The generated kubectl alias set is large, so loading all compatible aliases may add some PowerShell startup time.

Run `..\start-omposh.ps1` directly to install or configure Oh My Posh, its `kushal` theme, PSReadLine, fzf/PSFzf, and command completions without running the tool installer.
