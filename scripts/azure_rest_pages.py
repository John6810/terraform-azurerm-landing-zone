#!/usr/bin/env python3
"""Collect an ARM list completely; never emit a partial result as complete."""
import argparse
import json
import subprocess
import sys
from urllib.parse import urlsplit


def read_page(url):
    response = subprocess.run(
        ["az", "rest", "--method", "GET", "--only-show-errors", "--url", url, "-o", "json"],
        capture_output=True, text=True, encoding="utf-8", check=True, timeout=120)
    return json.loads(response.stdout)


def collect(url, fetch=read_page):
    origin = urlsplit(url)
    if origin.scheme != "https" or origin.hostname != "management.azure.com" or origin.port not in (None, 443) or origin.username:
        raise ValueError("Expected an Azure public ARM HTTPS endpoint")
    seen, values = set(), []
    while url:
        target = urlsplit(url)
        if (target.scheme, target.netloc) != (origin.scheme, origin.netloc):
            raise ValueError("Continuation URL changed ARM origin")
        if url in seen:
            raise ValueError("Repeated continuation URL; collection is incomplete")
        seen.add(url)
        page = fetch(url)
        if not isinstance(page, dict) or not isinstance(page.get("value"), list):
            raise ValueError("ARM list response must contain a value array")
        values.extend(page["value"])
        url = page.get("nextLink")
        if url is not None and not isinstance(url, str):
            raise ValueError("Invalid nextLink")
    return {"value": values}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", required=True)
    args = parser.parse_args()
    try:
        result = collect(args.url)
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        print(f"ARM collection incomplete: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
