# AI-Bootstrap

Bootstrap and configure a fresh Windows machine: install CLI tools, set up
PowerShell + Windows Terminal + VS Code, and import dotfiles.

## Prerequisites

- Windows 10/11
- Windows PowerShell 5.1 (built-in)
- [winget](https://aka.ms/getwinget) (App Installer)
- Internet access

## Install from zero

Run the scripts in this order. **`starter\start-tools.ps1` must run first.**

### 1. Install tools (first)

```powershell
powershell -ExecutionPolicy Bypass -File .\starter\start-tools.ps1
```

Installs the CLI tools via winget: `aws`, `az`, `git`, `gh`, `ntn` (Notion CLI),
`kubectl`, `helm`, `k9s`, `terraform`, `terragrunt`, `nodejs`, `uv`, `oh-my-posh`,
`fastfetch`, `ffmpeg`, and more. Also installs desktop apps via winget: Discord,
OBS Studio, Google Chrome, Steam, Telegram, Notion, VS Code, Stremio, TreeSize
Free, Thunderbird, PowerToys, VLC, WinRAR, Zalo, and qBittorrent. Docker Desktop
is included but commented out in `$TOOLS`; uncomment `"docker_desktop"` to
install it separately.
Versions are pinned in `installation\tool_versions.txt`; leave a value empty for
"latest". Each installer is idempotent. Some installers (Docker Desktop, Chrome,
OBS, VLC, WinRAR, TreeSize Free, Thunderbird, qBittorrent) prompt for UAC
elevation; run the script from an elevated PowerShell to avoid prompts.

### 2. Configure the machine (any order)

```powershell
# PowerShell prompt (Oh My Posh) + fastfetch + command completions + Windows Terminal settings
powershell -ExecutionPolicy Bypass -File .\starter\start-powershell.ps1

# Restore the VS Code profile from the GitHub gist (creates profile + installs extensions)
powershell -ExecutionPolicy Bypass -File .\starter\start-vscode.ps1

# Convert remote shell aliases into the PowerShell profile
powershell -ExecutionPolicy Bypass -File .\starter\start-aliases.ps1

# Restore OMP user config from .omp\agent (config.yml, models.yml)
powershell -ExecutionPolicy Bypass -File .\starter\start-ai-agent.ps1
```

`start-powershell.ps1` and `start-vscode.ps1` pull config from the sibling
`6. Workspace GENERAL` repo and/or a GitHub gist, so clone/point that repo too
(or accept the warnings if it's absent).

### 3. (Optional) Snapshot an existing machine

```powershell
powershell -ExecutionPolicy Bypass -File .\script\backup-vscode.ps1                              # VS Code profile -> gist
powershell -ExecutionPolicy Bypass -File .\.omp\skills\backup-terminal\backup-terminal.ps1        # Windows Terminal settings -> repos
powershell -ExecutionPolicy Bypass -File .\.omp\skills\backup-omp\backup-omp.ps1                  # OMP config.yml -> .omp/agent
```

## Layout

| Path | Purpose |
|------|---------|
| `starter/start-tools.ps1` | Installs CLI tools and desktop apps. Picks from the `$TOOLS` array; each tool maps to an installer in `installation/tools/`. |
| `starter/start-powershell.ps1` | Configures the PowerShell prompt (Oh My Posh) + fastfetch + command completions + Windows Terminal settings. |
| `starter/start-vscode.ps1` | Restores the VS Code profile from the remote gist [`b647ab8c220c5d39f23f41737a7ea8f1`](https://gist.github.com/khangtictoc/b647ab8c220c5d39f23f41737a7ea8f1) (creates the profile + installs extensions). |
| `starter/start-aliases.ps1` | Converts shell aliases fetched from the [`Productive-Workspace-Set-Up`](https://github.com/khangtictoc/Productive-Workspace-Set-Up) repo into the PowerShell profile. |
| `starter/start-ai-agent.ps1` | Restores the OMP user config snapshot from `.omp/agent/` into `~/.omp/agent/`. |
| `script/backup-vscode.ps1` | Exports the VS Code profile to the remote gist (reverse of `start-vscode.ps1`). |
| `.omp/skills/backup-terminal/` | OMP skill + `backup-terminal.ps1`: copies Windows Terminal `settings.json` into `configuration/` and the `6. Workspace GENERAL` repo. |
| `.omp/skills/backup-omp/` | OMP skill + `backup-omp.ps1`: copies OMP user `config.yml` from `~/.omp/agent/` into `.omp/agent/`. |
| `installation/tools/` | winget installers (`install_*.ps1`) + shared helpers (`common.ps1`). |
| `installation/tool_versions.txt` | winget version pinning (`KEY="x.y.z"`, empty = latest). |
| `script/` | Library scripts: VS Code profile export/import, `backup-vscode.ps1`, dev team setup, proxies. |
| `configuration/` | App config files (Windows Terminal, Rainmeter, Windhawk, custom CSS). |

Notes:

- **Aliases** are not stored here — `start-aliases.ps1` pulls them live from raw GitHub URLs in `Productive-Workspace-Set-Up`.
- **Tools** are chosen by the `$TOOLS` array in `start-tools.ps1`; each entry selects a `installation/tools/install_*.ps1` script.
- **VS Code profile** is configured from the remote gist `b647ab8c220c5d39f23f41737a7ea8f1`.

See `.claude/CLAUDE.md` for conventions and gotchas.
