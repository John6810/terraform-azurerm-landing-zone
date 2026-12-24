"""Offline regressions for pipeline selection, outcomes, paging and reporting."""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import yaml

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import azure_rest_pages
import check_composition
import ci_modules
import checkov_gate
import release_metadata

spec = importlib.util.spec_from_file_location("management", ROOT / "scripts/test-management-modules.py")
management = importlib.util.module_from_spec(spec)
spec.loader.exec_module(management)
BASH = shutil.which("bash") or ("C:/Program Files/Git/bin/bash.exe" if os.name == "nt" else None)
ENV = {k: os.environ[k] for k in ("PATH", "SYSTEMROOT", "WINDIR", "TEMP", "TMP") if k in os.environ}


def bash(script, env=None, syntax=False):
    if not BASH:
        raise AssertionError("Bash is required for the offline pipeline tests")
    return subprocess.run([BASH, "-n" if syntax else "-s"], input=script,
                          env=ENV | (env or {}), cwd=ROOT, text=True,
                          encoding="utf-8", errors="replace", capture_output=True, timeout=30)


def steps(value):
    if isinstance(value, dict):
        if "bash" in value or "inlineScript" in value.get("inputs", {}):
            yield value
        for child in value.values():
            yield from steps(child)
    elif isinstance(value, list):
        for child in value:
            yield from steps(child)


def pipeline(name):
    return yaml.safe_load((ROOT / "pipelines" / name).read_text(encoding="utf-8"))


class SelectionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.write("Leaf", 'output "value" { value = "example" }')
        self.write("Caller", 'module "leaf" { source = "../Leaf" }')
        self.write("Stack", 'module "caller" { source = "../Caller" }')
        self.write("Other", '# module "fake" { source = "../Leaf" }\noutput "x" { value = "example" }')

    def write(self, name, text):
        path = self.root / "modules" / name / "main.tf"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def test_transitive_consumers_ignore_comments(self):
        self.assertEqual(ci_modules.select(self.root, ["modules/Leaf/main.tf"]), ["Caller", "Leaf", "Stack"])

    def test_deleted_primitive_still_selects_remaining_callers(self):
        (self.root / "modules/Leaf/main.tf").unlink()
        self.assertEqual(ci_modules.select(self.root, ["modules/Leaf/main.tf"]), ["Caller", "Stack"])

    def test_cycle_terminates(self):
        self.write("Leaf", 'module "stack" { source = "../Stack" }')
        self.assertEqual(ci_modules.select(self.root, ["modules/Leaf/main.tf"]), ["Caller", "Leaf", "Stack"])

    def test_shared_changes_and_schedule_select_all(self):
        for changed in (None, ["pipelines/ci-modules.yml"], ["pipelines/templates/install-terraform.yml"],
                        ["scripts/test-connectivity-private-access.py"], ["scripts/test-management-modules.py"]):
            with self.subTest(changed=changed):
                self.assertEqual(len(ci_modules.select(self.root, changed)), 4)

    def test_docs_only_selects_no_modules(self):
        self.assertEqual(ci_modules.select(self.root, ["README.md"]), [])

    def test_unparseable_dependency_graph_falls_back_to_full_sweep(self):
        self.write("Other", "invalid {")
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(len(ci_modules.select(self.root, ["modules/Leaf/main.tf"])), 4)

    def test_current_private_endpoint_consumers_and_waf_gate(self):
        selected = set(ci_modules.select(ROOT, ["modules/PrivateEndpoint/main.tf"]))
        self.assertTrue({"PrivateEndpoint", "KeyVaultStack", "StorageAccountStack", "WafStack",
                         "ApplicationGatewayManaged", "ApplicationGateway", "PaloInStack"} <= selected)
        self.assertLess(len(selected), len(ci_modules.catalogue(ROOT)))

    def test_matrix_keys_preserve_hyphenated_module_directories(self):
        names = ["KeyVault-Key", "KeyVault_Key", "1example", "x" * 110]
        matrix = ci_modules.matrix_for(names)
        self.assertEqual({row["MODULE"] for row in matrix.values()}, set(names))
        self.assertTrue(all(re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,99}", key) for key in matrix))
        self.assertEqual(matrix, ci_modules.matrix_for(names))

    def test_full_current_catalogue_produces_a_valid_matrix(self):
        names = ci_modules.catalogue(ROOT)
        matrix = ci_modules.matrix_for(sorted(names))
        self.assertEqual({row["MODULE"] for row in matrix.values()}, names)
        self.assertTrue(all(re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,99}", key) for key in matrix))


class PagingTests(unittest.TestCase):
    url = "https://management.azure.com/example?api-version=2025-01-01"
    next_url = url + "&page=2"

    def test_collects_later_pages_including_empty_first_page(self):
        pages = {self.url: {"value": [], "nextLink": self.next_url},
                 self.next_url: {"value": [{"id": "example"}], "nextLink": None}}
        self.assertEqual(azure_rest_pages.collect(self.url, pages.__getitem__), {"value": [{"id": "example"}]})

    def test_later_page_failure_never_returns_partial_success(self):
        def fetch(url):
            if url == self.url:
                return {"value": [{"id": "first"}], "nextLink": self.next_url}
            raise subprocess.CalledProcessError(1, ["fake-az"])
        with self.assertRaises(subprocess.CalledProcessError):
            azure_rest_pages.collect(self.url, fetch)

    def test_repeated_url_and_cross_origin_are_rejected(self):
        for next_link in (self.url, "https://example.invalid/page"):
            with self.subTest(next_link=next_link), self.assertRaises(ValueError):
                azure_rest_pages.collect(self.url, lambda url: {"value": [], "nextLink": next_link})

    def test_malformed_payload_is_not_an_empty_success(self):
        for payload in ({}, {"value": None}, {"value": [], "nextLink": 1}):
            with self.subTest(payload=payload), self.assertRaises(ValueError):
                azure_rest_pages.collect(self.url, lambda url: payload)

    def test_cli_failure_has_no_json_output(self):
        stdout = io.StringIO()
        with patch.object(sys, "argv", ["pages", "--url", self.url]), patch.object(
                azure_rest_pages, "collect", side_effect=ValueError("incomplete")), contextlib.redirect_stdout(
                stdout), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(azure_rest_pages.main(), 1)
        self.assertEqual(stdout.getvalue(), "")


class CompositionTests(unittest.TestCase):
    def test_changed_ownership_is_detected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name in check_composition.CONTRACTS:
                directory = root / "modules" / name
                directory.mkdir(parents=True)
                required, _ = check_composition.CONTRACTS[name]
                text = "\n".join(f'module "{label}" {{ source = "{source}" resource_group_name = var.resource_group_name }}'
                                 for label, source in required.items())
                (directory / "main.tf").write_text(text, encoding="utf-8")
            self.assertEqual(check_composition.findings(root), [])
            path = root / "modules/KeyVaultStack/main.tf"
            path.write_text('resource "azurerm_key_vault" "unexpected_name" {}', encoding="utf-8")
            issues = check_composition.findings(root)
            self.assertTrue(any("Unexpected inline" in message for _, message in issues))
            self.assertTrue(any("module.kv" in message for _, message in issues))

    def test_advisory_and_strict_modes_with_ado_warnings(self):
        for strict, expected in ((False, 0), (True, 1)):
            stdout = io.StringIO()
            with patch.object(sys, "argv", ["composition"] + (["--strict"] if strict else [])), patch.object(
                    check_composition, "findings", return_value=[(ROOT / "example.tf", "Changed ownership")]), contextlib.redirect_stdout(stdout):
                self.assertEqual(check_composition.main(), expected)
            self.assertIn("##vso[task.logissue type=warning;sourcepath=example.tf]", stdout.getvalue())
            self.assertNotIn("::warning", stdout.getvalue())


class CheckovGateTests(unittest.TestCase):
    def report(self, failed=0, parsing=0):
        return {"check_type": "terraform", "summary": {"passed": 0, "failed": failed, "skipped": 0,
                                                         "parsing_errors": parsing, "resource_count": 0},
                "results": {"parsing_errors": ["example.tf"] if parsing else []}}

    def test_empty_baseline_result_is_valid_when_parsing_is_complete(self):
        self.assertEqual(checkov_gate.inspect_report(self.report()), (0, 0, []))

    def test_checkov_empty_baseline_summary_format(self):
        summary = self.report()["summary"] | {"checkov_version": "3.4.3"}
        self.assertEqual(checkov_gate.inspect_report(summary), (0, 0, []))
        summary["parsing_errors"] = 4
        self.assertEqual(checkov_gate.inspect_report(summary)[1], 4)

    def test_missing_or_malformed_report_is_rejected(self):
        for report in ([], {}, {"check_type": "terraform", "summary": {}},
                       {"check_type": "terraform", "summary": {"failed": False, "parsing_errors": 0}}):
            with self.subTest(report=report), self.assertRaises(ValueError):
                checkov_gate.inspect_report(report)

    def test_scanner_errors_findings_and_parse_failures_fail_closed(self):
        for code, failed, parsing, expected in ((0, 0, 0, 0), (0, 0, 1, 1), (1, 1, 0, 1), (2, 0, 0, 1)):
            with self.subTest(code=code, failed=failed, parsing=parsing), tempfile.TemporaryDirectory() as tmp:
                output = Path(tmp) / "report.json"
                def scan(*args, **kwargs):
                    json.dump(self.report(failed, parsing), kwargs["stdout"])
                    return subprocess.CompletedProcess(args[0], code)
                with patch.object(sys, "argv", ["gate", "--checkov", "fake-checkov", "--report", str(output)]), patch.object(
                        checkov_gate.subprocess, "run", side_effect=scan), contextlib.redirect_stdout(io.StringIO()):
                    self.assertEqual(checkov_gate.main(), expected)


class ReleaseTests(unittest.TestCase):
    def git(self, *args):
        if args[:2] == ("tag", "--merged"):
            return "v0.9.0\nv0.10.0\nKeyVault-v9.0.0\nv9.0.0\nv0.11.0-rc.1\nv0.11.0"
        return "example-commit"

    def test_only_lower_reachable_global_versions_are_selected(self):
        self.assertEqual(release_metadata.metadata("refs/tags/v0.11.0", self.git), ("v0.11.0", "v0.10.0"))

    def test_first_release_has_no_previous_tag(self):
        self.assertEqual(release_metadata.metadata("refs/tags/v0.1.0", self.git), ("v0.1.0", ""))

    def test_wrong_ref_or_mismatched_checkout_is_rejected(self):
        for ref in ("refs/heads/main", "refs/tags/v01.2.3", "refs/tags/v1.0.0;echo"):
            with self.subTest(ref=ref), self.assertRaises(ValueError):
                release_metadata.metadata(ref, self.git)
        with self.assertRaises(ValueError):
            release_metadata.metadata("refs/tags/v1.0.0", lambda *args: "head" if args[-1] == "HEAD" else "tag")

    def test_missing_tag_is_not_treated_as_first_release(self):
        with self.assertRaises(subprocess.CalledProcessError):
            release_metadata.metadata("refs/tags/v1.0.0",
                                      lambda *args: (_ for _ in ()).throw(subprocess.CalledProcessError(128, ["fake-git"])))


class PipelineTests(unittest.TestCase):
    def test_renovate_scan_publication_results(self):
        script = next(steps(pipeline("renovate.yml")))["bash"]
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        stub = '''cd "$TEST_DIR" || exit 1
        npx() {
          printf '%s' "$REPORT" > "$RENOVATE_RUN_REPORT"
          return "$CLI_STATUS"
        }
'''
        def report(branches):
            return json.dumps({"repositories": {"Modules/Modules": {"branches": branches}}})

        branches = [{"branchName": "renovate/example", "result": "error"}]
        deferred = [{"branchName": "renovate/deferred", "result": "pr-limit-reached"}]
        for payload, cli, expected, message in (
            (report(branches), 0, 1, "renovate/example"),
            (report([{"branchName": "pr-denied", "prBlockedBy": "Error"}]), 0, 1, "pr-denied"),
            (report([{"result": "error"}]), 0, 1, "unknown branch"),
            (report(deferred), 0, 0, ""), (report([]), 0, 0, ""),
            ("", 0, 1, "verify"), ("{}", 0, 1, "verify"), (report([]), 7, 7, "exit 7"),
        ):
            with self.subTest(payload=payload, cli=cli):
                run = bash(stub + script, {"TEST_DIR": Path(temp.name).as_posix(),
                           "REPORT": payload, "CLI_STATUS": str(cli),
                           "SYSTEM_TEAMPROJECT": "Modules", "BUILD_REPOSITORY_NAME": "Modules"})
                self.assertEqual(run.returncode, expected, run.stdout + run.stderr)
                self.assertIn(message, run.stdout)

    def test_watcher_ticket_outcomes(self):
        stub = r'''curl() {
          local url="${!#}" body=""
          while [[ $# -gt 1 ]]; do
            if [[ $1 == -o ]]; then body=$2; shift; fi
            shift
          done
          case "$url" in
            */wiql\?*) printf '%s' "$LOOKUP" > "$body"; printf '%s' "$LOOKUP_HTTP" ;;
            */workitems/\$Issue\?*)
              echo "create requested" >&2
              printf '%s' "$CREATED" > "$body"; printf '%s' "$CREATE_HTTP" ;;
            *) return 9 ;;
          esac
        }
        export -f curl
'''
        helper = 'bash scripts/ado-upsert-workitem.sh $MODE "example" dependency description'
        lookup = '{"workItems":[]}'
        denied = '{"typeKey":"PermissionDenied","message":"private diagnostic"}'
        env = {"SYSTEM_ACCESSTOKEN": "synthetic", "SYSTEM_COLLECTIONURI": "https://example.invalid",
               "SYSTEM_TEAMPROJECTID": "example", "TICKET_WORK_ITEM_TYPE": "Issue"}
        for mode, query, query_status, item, item_status, expected, create, message in (
            ("--required", lookup, "200", '{"id":7}', "201", 0, True, "created #7"),
            ("--required", '{"workItems":[{"id":7}]}', "200", "", "", 0, False, "already ticketed"),
            ("--required", "{}", "200", "", "", 1, False, "Invalid deduplication"),
            ("--required", denied, "403", "", "", 1, False, "HTTP 403, PermissionDenied"),
            ("--required", lookup, "200", denied, "400", 1, True, "HTTP 400, PermissionDenied"),
            ("--required", lookup, "200", "{}", "200", 1, True, "Invalid creation"),
            ("", lookup, "200", denied, "403", 0, True, "type=warning"),
        ):
            with self.subTest(mode=mode, query=query, item=item):
                run = bash(stub + helper, env | {"MODE": mode, "LOOKUP": query, "LOOKUP_HTTP": query_status,
                           "CREATED": item, "CREATE_HTTP": item_status})
                self.assertEqual(run.returncode, expected, run.stdout + run.stderr)
                self.assertEqual("create requested" in run.stderr, create)
                self.assertIn(message, run.stdout)
                self.assertNotIn("private diagnostic", run.stdout + run.stderr)

    def test_freshness_step_propagates_required_ticket_failure(self):
        step = next(s for s in steps(pipeline("renovate.yml"))
                    if "--check-registry" in s.get("bash", ""))
        self.assertEqual(step["env"]["TICKET_WORK_ITEM_TYPE"], "Issue")
        # Run the actual YAML command and Boards helper offline. A missing token
        # must fail a required ticket before the helper makes any HTTP request.
        mock_registry = """
import io, runpy, sys
from unittest.mock import patch
sys.argv = sys.argv[1:]
sys.path.insert(0, "scripts")
with patch("urllib.request.urlopen", return_value=io.BytesIO(b'{"version":"5.0.0"}')):
    runpy.run_path(sys.argv[0], run_name="__main__")
"""
        python = shlex.quote(Path(sys.executable).as_posix())
        stub = f'python3() {{ {python} -c {shlex.quote(mock_registry)} "$@"; }}\n'
        with tempfile.TemporaryDirectory() as directory:
            row = {"module": "Example", "provider": "hashicorp/azurerm", "constraint": "~> 4.0"}
            (Path(directory) / "provider-requirements.jsonl").write_text(json.dumps(row) + "\n", encoding="utf-8")
            run = bash(stub + step["bash"], {"BUILD_ARTIFACTSTAGINGDIRECTORY": Path(directory).as_posix(),
                                            "SYSTEM_ACCESSTOKEN": ""})
        self.assertNotEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertIn("type=error]ado-upsert: SYSTEM_ACCESSTOKEN is missing", run.stdout)
        self.assertIn("pinned ~> 4.x", run.stdout)

    def test_pr_target_fetch_failure_stops_detection(self):
        script = next(step["bash"] for step in steps(pipeline("ci-modules.yml")) if step.get("name") == "setmatrix")
        stub = '''git() {
          if [ "$1" = 'check-ref-format' ]; then return 0; fi
          return 17
        }
        python3() { echo 'DETECTOR SHOULD NOT RUN'; }
'''
        result = bash(stub + script, {"BUILD_REASON": "PullRequest", "SYSTEM_PULLREQUEST_TARGETBRANCH": "refs/heads/main", "SYSTEM_TOKEN": "synthetic"})
        self.assertEqual(result.returncode, 17)
        self.assertNotIn("DETECTOR SHOULD NOT RUN", result.stdout)

    def test_yaml_and_all_embedded_bash_syntax(self):
        for path in sorted((ROOT / "pipelines").rglob("*.yml")):
            document = yaml.safe_load(path.read_text(encoding="utf-8"))
            for step in steps(document):
                script = step.get("bash", step.get("inputs", {}).get("inlineScript", ""))
                result = bash(re.sub(r"\$\{\{.*?\}\}", "true", script), syntax=True)
                self.assertEqual(result.returncode, 0, f"{path}: {result.stderr}")

    def test_advisor_envelope_and_incomplete_coverage(self):
        script = next(steps(pipeline("advisor-retirement.yml")))["inputs"]["inlineScript"]
        payload = json.dumps({"value": [{"properties": {"impact": "High", "shortDescription": {"problem": "Example retirement"},
                                                       "impactedValue": "example-resource"}}]})
        stub = """az() {
          if [ "$1 $2" = 'account list' ]; then echo '00000000-0000-0000-0000-000000000001';
          elif [ "$1 $2" = 'account show' ]; then echo 'example-subscription';
          else return 99; fi
        }
"""
        for rc in (0, 1):
            mocked_reader = "python3() { printf '%s\\n' " + shlex.quote(payload) + "; return " + str(rc) + "; }\n"
            result = bash(stub + mocked_reader + script)
            self.assertEqual(result.returncode, 0, result.stderr)
            if rc:
                self.assertIn("coverage is incomplete", result.stdout)
                self.assertNotIn("all clear", result.stdout)
            else:
                self.assertIn("completed subscription scans: 1", result.stdout)
                self.assertIn("Example retirement", result.stdout)

    def test_management_graph_rejects_missing_prerequisite(self):
        edge = '"[root] azapi_update_resource.ldap_security (expand)" -> "[root] azurerm_active_directory_domain_service.this (expand)"'
        management.verify_module_graph("DomainServices", edge)
        with self.assertRaises(ValueError):
            management.verify_module_graph("DomainServices", "")


if __name__ == "__main__":
    unittest.main()
