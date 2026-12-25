# CLAUDE.md

Guidance for working in this repository (AI-Bootstrap).

## What this repo is

A bootstrap + configuration kit for a fresh Windows machine. It installs CLI
tools via winget, configures PowerShell / Windows Terminal / VS Code, and can
snapshot a machine's config back into the repos.

It works alongside a sibling dotfiles repo at
`..\6. Workspace GENERAL` (the `Workspace_Setup-GENERAL` git repo), which holds
VS Code and Windows Terminal configs served via raw GitHub.

## Layout

- `starter/` — "apply" scripts, run once on a new machine (`start-*.ps1`).
- `script/` — library scripts: VS Code profile export/import, `backup-vscode.ps1`, dev team setup, proxies, repo clone.
- `.omp/skills/` — OMP project skills, each with `SKILL.md` + bundled scripts (`backup-omp`, `backup-terminal`).
- `installation/tools/` — winget installers (`install_*.ps1`) + `common.ps1` helpers.
- `installation/tool_versions.txt` — winget version pinning (`KEY="x.y.z"`).
- `configuration/` — app config files (Windows Terminal, Rainmeter, Windhawk, custom CSS).
- `.omp/agent/` — OMP user config snapshot (`config.yml`, `models.yml`), restored to `~/.omp/agent/` by `start-ai-agent.ps1`.
- `skills/`, `.omp/` — misc config/assets.

## Install-from-zero order (important)

1. `starter\start-tools.ps1` **first** — installs the CLI tools.
2. Then any `starter\start-*.ps1` (any order):
   - `start-powershell.ps1` — Oh My Posh prompt + fastfetch + command completions + Windows Terminal settings.
   - `start-vscode.ps1` — restore the VS Code profile from the gist.
   - `start-aliases.ps1` — convert remote shell aliases into the PowerShell profile.
   - `start-ai-agent.ps1` — restore OMP user config from `.omp/agent/` into `~/.omp/agent/`.
3. Snapshot current machine back to the repos: OMP skills `backup-omp` / `backup-terminal` (scripts under `.omp\skills\`), or `script\backup-vscode.ps1`.

## Conventions

- PowerShell 5.1 (`#requires -Version 5.1`), `$ErrorActionPreference = "Stop"`.
- Scripts in `starter/` live one level below the repo root; skill-bundled scripts in
  `.omp/skills/<name>/` live three levels below. Both MUST compute the repo root once at the top:
  ```powershell
  # starter/
  $RepoRoot = Split-Path $PSScriptRoot -Parent
  # .omp/skills/<name>/
  $RepoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
  ```
  then reference root resources via `$RepoRoot\...` (e.g.
  `Join-Path $RepoRoot "installation\tools"`). Do NOT use `$PSScriptRoot`
  directly for repo-root-relative paths from those subfolders.
- The sibling dotfiles repo is resolved as
  `Join-Path (Split-Path $RepoRoot -Parent) "6. Workspace GENERAL"`.
- Installers are idempotent (skip when the tool is already on PATH). Shared
  helpers live in `installation\tools\common.ps1`:
  `Install-WinGetPackage`, `Get-WinGetPackageVersion`, `Update-ProcessPath`,
  `Add-UserPathEntry`. Version pins map winget package IDs → `tool_versions.txt`
  keys inside `Get-WinGetPackageVersion`.
- Managed blocks written into the PowerShell profile use marker comment pairs
  `# >>> ... >>>` / `# <<< ... <<<` and are replaced idempotently on re-run.
- User-facing "apply" scripts prefer `-DryRun` switches where a dry run is useful.

## Gotchas

- winget package IDs are case-sensitive in `--exact` matching (e.g.
  `Fastfetch-cli.Fastfetch`, not lowercase).
- Windows Terminal settings live in an MSIX `LocalState` dir; back up only
  `settings.json`, never the transient `state.json`.
- `install_omp.ps1` is **Oh My Pi** (`omp`), a different tool from Oh My Posh
  (`install_ohmyposh.ps1`, binary `oh-my-posh.exe`).
