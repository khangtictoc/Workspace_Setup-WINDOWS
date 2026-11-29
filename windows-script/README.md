# Windows Setup Scripts

`start-powershell.ps1` imports aliases as part of the Windows tool setup. You can also run `import-linux-aliases.ps1` directly to regenerate the current user's PowerShell alias loader.

- Run `..\start-fonts.ps1` to download and install the configured fonts for the current user. It does not require administrator rights.
- `import-linux-aliases.ps1` imports compatible aliases from `..\..\1.1 Productive Workspace\linux\alias` into the current user's PowerShell profile. Bash/Fish syntax, shell functions, Linux-only commands, duplicate names, and PowerShell name conflicts are skipped and summarized.

The alias importer writes its generated mapping and loader to the current user's PowerShell profile directory. Restart PowerShell to load imported aliases.
