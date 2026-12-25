---
name: backup-terminal
description: Back up Windows Terminal settings.json from its MSIX LocalState directory into this repo and the Workspace GENERAL repo. Use when the user asks to back up or snapshot Windows Terminal settings.
---

# Back up Windows Terminal settings

Copies the live Windows Terminal `settings.json` to two targets using `backup-terminal.ps1` bundled in this skill directory:

- `<repo>/configuration/Window Terminal Settings/settings.json`
- `../6. Workspace GENERAL/windows-terminal/config/settings.json`

## When to use

- User changed Windows Terminal settings and wants the repo snapshots updated.
- User asks to "back up Windows Terminal settings".

## Run

Run from the repo root:

```powershell
# 1. Check what would be written
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\backup-terminal\backup-terminal.ps1 -DryRun

# 2. Write the backup
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\backup-terminal\backup-terminal.ps1
```

Flags: `-Source <path>`, `-BootstrapTarget <path>`, `-WorkspaceTarget <path>` to override defaults.

Default source:

```text
%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json
```

## Rules

- Back up only `settings.json`. Never copy the transient `state.json`.
- If the sibling `6. Workspace GENERAL` repo is absent, pass `-WorkspaceTarget` or tell the user; do not create a fake repo there silently.
- Do not commit or push unless the user asks.
