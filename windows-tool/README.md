# Windows Tool Setup

Run `..\start-tools.ps1` with Windows PowerShell 5.1. Edit the `$TOOLS` array near the top of that root-level script to choose which tools to install. Each tool has a corresponding script in `tools\`.

The setup uses winget for AWS CLI, Azure CLI, Git, Helm, k9s, kubectl, Node.js LTS, Terraform, and Terragrunt. Set a version for any of these in `tool_versions.txt`, for example `AWS_CLI="2.42.5"`. An empty value such as `AWS_CLI=""` installs the latest version. The shared winget helper reads this file, so the individual tool installers do not need version-specific edits. If winget detects a package but reports that no applicable upgrade is available, the setup warns and keeps the existing installation; other winget errors still stop setup. Winget can only install versions available in its configured source.

Azure CLI extensions are configured separately in `tools\install_az_cli_extension.ps1` using the `$AZ_CLI_EXTENSIONS` array. The installer skips extensions that are already installed. Select both `az_cli` and `az_cli_extension` in `$TOOLS` to install Azure CLI and its configured extensions.

Kubectl plugins are configured in `tools\install_kubectl_plugins.ps1` using the `$KUBECTL_PLUGINS` array. It installs Krew if needed, then skips plugins that are already installed. Select `kubectl` and `kubectl_plugins` in `$TOOLS` to install kubectl and the configured plugins. The default plugins are `tree`, `view-secret`, and `node-shell`. Velero is downloaded from its latest GitHub release and its SHA-256 digest is verified before installation; these non-winget tools are not controlled by `tool_versions.txt`.

PowerShell enhancements are configured separately from the `$TOOLS` list: Oh My Posh with the `kushal` theme, fzf with PSFzf bindings, PSReadLine syntax highlighting and history predictions, and kubectl/Helm tab completion where those tools are installed. The setup updates the current-user, all-hosts PowerShell profile. Restart PowerShell to load profile changes.

winget, Windows `tar.exe`, internet access, and a compatible Windows AMD64 system are required. Some package installations may request elevation. If the `kushal` theme cannot be downloaded, setup warns and leaves Oh My Posh installed without adding its theme initialization to the profile.

Run `..\start-tools.ps1` to install selected tools. Oh My Posh and PowerShell enhancements are separate: run `..\start-omposh.ps1`. Fonts are also separate: run `..\start-fonts.ps1`. To import compatible aliases from the sibling `1.1 Productive Workspace\linux\alias` tree, run `..\windows-script\import-linux-aliases.ps1`. Alias import supports simple command aliases for Windows-compatible tools; Bash/Fish syntax, shell functions, Linux-only commands, duplicate names, and PowerShell name conflicts are skipped and summarized. The imported alias map and loader are written to the current user's PowerShell profile directory. The generated kubectl alias set is large, so loading all compatible aliases may add some PowerShell startup time.

Run `..\start-omposh.ps1` directly to install or configure Oh My Posh, its `kushal` theme, PSReadLine, fzf/PSFzf, and command completions without running the tool installer.
