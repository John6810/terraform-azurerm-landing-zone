#!/usr/bin/env python3
"""Build production-function regression queries; optionally run on LOCAL Kusto.

No Azure credentials or cloud endpoints. --write-dir only prepares query files.
Execution requires an already running local Kusto test engine and database.
"""
import argparse
import ipaddress
import json
from pathlib import Path
import re
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1] / "modules/FinOpsHub"


def function_body(text, name):
    # Test adapter only: fixtures use local datatables rather than real database
    # tables. Production Terraform never extracts functions from source text.
    matches = re.findall(r"(?ms)^" + re.escape(name) + r"\(\)\r?\n(\{.*?^\})", text)
    if len(matches) != 1:
        raise ValueError("Expected exactly one canonical function: " + name)
    return matches[0]


def build_queries(root=ROOT):
    assets = root / "kql/manifest"
    read = lambda name: (assets / name).read_text(encoding="utf-8")
    source, costs = read("ingestion.kql.tftpl"), read("costs.kql")
    functions = ["let PlatformExportStatus = () " + function_body(source, "PlatformExportStatus") + ";"]
    for name in ("CostsLegacy", "PlatformReadyExports", "Costs"):
        body = function_body(costs, name).replace("database('Ingestion').PlatformExportStatus()", "PlatformExportStatus()")
        body = body.replace("database('Ingestion').PlatformCosts_final_v1_2", "PlatformCosts_final_v1_2")
        functions.append("let " + name + " = () " + body + ";")
    manifests = (root / "tests/fixtures/manifest-selection.tests.kql").read_text(encoding="utf-8")
    manifests = manifests.replace("__PRODUCTION_FUNCTIONS__", "\n".join(functions))

    source = read("prices.kql.tftpl")
    functions = ["let " + name + " = () " + function_body(source, name) + ";" for name in
                 ("PlatformPriceExportStatus", "PlatformReadyPriceExports", "PlatformPriceLookup")]
    functions += ["let Savings = () " + function_body(read("savings.kql"), "Savings") + ";",
                  "let PlatformPricingUnits = () " + function_body(read("pricing-units.kql"), "PlatformPricingUnits") + ";",
                  "let PriceUnitsUnderTest = () " + function_body(source, "PlatformOnDemandPrices").replace("PlatformPriceRows()", "PriceUnitRows()") + ";"]
    # The snippet is taken from the canonical transform actually used by the
    # module, not from a separately maintained implementation of the join.
    transform = read("prices-transform.kql")
    start = transform.index("| join kind=leftouter hint.strategy=shuffle (\n        prices\n")
    end = transform.index("    ) on tmp_SavingsPlanKey", start) + len("    ) on tmp_SavingsPlanKey")
    prices = (root / "tests/fixtures/prices-savings.tests.kql").read_text(encoding="utf-8")
    prices = prices.replace("__PRODUCTION_FUNCTIONS__", "\n".join(functions)).replace("__SP_LOOKUP__", transform[start:end])
    return {"manifests": manifests, "prices": prices}


def local_endpoint(value):
    parsed = urllib.parse.urlparse(value)
    host = parsed.hostname
    if parsed.scheme not in ("http", "https") or parsed.username or parsed.password:
        raise ValueError("Use a local HTTP(S) Kusto endpoint without credentials")
    if host != "localhost":
        try:
            if not ipaddress.ip_address(host).is_loopback:
                raise ValueError("Cloud/non-loopback endpoints are forbidden")
        except (ValueError, TypeError) as exc:
            raise ValueError("Only localhost or a loopback IP is allowed") from exc
    return value.rstrip("/")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write-dir", type=Path)
    parser.add_argument("--endpoint", help="Optional local Kusto engine URL; no cloud authentication")
    parser.add_argument("--database", help="Existing database in the local engine")
    args = parser.parse_args()
    queries = build_queries()
    if args.write_dir:
        args.write_dir.mkdir(parents=True, exist_ok=True)
        for name, query in queries.items():
            (args.write_dir / (name + ".kql")).write_text(query, encoding="utf-8")
    if not args.endpoint:
        print("Prepared canonical regression queries; KQL execution was NOT performed.")
        return
    if not args.database:
        parser.error("--database is required with --endpoint")
    endpoint = local_endpoint(args.endpoint)
    # Never follow a redirect from localhost to an external service.
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):
            raise ValueError("Kusto redirects are forbidden")
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
    for name, query in queries.items():
        request = urllib.request.Request(endpoint + "/v1/rest/query",
            data=json.dumps({"db": args.database, "csl": query}).encode(),
            headers={"Content-Type": "application/json"}, method="POST")
        with opener.open(request, timeout=180) as response:
            result = json.load(response)
        row = result["Tables"][0]["Rows"][0]
        print(json.dumps({"suite": name, "assertions": row[0], "failures": row[1], "details": row[2]}))
        if row[1] != 0:
            raise SystemExit("KQL regression failures: " + name)


if __name__ == "__main__":
    main()
