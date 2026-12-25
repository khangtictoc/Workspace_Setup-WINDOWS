---
name: backup-omp
description: Back up the live OMP user config (~/.omp/agent/config.yml) into this repo (.omp/agent/config.yml). Use when the user asks to back up, snapshot, or save OMP settings after changing them.
---

# Back up OMP config

Copies `~/.omp/agent/config.yml` to `<repo>/.omp/agent/config.yml` using `backup-omp.ps1` bundled in this skill directory.

## When to use

- User changed OMP settings (`/settings`, `omp config set`, editing `config.yml`) and wants the repo snapshot updated.
- User asks to "back up OMP config" or "update the OMP backup".

## Run

Run from the repo root:

```powershell
# 1. Check what would change
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\backup-omp\backup-omp.ps1 -DryRun

# 2. Write the backup
powershell -NoProfile -ExecutionPolicy Bypass -File .\.omp\skills\backup-omp\backup-omp.ps1
```

Flags: `-Source <path>` (default `~/.omp/agent/config.yml`), `-Target <path>` (default `<repo>/.omp/agent/config.yml`), `-AllowSecrets` (bypass the secret guard).

## Verify

Confirm backup matches live:

```powershell
Compare-Object (Get-Content ~\.omp\agent\config.yml) (Get-Content .\.omp\agent\config.yml)
```

Or `diff -u .omp/agent/config.yml ~/.omp/agent/config.yml` in bash. No output = identical.

## Rules

- Only `config.yml` is backed up. Do not copy `agent.db`, `history.db`, `models.db`, caches, or sessions.
- Secret guard aborts on literal `apiKey` / `token` / `secret` / `password` values. Do not pass `-AllowSecrets` without asking the user first.
- Do not commit or push unless the user asks.
- Restore on a fresh machine is `starter\start-ai-agent.ps1`, not this skill.
