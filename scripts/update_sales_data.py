#!/usr/bin/env python3
"""Fetch public WoW Forever regional Sold/day data from TradeSkillMaster and build SalesData.lua.

Pricing data from TradeSkillMaster (https://tradeskillmaster.com).
Uses only the Python standard library so it runs directly in GitHub Actions.
"""

from __future__ import annotations

import argparse
import csv
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
import io
import json
from pathlib import Path
import re
import sys
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

BASE_URL = "https://public-data.tradeskillmaster.com/forever/{region}/region/items.csv"
EXPECTED_HEADER = [
    "itemId",
    "name",
    "marketValue",
    "historical",
    "avgSalePrice",
    "saleRate",
    "soldPerDay",
    "updatedAt",
]
MAX_CSV_BYTES = 8 * 1024 * 1024
MAX_SOURCE_AGE_SECONDS = 7 * 86400
BUNDLED_MAX_AGE_SECONDS = 14 * 86400
MIN_ITEMS = 100
MAX_ITEM_ID = 2147483647
MAX_SCALED = 2147483647000
VALID_REGION = re.compile(r"^[a-z]{2}$")


def parse_csv(raw: str, now: int) -> tuple[int, str, dict[int, int]]:
    text = raw.lstrip("\ufeff")
    if len(text.encode("utf-8")) > MAX_CSV_BYTES:
        raise ValueError("CSV payload exceeds size limit")
    reader = csv.reader(io.StringIO(text))
    try:
        header = next(reader)
    except StopIteration as exc:
        raise ValueError("Empty CSV payload") from exc
    if header != EXPECTED_HEADER:
        raise ValueError(f"Unexpected CSV header: {header!r}")

    stamp: str | None = None
    created: int | None = None
    daily: dict[int, int] = {}

    for line_no, row in enumerate(reader, start=2):
        if len(row) != 8:
            raise ValueError(f"Malformed CSV row {line_no}: expected 8 fields, got {len(row)}")
        raw_id, _, _, _, _, _, raw_sold, raw_date = row
        if not raw_id.isdigit():
            raise ValueError(f"Invalid item ID on row {line_no}: {raw_id!r}")
        item_id = int(raw_id)
        if item_id < 1 or item_id > MAX_ITEM_ID or item_id in daily:
            raise ValueError(f"Out-of-range or duplicate item ID on row {line_no}: {item_id}")

        if stamp is None:
            dt = datetime.strptime(raw_date, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
            created = int(dt.timestamp())
            stamp = raw_date
            if created > now + 300 or now - created > MAX_SOURCE_AGE_SECONDS:
                raise ValueError(f"Timestamp out of acceptable window: {raw_date}")
        elif raw_date != stamp:
            raise ValueError(f"Inconsistent updatedAt on row {line_no}: {raw_date!r} != {stamp!r}")

        if not raw_sold:
            continue
        try:
            amount = Decimal(raw_sold)
        except InvalidOperation as exc:
            raise ValueError(f"Invalid soldPerDay on row {line_no}: {raw_sold!r}") from exc
        if amount < 0 or amount > MAX_ITEM_ID:
            raise ValueError(f"Out-of-range soldPerDay on row {line_no}: {raw_sold!r}")
        scaled = int((amount * Decimal(1000)).quantize(Decimal("1"), rounding=ROUND_HALF_UP))
        if scaled > MAX_SCALED:
            raise ValueError(f"Scaled soldPerDay overflow on row {line_no}")
        if scaled > 0:
            daily[item_id] = scaled

    if created is None or stamp is None or len(daily) < MIN_ITEMS:
        raise ValueError(f"Too few positive soldPerDay entries: {len(daily)}")
    return created, stamp, daily


def fetch_region(region: str, now: int, timeout: int = 30) -> dict:
    if not VALID_REGION.fullmatch(region):
        raise ValueError(f"Unsupported region slug: {region!r}")
    url = BASE_URL.format(region=region)
    req = Request(url, headers={"User-Agent": "ForeverAddonsSalesUpdater/1.0"})
    try:
        with urlopen(req, timeout=timeout) as resp:
            if resp.status != 200:
                raise ValueError(f"HTTP {resp.status} for {region}")
            data = resp.read(MAX_CSV_BYTES + 1)
            if len(data) > MAX_CSV_BYTES:
                raise ValueError(f"Response too large for {region}")
            etag = resp.headers.get("ETag", "")
    except (HTTPError, URLError) as exc:
        raise RuntimeError(f"Failed to fetch {region}: {exc}") from exc

    created, stamp, daily = parse_csv(data.decode("utf-8"), now)
    return {
        "region": region,
        "created": created,
        "stamp": stamp,
        "etag": etag,
        "daily": daily,
    }


def render_lua(regions_data: list[dict], max_age: int = BUNDLED_MAX_AGE_SECONDS) -> str:
    lines = [
        "-- Pricing data from TradeSkillMaster (tradeskillmaster.com)",
        "-- Auto-generated regional Sold/day (thousandths per item ID) for WoW Forever.",
        "local _,A=...",
        f"A.bundledSales={{schema=1,flavor=\"forever\",maxAge={max_age},regions={{",
    ]
    for entry in sorted(regions_data, key=lambda item: item["region"]):
        region = entry["region"]
        created = entry["created"]
        daily = entry["daily"]
        lines.append(f"{region}={{created={created},daily=function() return {{")
        items = sorted(daily.items())
        chunk: list[str] = []
        for item_id, scaled in items:
            chunk.append(f"[{item_id}]={scaled}")
            if len(chunk) == 8:
                lines.append(",".join(chunk) + ",")
                chunk.clear()
        if chunk:
            lines.append(",".join(chunk) + ",")
        lines.append("} end},")
    lines.append("}}")
    lines.append("")
    return "\n".join(lines)


def write_atomic(path: Path, content: str) -> bool:
    path.parent.mkdir(parents=True, exist_ok=True)
    existing = path.read_text(encoding="utf-8") if path.exists() else None
    if existing == content:
        return False
    tmp = path.with_name(f".{path.name}.tmp")
    tmp.write_text(content, encoding="utf-8")
    tmp.replace(path)
    return True


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--regions",
        nargs="+",
        default=["eu", "us"],
        help="TSM Forever region slugs to fetch (default: eu us)",
    )
    parser.add_argument(
        "--output",
        action="append",
        required=True,
        help="Output SalesData.lua path (may be passed multiple times)",
    )
    parser.add_argument(
        "--metadata-json",
        help="Optional path to write summary metadata JSON",
    )
    args = parser.parse_args(argv)

    now = int(datetime.now(timezone.utc).timestamp())
    fetched = [fetch_region(r.lower(), now) for r in args.regions]
    lua_text = render_lua(fetched)

    changed_any = False
    for target in args.output:
        changed = write_atomic(Path(target), lua_text)
        changed_any = changed_any or changed
        status = "updated" if changed else "unchanged"
        print(f"{target}: {status} ({len(lua_text.encode('utf-8'))} bytes)")

    summary = {
        "changed": changed_any,
        "maxAge": BUNDLED_MAX_AGE_SECONDS,
        "regions": {
            entry["region"]: {
                "created": entry["created"],
                "stamp": entry["stamp"],
                "count": len(entry["daily"]),
            }
            for entry in fetched
        },
    }
    if args.metadata_json:
        write_atomic(Path(args.metadata_json), json.dumps(summary, indent=2, sort_keys=True) + "\n")
    print(json.dumps(summary, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
