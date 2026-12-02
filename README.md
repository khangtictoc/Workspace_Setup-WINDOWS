# AI-Bootstrap

## Windows setup

- Run [start-tools.ps1](./start-tools.ps1) to install the selected Windows tools.
- Run [start-fonts.ps1](./start-fonts.ps1) separately to install fonts for the current user.
- Run [start-omposh.ps1](./start-omposh.ps1) separately to install/configure Oh My Posh and PowerShell enhancements.
- Run [start-aliases.ps1](./start-aliases.ps1) to convert aliases directly from the configured raw GitHub URLs and register them for new PowerShell sessions. The raw alias files are not saved locally.
- Run [start-vscode-settings.ps1](./start-vscode-settings.ps1) to download the shared VS Code user settings from the raw GitHub URL and overwrite the default profile (`%APPDATA%\Code\User\settings.json`) and every named profile. `-DryRun` lists the targets without writing.
- See [installation/README.md](./installation/README.md) for tool selection and version pinning.