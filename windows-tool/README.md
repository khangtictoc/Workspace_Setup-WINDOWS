# Windows Tool Setup

Run `install.ps1` with Windows PowerShell 5.1. Edit the `$TOOLS` array near the top of that script to choose which tools to install. Each tool has a corresponding script in `tools\`.

The setup uses winget for AWS CLI, Azure CLI, Git, Helm, k9s, kubectl, Node.js LTS, Terraform, and Terragrunt. The kubectl plugins script installs Krew and the `tree`, `view-secret`, and `node-shell` plugins. Velero is downloaded from its latest GitHub release and its SHA-256 digest is verified before installation.

PowerShell enhancements are configured separately from the `$TOOLS` list: Oh My Posh with the `kushal` theme, fzf with PSFzf bindings, PSReadLine syntax highlighting and history predictions, and kubectl/Helm tab completion where those tools are installed. The setup updates the current-user, all-hosts PowerShell profile. Restart PowerShell to load profile changes.

winget, Windows `tar.exe`, internet access, and a compatible Windows AMD64 system are required. Some package installations may request elevation. If the `kushal` theme cannot be downloaded, setup warns and leaves Oh My Posh installed without adding its theme initialization to the profile.
