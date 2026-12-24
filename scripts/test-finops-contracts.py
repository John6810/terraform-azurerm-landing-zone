#!/usr/bin/env python3
"""Offline canonical asset/ADF contract tests. Does not execute KQL or Azure."""
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1] / "modules/FinOpsHub"
ASSETS = ROOT / "kql/manifest"
spec = importlib.util.spec_from_file_location("kql_tests", Path(__file__).with_name("run-finops-kql-tests.py"))
kql_tests = importlib.util.module_from_spec(spec)
spec.loader.exec_module(kql_tests)


def pipeline(name):
    text = (ROOT / "pipelines" / name).read_text(encoding="utf-8")
    return json.loads(re.sub(r"\$\{jsonencode\(([a-z_]+)\)\}", lambda m: json.dumps(m[1]), text))


def by_name(activities):
    return {activity["name"]: activity for activity in activities}


class FinOpsContracts(unittest.TestCase):
    def test_canonical_fragments_match_reviewed_baseline(self):
        baseline = json.loads((ASSETS / "baseline.json").read_text())
        for name, expected in baseline["sha256_lf"].items():
            with self.subTest(asset=name):
                text = (ASSETS / name).read_text(encoding="utf-8")
                self.assertEqual(hashlib.sha256(text.encode()).hexdigest(), expected,
                                 "Intentional KQL changes require reviewing the source baseline and fixtures")

    def test_schema_mapping_preserves_unique_columns(self):
        for kind in ("costs", "prices"):
            mapping = json.loads((ASSETS / (kind + "-mapping.json")).read_text())
            columns = [item["Column"] for item in mapping]
            self.assertEqual(len(columns), len(set(columns)))
            schema = (ASSETS / (kind + "-raw-schema.kql")).read_text()
            for column in columns:
                self.assertRegex(schema, r"\b" + re.escape(column) + r"\s*:")

    def test_pipeline_waits_for_every_valid_partition_before_manifest(self):
        for name in ("msexports_manifest.json.tftpl", "pricesheets_manifest.json.tftpl"):
            with self.subTest(pipeline=name):
                items = by_name(pipeline(name))
                loop = items["CopyManifestParts"]["typeProperties"]
                self.assertEqual(loop["items"]["value"], "@activity('ReadManifest').output.firstRow.blobs")
                copy = by_name(loop["activities"])["CopyExportPart"]
                self.assertFalse(copy["typeProperties"]["source"]["storeSettings"]["recursive"])
                lineage = copy["typeProperties"]["source"]["additionalColumns"]
                self.assertEqual({entry["name"] for entry in lineage},
                                 {"PlatformExportId", "PlatformExportRunId", "PlatformCopyRunId", "PlatformSourcePart"})
                path = copy["outputs"][0]["parameters"]["folderPath"]["value"]
                self.assertIn("pipeline().RunId", path)
                self.assertIn("runInfo.runId", path)
                self.assertIn("item().blobName", path)
                check = by_name(loop["activities"])["ValidatePartRows"]["typeProperties"]
                self.assertIn("rowsRead", check["expression"]["value"])
                self.assertIn("rowsCopied", check["expression"]["value"])
                self.assertEqual(check["ifFalseActivities"][0]["type"], "Fail")
                self.assertEqual(items["PublishManifest"]["dependsOn"],
                                 [{"activity": "CopyManifestParts", "dependencyConditions": ["Succeeded"]}])

    def test_adx_completeness_is_required_before_success(self):
        for name in ("msexports_manifest.json.tftpl", "pricesheets_manifest.json.tftpl"):
            items = by_name(pipeline(name))
            wait = items["WaitForCompleteExport"]
            self.assertEqual(wait["dependsOn"][0]["activity"], "PublishManifest")
            nested = by_name(wait["typeProperties"]["activities"])
            query = nested["CheckExportReady"]["typeProperties"]["source"]["query"]["value"]
            self.assertIn("pipeline().RunId", query)
            self.assertIn("countif(IsReady)", query)
            self.assertIn("countif(IsRejected)", query)
            check = items["ValidateCompleteExport"]["typeProperties"]
            self.assertEqual(check["expression"]["value"], "@equals(variables('exportStatus'), 'ready')")
            self.assertEqual(check["ifFalseActivities"][0]["type"], "Fail")

    def test_price_readiness_is_scoped_to_exact_export_and_month(self):
        items = by_name(pipeline("msexports_manifest.json.tftpl"))
        wait = by_name(items["WaitForPriceSheet"]["typeProperties"]["activities"])
        query = wait["CheckPriceSheet"]["typeProperties"]["source"]["query"]["value"]
        self.assertIn("PlatformExportId =~", query)
        self.assertIn("expectedPriceExportId", query)
        self.assertIn("ExportMonth ==", query)
        self.assertIn("equals(activity('CheckPriceSheet').output.firstRow.Ready, 1)",
                      wait["SetPriceStatus"]["typeProperties"]["value"]["value"])

    def test_manifest_formats_and_scope_are_checked_before_copy(self):
        for name, kind in (("msexports_manifest.json.tftpl", "FocusCost"), ("pricesheets_manifest.json.tftpl", "PriceSheet")):
            check = by_name(pipeline(name))["ValidateManifest"]["typeProperties"]
            expression = check["expression"]["value"]
            for expected in (kind, "manifestVersion", "expectedExportId", "fileFormat", "blobCount", "dataRowCount"):
                self.assertIn(expected, expression)
            self.assertEqual(check["ifFalseActivities"][0]["type"], "Fail")

    def test_regression_queries_use_canonical_production_functions(self):
        queries = kql_tests.build_queries()
        for query in queries.values():
            self.assertNotIn("__PRODUCTION_FUNCTIONS__", query)
            self.assertNotIn("__SP_LOOKUP__", query)
            self.assertNotIn("${", query)
            self.assertNotRegex(query, r"(?m)^\.(?:set|create|alter|drop)")
        for case in ("new_partial_hidden", "smaller_correction_selected", "duplicate_part_rejected",
                     "conflicting_prices_not_minimum", "missing_price_unavailable",
                     "savings_plan_ambiguous_reference", "negative_savings_retained"):
            self.assertIn(case, queries["prices"])

    def test_no_consumer_source_surgery_or_environment_ids(self):
        for name in ("manifests.tf", "network.tf", "event_delivery.tf"):
            text = (ROOT / name).read_text()
            self.assertNotIn("regex(", text if name == "manifests.tf" else "")
            self.assertNotIn("platform_source_contract", text)
        for path in list(ASSETS.glob("*")) + list((ROOT / "pipelines").glob("*manifest*")):
            if path.name in ("baseline.json", "NOTICE.md"):
                continue
            text = path.read_text(encoding="utf-8")
            self.assertNotRegex(text, r"/subscriptions/[0-9a-fA-F-]{36}")
            self.assertNotIn("cf221f25-f990-5af6-f665-fdd5130a269f", text)

    def test_kql_runner_rejects_cloud_endpoints(self):
        for endpoint in ("https://example.kusto.windows.net", "http://10.0.0.1:8080", "http://user:pass@localhost"):
            with self.assertRaises(ValueError):
                kql_tests.local_endpoint(endpoint)
        self.assertEqual(kql_tests.local_endpoint("http://127.0.0.1:8080/"), "http://127.0.0.1:8080")


if __name__ == "__main__":
    unittest.main(verbosity=2)
