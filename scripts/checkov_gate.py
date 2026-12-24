#!/usr/bin/env python3
"""Fail a baseline scan on new findings, incomplete parsing or scanner errors."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def inspect_report(report):
    reports = report if isinstance(report, list) else [report]
    if not reports:
        raise ValueError("Checkov returned no Terraform report")
    failed = parsing = 0
    paths = []
    for item in reports:
        if not isinstance(item, dict):
            raise ValueError("Expected a Terraform Checkov report")
        if item.get("check_type") == "terraform":
            summary = item.get("summary", {})
            results = item.get("results", {})
        elif isinstance(item.get("checkov_version"), str) and "summary" not in item:
            # Checkov emits the summary directly when the accepted baseline
            # removes every result. Zero results are legitimate in that case.
            summary, results = item, {}
        else:
            raise ValueError("Expected a Terraform Checkov report")
        for key in ("passed", "failed", "skipped", "parsing_errors", "resource_count"):
            if type(summary.get(key)) is not int or summary[key] < 0:
                raise ValueError(f"Missing or invalid Checkov summary.{key}")
        failed += summary["failed"]
        parsing += summary["parsing_errors"]
        paths.extend(results.get("parsing_errors", []))
    return failed, parsing, paths


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checkov", default=shutil.which("checkov"))
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    if not args.checkov:
        parser.error("Checkov is required")
    args.report.parent.mkdir(parents=True, exist_ok=True)
    command = [args.checkov, "--directory", "modules/", "--config-file", str(ROOT / ".checkov.yaml"),
               "--baseline", str(ROOT / ".checkov.baseline"), "--framework", "terraform", "--output", "json"]
    with args.report.open("w", encoding="utf-8") as output:
        result = subprocess.run(command, cwd=ROOT, stdout=output, check=False)
    try:
        failed, parsing, paths = inspect_report(json.loads(args.report.read_text(encoding="utf-8-sig")))
    except (ValueError, TypeError, AttributeError) as error:
        print(f"##vso[task.logissue type=error]Invalid Checkov report: {error}")
        return 1
    print(f"Checkov baseline: {failed} new finding(s), {parsing} parsing error(s). Report: {args.report}")
    for path in paths:
        print(f"Parsing error: {path}")
    if result.returncode or failed or parsing or paths:
        print("##vso[task.logissue type=error]Checkov regression gate failed: new findings, incomplete coverage or scanner error.")
        return 1
    print("No new findings; complete parsing coverage.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
