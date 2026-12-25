---
name: overwhelmingly-positive-notion
description: Refresh the Overwhelmingly Positive Steam games list and sync it to the Notion database "Overwhelming Positive Games" on the page "Overwhelming Positive". Use when the user asks to update/sync the Overwhelmingly Positive Notion page.
---

# Overwhelmingly Positive → Notion

Scrapes the Overwhelmingly Positive filter (`?score=9`) on overwhelminglypositive.app and reconciles the Notion database on the page "Overwhelming Positive".

## Run

```bash
python ~/.claude/skills/overwhelmingly-positive-notion/scripts/update.py
```

## Notion layout

- Page: **Overwhelming Positive** (`43f3cff9-f15a-806c-9ce0-faf282d368dd`)
- Inline database: **Overwhelming Positive Games** (`43f3cff9-f15a-8116-a3ef-d904d01dfe41`)
- Data source: `43f3cff9-f15a-8180-8d9c-000bbb8126cf`
- Properties:
  - `Name` (title) — game name
  - `Played?` (checkbox) — ticked by hand on Notion

## What it does

1. Fetches every page of `https://www.overwhelminglypositive.app/?score=9&page=N` (4 threads, retries).
2. Validates the page header count and that every card has score 9.
3. Queries all existing rows in the data source.
4. Adds rows for new games (`Played?` unchecked). **Never overwrites `Played?`** on existing rows.
5. Trashes rows for games no longer in the Overwhelmingly Positive list.
6. Re-queries the data source and verifies every current game has a row.

Notion writes are throttled to ~3 requests/second with 429/5xx retry and backoff; a full re-seed of 1,704 rows takes several minutes, incremental updates finish quickly.

## Requirements

- `ntn` (Notion CLI) installed and authenticated (`ntn whoami`).
- Token read from `ntn auth token` at runtime (never hardcoded).
- Python 3 on PATH as `python`.

## Output

Prints scrape count, write progress, and `Updated Notion database <id> on page <id>: <N> rows (was <M>, +<added> added, -<removed> removed)`. Non-zero exit on scrape, API, or verification failure.
