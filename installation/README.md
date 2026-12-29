# Windows Tool Setup

Run `..\starter\start-tools.ps1` with Windows PowerShell 5.1. Edit the `$TOOLS` array near the top of that root-level script to choose which tools to install. Each tool has a corresponding script in `tools\`.

The setup uses winget for AWS CLI, Azure CLI, Git, GitHub CLI, Helm, k9s, kubectl, Node.js LTS, Notion CLI (`ntn`), Terraform, and Terragrunt. Set a version for any of these in `tool_versions.txt`, for example `AWS_CLI="2.42.5"`. An empty value such as `AWS_CLI=""` installs the latest version. The shared winget helper reads this file, so the individual tool installers do not need version-specific edits. If winget detects a package but reports that no applicable upgrade is available, the setup warns and keeps the existing installation; other winget errors still stop setup. Winget can only install versions available in its configured source.

Desktop apps are installed the same way from the `DESKTOP TOOLS` section of `$TOOLS` in `start-tools.ps1`:

| Tool | `$TOOLS` entry | winget package |
|------|----------------|----------------|
| Discord | `discord` | `Discord.Discord` |
| Docker Desktop | `docker_desktop` (commented out in `$TOOLS`) | `Docker.DockerDesktop` |
| OBS Studio | `obs` | `OBSProject.OBSStudio` |
| Google Chrome | `chrome` | `Google.Chrome` |
| Steam | `steam` | `Valve.Steam` |
| Telegram Desktop | `telegram` | `Telegram.TelegramDesktop` |
| Notion | `notion` | `Notion.Notion` |
| Visual Studio Code | `vscode` | `Microsoft.VisualStudioCode` |
| Stremio | `stremio` | `Stremio.Stremio` |
| TreeSize Free | `treesize` | `JAMSoftware.TreeSize.Free` |
| Thunderbird | `thunderbird` | `Mozilla.Thunderbird` |
| PowerToys | `powertoys` | `Microsoft.PowerToys` |
| VLC | `vlc` | `VideoLAN.VLC` |
| WinRAR | `winrar` | `RARLab.WinRAR` |
| Zalo | `zalo` | `VNGCorp.Zalo` |
| qBittorrent | `qbittorrent` | `qBittorrent.qBittorrent` |

FFmpeg (`ffmpeg`) is in the `DEV TOOLS` section and installs from `Gyan.FFmpeg`.

Docker Desktop is listed in the table but commented out in `$TOOLS`; uncomment `"docker_desktop"` to test or install it on its own. It needs administrator approval (UAC), WSL 2, and hardware virtualization; the installer may require a sign-out or restart before Docker runs. Machine-wide installers (Chrome, OBS, VLC, WinRAR, TreeSize Free, Thunderbird, qBittorrent) prompt for UAC elevation. Run `start-tools.ps1` from an elevated PowerShell to install without per-app prompts. Signing in and app configuration (Discord, Steam, Telegram, Notion, Chrome, Thunderbird, Zalo, qBittorrent, Stremio addons) remain manual after installation.

Notion CLI is installed from the `Notion.ntn` winget package (Windows x64 only). Select `notion_cli` in `$TOOLS` to run it; set the version with `NOTION_CLI` in `tool_versions.txt`. After installation, run `ntn login` to connect a Notion workspace.

OMP is installed separately using the PowerShell installer published at `https://omp.sh/install.ps1`. Select `omp` in `$TOOLS` to run it; the installer is skipped when the `omp` command is already available.

Herdr is installed with the PowerShell installer published at `https://herdr.dev/install.ps1`. Select `herdr` in `$TOOLS` to run it; the installer is skipped when the `herdr` command is already available. The installer places `herdr.exe` under `%LOCALAPPDATA%\Programs\Herdr\bin` and adds that directory to the current user's PATH.

Caveman (`@caveman-ai/cli`) is installed globally with npm, the install equivalent of `npx @caveman-ai/cli@latest`. Select both `nodejs` and `caveman` in `$TOOLS` (in that order). The installer is skipped when the `caveman` command is already available; the package is not controlled by `tool_versions.txt`. Install the agent skill separately with `caveman skills install --agent claude --user`.

Azure CLI extensions are configured separately in `tools\install_az_cli_extension.ps1` using the `$AZ_CLI_EXTENSIONS` array. The installer skips extensions that are already installed. Select both `az_cli` and `az_cli_extension` in `$TOOLS` to install Azure CLI and its configured extensions.

Kubectl plugins are configured in `tools\install_kubectl_plugins.ps1` using the `$KUBECTL_PLUGINS` array. It installs Krew if needed, then skips plugins that are already installed. Select `kubectl` and `kubectl_plugins` in `$TOOLS` to install kubectl and the configured plugins. The default plugins are `tree` and `view-secret`; `node-shell` is omitted because it does not offer a Windows installation. Krew requires symlink privileges on Windows, so `starter\start-tools.ps1` requests elevation only for the kubectl plugin installer; its output is captured in a transcript and displayed in the original window. If installation fails, the log is retained under `%TEMP%` and its path is shown. The other tools continue to install in the original non-elevated process. Velero's latest release tag is resolved from its GitHub release page, and the archive SHA-256 is checked against that release's `CHECKSUM` asset before installation. If the installed client already matches the latest release, the download is skipped; these non-winget tools are not controlled by `tool_versions.txt`.

Headroom (`headroom-ai`) is installed with `uv tool install --python 3.13 "headroom-ai[all]"`, which keeps it in an isolated app environment and lets uv download a managed CPython 3.13 when none is present, so no separate Python install is required. `headroom` requires `uv`, so select both `uv` and `headroom` in `$TOOLS` (in that order). `uv` is installed via winget (version key `UV` in `tool_versions.txt`). The `headroom` command is placed under `%USERPROFILE%\.local\bin`, which is added to the current user's PATH. The `headroom` installer is skipped when the `headroom` command is already available; the Headroom package itself is not controlled by `tool_versions.txt`.

Fonts are installed with three tools that must be selected together, in this order: `gem`, `fontist`, `fonts`. Winget has no packages for these fonts, so fontist (a RubyGem) is used. `gem` installs Ruby, which provides the `gem` command (version key `RUBY` in `tool_versions.txt`, pinned to the Ruby 3.4 series), and installs the MSYS2/MinGW toolchain with `ridk install`, which fontist's native dependencies such as brotli need to compile; this is a large download. `fontist` runs `gem install fontist` and updates its formulas (Git is required). `fonts` installs every font listed in the `$FONTS` array of `tools\install_fonts.ps1` (default: Geist, JetBrains Mono, Cascadia Code, Fira Code) for the current user with `fontist install --location=user` (no administrator rights), registers the font files under `HKCU\Software\Microsoft\Windows NT\CurrentVersion\Fonts` so Windows applications can see them, and notifies running applications. Add or remove names in `$FONTS` to change the set. Fontist and its fonts are not controlled by `tool_versions.txt`. Restart applications after installing fonts.

PowerShell enhancements are configured separately from the `$TOOLS` list: Oh My Posh with the `kushal` theme, fzf with PSFzf bindings, PSReadLine syntax highlighting and history predictions, and kubectl/Helm tab completion where those tools are installed. The setup updates the current-user, all-hosts PowerShell profile. Restart PowerShell to load profile changes.

winget, Windows `tar.exe`, internet access, and a compatible Windows AMD64 system are required. Some package installations may request elevation. If the `kushal` theme cannot be downloaded, setup warns and leaves Oh My Posh installed without adding its theme initialization to the profile.

Run `..\starter\start-tools.ps1` to install selected tools. Oh My Posh and PowerShell enhancements are separate: run `..\starter\start-powershell.ps1`. To read alias definitions directly from their configured raw GitHub URLs, convert compatible aliases, and register them for future PowerShell sessions, run `..\starter\start-aliases.ps1`. Raw source files are not saved locally; Bash/Fish syntax, shell functions, Linux-only commands, duplicate names, and PowerShell name conflicts are skipped and summarized. The generated kubectl alias set is large, so loading all compatible aliases may add some PowerShell startup time.

Run `..\starter\start-powershell.ps1` directly to install or configure Oh My Posh, its `kushal` theme, PSReadLine, fzf/PSFzf, fastfetch, and command completions without running the tool installer.
