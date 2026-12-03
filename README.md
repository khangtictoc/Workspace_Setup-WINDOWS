# AI-Bootstrap

## Windows setup

- Run [start-tools.ps1](./start-tools.ps1) to install the selected Windows tools.
- Run [start-fonts.ps1](./start-fonts.ps1) separately to install fonts for the current user.
- Install Oh My Posh and fastfetch via `start-tools.ps1` (it runs `installation\tools\install_ohmyposh.ps1` and `install_fastfetch.ps1`), then run [start-powershell.ps1](./start-powershell.ps1) to configure the PowerShell prompt + startup (Oh My Posh theme, fastfetch ASCII art, fzf/PSReadLine/PSFzf).
- Run [start-aliases.ps1](./start-aliases.ps1) to convert aliases directly from the configured raw GitHub URLs and register them for new PowerShell sessions. The raw alias files are not saved locally.
- Run [start-vscode-settings.ps1](./start-vscode-settings.ps1) to download the shared VS Code user settings from the raw GitHub URL and overwrite the default profile (`%APPDATA%\Code\User\settings.json`) and every named profile. `-DryRun` lists the targets without writing.
- Run [backup-vscode.ps1](./backup-vscode.ps1) to push a VS Code profile (settings, keybindings, tasks, snippets, extension list) to the profile gist in VS Code's native `.code-profile` format. It calls [script/export-vscode-profile.ps1](./script/export-vscode-profile.ps1).
- Run [script/import-vscode-profile.ps1](./script/import-vscode-profile.ps1) on a new computer to recreate that profile from the gist and install its extensions. Use `-SkipExtensions` to skip installs and `-DryRun` to preview.
- Run [backup-terminal.ps1](./backup-terminal.ps1) to copy Windows Terminal `settings.json` into `configuration/Window Terminal Settings/` and the `6. Workspace GENERAL` repo. Run [import-terminal.ps1](./import-terminal.ps1) on a new computer to restore it (overwrites with a timestamped backup).
- See [installation/README.md](./installation/README.md) for tool selection and version pinning.