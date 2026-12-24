#!/usr/bin/env python3
"""Validate Management, Identity and Security modules in an external, backend-free test directory.

Only fmt/init/validate/test/graph are invoked; every test run must use plan and
mock Azure/Grafana providers. Provider/module downloads may require registry
access. No consumer checkout, backend or state is modified.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
MODULES = ["LogAnalyticsAlerts", "AzureMonitorWorkspace", "Grafana", "Ampls",
           "FlowLogs", "GrafanaDashboards", "PrivateEndpointApprovals",
           "FinOpsHub", "StorageAccountStack", "StorageAccount",
           "DomainServices", "ManagedHsm", "ManagedHsmStack", "ManagedHsmRoleAssignments",
           "EntraDiagnosticSettings", "SecuritySentinel"]
GRAPH_PATHS = {
    "DomainServices": [("azapi_update_resource.ldap_security", "azurerm_active_directory_domain_service.this")],
    "ManagedHsmStack": [("azapi_update_resource.backup_identity_attachment", "module.hsm.azurerm_key_vault_managed_hardware_security_module.this"),
                        ("azapi_update_resource.backup_identity_attachment", "module.backup_identity.azurerm_user_assigned_identity.this")],
    "AzureMonitorWorkspace": [("azapi_resource.private_dns_zone_group", "azurerm_private_endpoint.this")],
    "Ampls": [("azapi_update_resource.dce_network", "module.private_endpoint.azurerm_private_endpoint.this"),
              ("azapi_update_resource.dce_network", "azurerm_monitor_private_link_scoped_service.this")],
    "FlowLogs": [("azapi_update_resource.traffic_analytics_dce_network", "data.azapi_resource_list.managed_traffic_analytics_rules"),
                 ("data.azapi_resource_list.managed_traffic_analytics_rules", "azurerm_network_watcher_flow_log.this")],
    "PrivateEndpointApprovals": [("azapi_resource_action.grafana_network_sync", "azapi_update_resource.approval")],
    "FinOpsHub": [("azurerm_eventgrid_event_subscription.ingestion_to_eventhub", "module.eventgrid_sender.azurerm_role_assignment.this"),
                  ("azurerm_eventgrid_event_subscription.manifests", "module.eventgrid_sender.azurerm_role_assignment.this"),
                  ("azurerm_data_factory_managed_private_endpoint.outbound", "azurerm_data_factory_integration_runtime_azure.private"),
                  ("azurerm_data_factory_linked_service_data_lake_storage_gen2.storage", "azurerm_data_factory_integration_runtime_azure.private"),
                  ("azurerm_kusto_script.hub_setup", "azurerm_kusto_script.manifest_ingestion"),
                  ("azurerm_data_factory_pipeline.msexports_etl", "azurerm_kusto_database_principal_assignment.manifest_status_viewer")],
}


def check_graph(dot, requirements):
    edges = {}
    for source, target in re.findall(r'"([^"\n]+)"\s*->\s*"([^"\n]+)"', dot):
        edges.setdefault(source, set()).add(target)
    for source, target in requirements:
        pending = [node for node in edges if source in node]
        visited = set()
        found = False
        while pending:
            node = pending.pop()
            if node in visited:
                continue
            visited.add(node)
            if target in node:
                found = True
                break
            pending.extend(edges.get(node, ()))
        if not found:
            raise ValueError(f"Missing Terraform graph dependency: {source} -> {target}")


def verify_module_graph(name, dot):
    check_graph(dot, GRAPH_PATHS.get(name, []))
    if name == "EntraDiagnosticSettings":
        resources = set(re.findall(r'"\[root\] ([^"\n]+) \(expand\)" \[label =', dot))
        if resources != {"azurerm_monitor_aad_diagnostic_setting.this"}:
            raise ValueError(f"Unexpected Entra diagnostic graph resources: {resources}")
        return sorted(resources)
    return None


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--graph-only", action="store_true", help="Check one already initialized CI module without repeating init/tests")
    parser.add_argument("--provider-lockfile", type=Path, help="Optional reviewed lockfile copied only into temporary modules")
    parser.add_argument("--provider-cache", type=Path)
    parser.add_argument("--module", action="append")
    args = parser.parse_args()
    if not args.terraform:
        parser.error("Terraform >= 1.12 must be installed")
    if args.graph_only:
        if len(args.module or []) != 1:
            parser.error("--graph-only requires exactly one --module")
        name = args.module[0]
        if name not in MODULES:
            print(f"No management graph contract for {name}")
            return
        dot = subprocess.check_output([args.terraform, "graph", "-type=plan"],
                                      cwd=ROOT / "modules" / name, text=True, encoding="utf-8")
        verify_module_graph(name, dot)
        print(f"PASS management graph contract: {name}")
        return
    if not args.work_dir or any(name not in MODULES for name in args.module or []):
        parser.error("A --work-dir and supported management modules are required")
    work = args.work_dir.resolve()
    if work.is_relative_to(ROOT) or work.exists():
        parser.error("Use a NEW work directory outside this repository")
    work.mkdir(parents=True)
    shutil.copytree(ROOT / "modules", work / "modules", ignore=shutil.ignore_patterns(
        ".terraform", ".terraform.lock.hcl", "*.tfstate*", "*.tfplan", "__pycache__"))
    env = {key: value for key, value in os.environ.items()
           if not key.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    cache = args.provider_cache or work / "provider-cache"
    cache.mkdir(parents=True, exist_ok=True)
    env.update(TF_PLUGIN_CACHE_DIR=str(cache.resolve()), TF_INPUT="false", TF_IN_AUTOMATION="true")
    report = []
    for name in args.module or MODULES:
        module = work / "modules" / name
        for test in (module / "tests").glob("*.tftest.hcl"):
            text = test.read_text(encoding="utf-8")
            runs = re.findall(r'(?m)^\s*run\s+"[^"]+"\s*\{', text)
            commands = re.findall(r'(?m)^\s*command\s*=\s*(\w+)', text)
            if len(commands) != len(runs) or any(command != "plan" for command in commands):
                raise ValueError("Every test run must explicitly select command = plan: " + str(test))
            if 'mock_provider "azurerm"' not in text and 'mock_provider "azapi"' not in text and 'mock_provider "grafana"' not in text:
                raise ValueError("Missing mock provider: " + str(test))
        if args.provider_lockfile:
            shutil.copyfile(args.provider_lockfile, module / ".terraform.lock.hcl")
        row = {"module": name, "commands": []}
        for command in (["fmt", "-check", "-recursive"], ["init", "-backend=false", "-input=false", "-no-color"],
                        ["validate", "-json"], ["test", "-no-color"], ["graph", "-type=plan"]):
            result = subprocess.run([args.terraform, *command], cwd=module, env=env,
                                    capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900)
            (work / f"{name}-{command[0]}.log").write_text(result.stdout + result.stderr, encoding="utf-8")
            row["commands"].append({"command": command[0], "exit_code": result.returncode})
            if result.returncode:
                print((result.stdout + result.stderr)[-10000:])
                raise SystemExit(f"{name}: {command[0]} failed; see {work}")
            if command[0] == "graph":
                inventory = verify_module_graph(name, result.stdout)
                row["verified_graph_paths"] = len(GRAPH_PATHS.get(name, []))
                if inventory is not None:
                    row["verified_resource_inventory"] = inventory
            if command[0] == "test":
                match = re.search(r"Success! (\d+) passed", result.stdout)
                row["tests_passed"] = int(match[1]) if match else None
        report.append(row)
        (work / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
