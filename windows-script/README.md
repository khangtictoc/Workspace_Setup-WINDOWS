# Windows Setup Scripts

Run `import-linux-aliases.ps1` to generate or update the current user's PowerShell alias loader.

- Run `..\start-fonts.ps1` to download and install the configured fonts for the current user. It does not require administrator rights.
- `import-linux-aliases.ps1` imports compatible aliases from `..\..\1.1 Productive Workspace\linux\alias` into the current user's PowerShell profile. Bash/Fish syntax, shell functions, Linux-only commands, duplicate names, and PowerShell name conflicts are skipped and summarized.

The alias importer writes its generated mapping and loader to the current user's PowerShell profile directory. Restart PowerShell to load imported aliases.
