"""Scrape Overwhelmingly Positive Steam games and sync them to a Notion database.

The Notion page "Overwhelming Positive" holds an inline database
("Overwhelming Positive Games") with two properties:

- Name    (title)     game name
- Played? (checkbox)  ticked by hand on Notion

This script reconciles rows: adds new games (Played? unchecked), keeps existing
rows and their Played? state untouched, and trashes rows no longer listed.

Requires the `ntn` Notion CLI installed and authenticated (`ntn whoami`).
"""

from __future__ import annotations

import concurrent.futures
import html
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

BASE_URL = "https://www.overwhelminglypositive.app/?score=9&page={}"
USER_AGENT = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126 Safari/537.36"
)
NOTION_PAGE_ID = "43f3cff9-f15a-806c-9ce0-faf282d368dd"
NOTION_DATABASE_ID = "43f3cff9-f15a-8116-a3ef-d904d01dfe41"
NOTION_DATA_SOURCE_ID = "43f3cff9-f15a-8180-8d9c-000bbb8126cf"
NOTION_API = "https://api.notion.com"
NOTION_VERSION = "2026-12-01"
NAME_PROPERTY = "Name"
PLAYED_PROPERTY = "Played?"

MAX_WORKERS = 4
RETRIES = 4
TIMEOUT_SECONDS = 30
NOTION_WORKERS = 4
NOTION_MAX_RPS = 3.0


# --------------------------------------------------------------------------- #
# Steam list scraping
# --------------------------------------------------------------------------- #


def fetch_page(page: int) -> tuple[int, str]:
    url = BASE_URL.format(page)
    for attempt in range(RETRIES):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=TIMEOUT_SECONDS) as resp:
                return page, resp.read().decode("utf-8", "replace")
        except Exception:
            if attempt == RETRIES - 1:
                raise
            time.sleep(1.5 * (attempt + 1))
    raise RuntimeError(f"unreachable: page {page}")


def parse_page(markup: str) -> tuple[int, int, int, list[str], list[str]]:
    text = re.sub(r"<[^>]+>", " ", markup)
    text = re.sub(r"\s+", " ", text)
    match = re.search(r"([\d,]+) games · page (\d+)/(\d+)", text)
    if not match:
        raise ValueError("page header not found (site layout changed?)")
    total = int(match.group(1).replace(",", ""))
    current_page = int(match.group(2))
    total_pages = int(match.group(3))

    raw_names = re.findall(
        r'data-testid="game-card".*?<h3[^>]*>(.*?)</h3>', markup, re.S
    )
    names = [
        html.unescape(re.sub(r"<[^>]+>", "", name)).strip() for name in raw_names
    ]
    scores = re.findall(r"--score:\s*var\(--color-score-(\d)\)", markup)
    return total, current_page, total_pages, names, scores


def scrape_games() -> list[str]:
    _, first_markup = fetch_page(1)
    total, _, total_pages, _, first_scores = parse_page(first_markup)
    if any(score != "9" for score in first_scores):
        raise ValueError("page 1 contains non-Overwhelmingly-Positive cards")

    pages: dict[int, str] = {1: first_markup}
    with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as pool:
        futures = {pool.submit(fetch_page, p): p for p in range(2, total_pages + 1)}
        for future in concurrent.futures.as_completed(futures):
            page, markup = future.result()
            pages[page] = markup

    names: list[str] = []
    for page in range(1, total_pages + 1):
        p_total, current_page, p_pages, p_names, p_scores = parse_page(pages[page])
        if (p_total, current_page, p_pages) != (total, page, total_pages):
            raise ValueError(f"unexpected header on page {page}")
        if any(score != "9" for score in p_scores):
            raise ValueError(f"page {page} contains non-Overwhelmingly-Positive cards")
        names.extend(p_names)

    if len(names) != total:
        raise ValueError(f"parsed {len(names)} games, header says {total}")
    return names


# --------------------------------------------------------------------------- #
# Notion API
# --------------------------------------------------------------------------- #


def ntn_command() -> list[str]:
    exe = shutil.which("ntn")
    if not exe:
        raise RuntimeError("ntn CLI not found on PATH. Install with: npm install -g ntn")
    if os.name == "nt" and exe.lower().endswith((".cmd", ".bat")):
        return [os.environ.get("COMSPEC", "cmd.exe"), "/d", "/s", "/c", exe]
    return [exe]


def notion_token() -> str:
    proc = subprocess.run(
        [*ntn_command(), "auth", "token"],
        text=True,
        encoding="utf-8",
        capture_output=True,
    )
    if proc.returncode != 0 or not proc.stdout.strip():
        raise RuntimeError(
            "Not authenticated for Notion. Run `ntn login` first. "
            f"({proc.stderr.strip()})"
        )
    return proc.stdout.strip()


_rate_lock = threading.Lock()
_next_request_at = 0.0


def _throttle() -> None:
    global _next_request_at
    interval = 1.0 / NOTION_MAX_RPS
    with _rate_lock:
        now = time.monotonic()
        when = max(now, _next_request_at)
        _next_request_at = when + interval
    delay = when - now
    if delay > 0:
        time.sleep(delay)


class Notion:
    def __init__(self) -> None:
        self._token = notion_token()

    def call(self, method: str, path: str, body: dict | None = None) -> dict:
        payload = json.dumps(body).encode("utf-8") if body is not None else None
        headers = {
            "Authorization": f"Bearer {self._token}",
            "Notion-Version": NOTION_VERSION,
            "Content-Type": "application/json",
        }
        for attempt in range(8):
            _throttle()
            req = urllib.request.Request(
                f"{NOTION_API}{path}", data=payload, headers=headers, method=method
            )
            try:
                with urllib.request.urlopen(req, timeout=60) as resp:
                    return json.loads(resp.read())
            except urllib.error.HTTPError as exc:
                detail = exc.read().decode("utf-8", "replace")
                if exc.code == 429 or exc.code >= 500:
                    if attempt == 7:
                        raise RuntimeError(
                            f"Notion {method} {path} failed {exc.code}: {detail}"
                        )
                    retry_after = exc.headers.get("Retry-After")
                    delay = float(retry_after) if retry_after else 1.0 * (attempt + 1)
                    time.sleep(delay)
                    continue
                raise RuntimeError(f"Notion {method} {path} failed {exc.code}: {detail}")
        raise RuntimeError("unreachable: notion retry loop")

    def query_all(self, data_source_id: str) -> list[dict]:
        rows: list[dict] = []
        cursor: str | None = None
        while True:
            body: dict = {"page_size": 100}
            if cursor:
                body["start_cursor"] = cursor
            page = self.call("POST", f"/v1/data_sources/{data_source_id}/query", body)
            rows.extend(page.get("results", []))
            if not page.get("has_more"):
                return rows
            cursor = page.get("next_cursor")

    def create_row(self, data_source_id: str, name: str) -> None:
        self.call(
            "POST",
            "/v1/pages",
            {
                "parent": {"type": "data_source_id", "data_source_id": data_source_id},
                "properties": {
                    NAME_PROPERTY: {"title": [{"text": {"content": name}}]},
                    PLAYED_PROPERTY: {"checkbox": False},
                },
            },
        )

    def trash_row(self, page_id: str) -> None:
        self.call("PATCH", f"/v1/pages/{page_id}", {"in_trash": True})


def row_name(row: dict) -> str:
    blocks = row.get("properties", {}).get(NAME_PROPERTY, {}).get("title", [])
    return "".join(block.get("plain_text", "") for block in blocks).strip()


def sync_rows(notion: Notion, names: list[str]) -> tuple[int, int, int]:
    existing_rows = notion.query_all(NOTION_DATA_SOURCE_ID)
    existing: dict[str, dict] = {}
    duplicates: list[str] = []
    for row in existing_rows:
        name = row_name(row)
        if name in existing:
            duplicates.append(row["id"])
        else:
            existing[name] = row

    wanted = set(names)
    to_create = [name for name in names if name not in existing]
    to_trash = [row["id"] for name, row in existing.items() if name not in wanted]
    to_trash.extend(duplicates)

    def create(name: str) -> None:
        notion.create_row(NOTION_DATA_SOURCE_ID, name)

    def trash(page_id: str) -> None:
        notion.trash_row(page_id)

    with concurrent.futures.ThreadPoolExecutor(max_workers=NOTION_WORKERS) as pool:
        futures = [pool.submit(create, name) for name in to_create]
        futures += [pool.submit(trash, page_id) for page_id in to_trash]
        for i, future in enumerate(concurrent.futures.as_completed(futures), 1):
            future.result()
            if i % 100 == 0 or i == len(futures):
                print(f"  Notion writes: {i}/{len(futures)}", flush=True)

    return len(to_create), len(to_trash), len(existing_rows)


def main() -> int:
    names = scrape_games()
    print(f"Scraped {len(names)} Overwhelmingly Positive games", flush=True)

    notion = Notion()
    created, trashed, before = sync_rows(notion, names)

    rows = notion.query_all(NOTION_DATA_SOURCE_ID)
    after = {row_name(row) for row in rows}
    missing = sorted(set(names) - after)
    if missing:
        raise RuntimeError(f"Notion verification failed; missing rows: {missing[:5]}")

    print(
        f"Updated Notion database {NOTION_DATABASE_ID} on page {NOTION_PAGE_ID}: "
        f"{len(rows)} rows (was {before}, +{created} added, -{trashed} removed)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
