#!/usr/bin/env python3
"""Run mocked, plan-only tests and compare the configured resources across phases.

These are comparisons of fresh mock plans, not an Azure/state migration plan.
Inspect actual nested resources without adding production outputs solely for
testing. No backend, apply, import or state command.
"""
import argparse
import copy
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = {
    "PrivateEndpoint": "dns_ownership.tftest.hcl",
    "PaloCluster": "key_vault_network.tftest.hcl",
    "StorageAccountStack": "private_blob.tftest.hcl",
    "DnsResolver": "query_logging.tftest.hcl",
}


def resources(plan):
    return {
        item["address"]: {
            "type": item["type"],
            "provider": item["provider_name"],
            "after": item["change"]["after"],
            "unknown": item["change"]["after_unknown"],
        }
        for item in plan["resource_changes"] if item["mode"] == "managed"
    }


def differences(left, right, path=""):
    if isinstance(left, dict) and isinstance(right, dict):
        result = []
        for key in sorted(left.keys() | right.keys()):
            child = f"{path}/{key}"
            if key not in left or key not in right:
                result.append(child)
            else:
                result.extend(differences(left[key], right[key], child))
        return result
    if isinstance(left, list) and isinstance(right, list) and len(left) == len(right):
        return [difference for index, (a, b) in enumerate(zip(left, right))
                for difference in differences(a, b, f"{path}/{index}")]
    return [] if left == right else [path]


def require_same(left, right, description):
    delta = differences(left, right)
    if delta:
        raise ValueError(f"{description}: unexpected configuration differences: {delta}")


def check_plans(events, module):
    raw_plans = {
        event["@testrun"]: event["test_plan"]
        for event in events if event.get("type") == "test_plan"
        and event.get("@testfile", "").replace("\\", "/").endswith("/" + FIXTURES[module])
    }
    plans = {name: resources(plan) for name, plan in raw_plans.items()}
    if module == "PrivateEndpoint":
        baseline = plans["dns_legacy_default"]
        for mode in ("dns_legacy_false", "dns_legacy_null_flag"):
            require_same(baseline, plans[mode], "Legacy DNS defaults must be unchanged")
        empty = plans["dns_terraform_null"]
        attached = copy.deepcopy(plans["dns_terraform_group"])
        child_address = 'azapi_resource.private_dns_zone_group["kv"]'
        if set(attached) - set(empty) != {child_address}:
            raise ValueError("Attaching DNS must add exactly the DNS child address")
        child = attached.pop(child_address)
        require_same(empty, attached, "Attaching DNS must not change any PE or other resource")
        changed = copy.deepcopy(plans["dns_terraform_updated_zones"])
        updated_child = changed.pop(child_address)
        require_same(empty, changed, "Updating zones must not change any PE or other resource")
        expected = ["/after/body/properties/privateDnsZoneConfigs/0/properties/privateDnsZoneId"]
        if differences(child, updated_child) != expected:
            raise ValueError("A zone change must affect only the child zone ID, retaining child name/type/parent")
        print("DNS plan contracts: legacy defaults identical; attachment adds only the child; zone update changes only its body.")
    elif module == "PaloCluster":
        baseline = plans["kv_public_default"]
        for mode in ("kv_public_true", "kv_public_null"):
            require_same(baseline, plans[mode], "Explicit true/null must preserve the entire Palo plan")
        private = plans["kv_public_false"]
        vault_address = "module.kv[0].azurerm_key_vault.this"
        expected = [f"/{vault_address}/after/public_network_access_enabled"]
        delta = differences(baseline, private)
        if delta != expected:
            raise ValueError(f"Only the nested vault public-access flag may change: {delta}")
        for plan, public in ((baseline, True), (private, False)):
            vault = plan[vault_address]["after"]
            if vault["public_network_access_enabled"] is not public:
                raise ValueError("Public access flag was not forwarded to the actual KeyVault resource")
            if not all(vault[key] for key in ("purge_protection_enabled", "rbac_authorization_enabled", "enabled_for_disk_encryption")):
                raise ValueError("Key Vault encryption, RBAC or purge protection changed")
            acl = vault["network_acls"][0]
            if acl["bypass"] != "AzureServices" or acl["default_action"] != "Deny":
                raise ValueError("Trusted service bypass and Deny ACL must be retained")
        print("Palo plan contracts: only the nested KeyVault public-access flag differs; every other managed resource is identical.")
    elif module == "StorageAccountStack":
        baseline = plans["stack_default"]
        for mode in ("stack_explicit_defaults", "stack_null_defaults", "stack_dns_null", "stack_dns_removed"):
            require_same(baseline, plans[mode], "Default/empty DNS modes must preserve all managed resources")
        child_address = 'module.pe["blob"].azapi_resource.private_dns_zone_group["this"]'
        pe_address = 'module.pe["blob"].azurerm_private_endpoint.this["this"]'
        attached = copy.deepcopy(plans["stack_dns_attached"])
        if set(attached) - set(baseline) != {child_address}:
            raise ValueError("Storage DNS attachment must add exactly the existing child's DNS address")
        child = attached.pop(child_address)["after"]
        require_same(baseline, attached, "Adding/removing Storage DNS must not alter the PE or account")
        expected_body = {"properties": {"privateDnsZoneConfigs": [{
            "name": "privatelink.blob.core.windows.net",
            "properties": {"privateDnsZoneId": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"},
        }]}}
        require_same(expected_body, child["body"], "Storage DNS zones must reach the canonical AzAPI child")
        if child["type"] != "Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01" or child["name"] != "connectivity":
            raise ValueError("Storage DNS must retain its requested name and canonical resource type")
        known_parent = plans["stack_dns_parent"]
        if known_parent[child_address]["after"]["parent_id"] != known_parent[pe_address]["after"]["id"]:
            raise ValueError("Storage DNS must be a child of the existing PE address")
        # Compare account, lock, roles, naming and both account/wrapper timestamps
        # across every scenario, including bootstrap and static Blob + File PEs.
        def account_resources(plan):
            return {key: value for key, value in plan.items() if not key.startswith("module.pe[")}

        for name, plan in plans.items():
            require_same(account_resources(baseline), account_resources(plan), f"Storage settings changed in {name}")
            resource_output = raw_plans[name]["output_changes"]["resource"]
            storage = plan["module.storage.azurerm_storage_account.this"]
            require_same(storage["after"], resource_output["after"], "resource must relay the complete Storage object")
            require_same(storage["unknown"], resource_output["after_unknown"], "resource must relay computed Storage fields")
            if resource_output["after_sensitive"] is not True:
                raise ValueError("The complete Storage output must remain sensitive")
        print("Storage Stack contracts: defaults identical; DNS adds/removes only the child with exact parent/name/zones; all account resources and the sensitive output preserved.")
    else:
        baseline = plans["logging_default"]
        new_addresses = {
            "azapi_resource.query_logging_policy[0]",
            "azapi_resource.query_logging_vnet_link[0]",
            'module.query_logging_diagnostics.azurerm_monitor_diagnostic_setting.this["this"]',
        }

        def historical_outputs(name):
            return {key: value for key, value in raw_plans[name]["output_changes"].items()
                    if not key.startswith("query_logging_")}

        if set(baseline) & new_addresses:
            raise ValueError("Default DNS logging must create none of the optional resources")
        for mode in ("logging_null", "logging_removed"):
            require_same(baseline, plans[mode], "Disabling DNS logging must preserve every historical resource")
            require_same(historical_outputs("logging_default"), historical_outputs(mode), "Historical DNS outputs must be unchanged")
        for mode in ("logging_enabled", "logging_custom_diagnostic_name", "logging_null_diagnostic_name"):
            plan = plans[mode]
            if set(plan) - set(baseline) != new_addresses:
                raise ValueError("Logging may add only policy, VNet link and diagnostic; no security rules, domains, grants or workspaces")
            historical = {key: value for key, value in plan.items() if key not in new_addresses}
            require_same(baseline, historical, "Logging must not change the Resolver, endpoints, forwarding rules, locks or roles")
            require_same(historical_outputs("logging_default"), historical_outputs(mode), "Logging must retain historical outputs and types")
        # Optional+Computed in AzureRM: null configuration is unknown in a fresh
        # plan, not an asserted null response from Azure. These runs do not
        # override the diagnostic resource's computed attributes.
        diagnostic_address = 'module.query_logging_diagnostics.azurerm_monitor_diagnostic_setting.this["this"]'
        for mode in ("logging_custom_diagnostic_name", "logging_null_diagnostic_name", "logging_platform_inputs"):
            diagnostic = plans[mode][diagnostic_address]
            if diagnostic["after"].get("log_analytics_destination_type") is not None or diagnostic["unknown"].get("log_analytics_destination_type") is not True:
                raise ValueError("DNS diagnostics must leave destination type service-managed; do not force Dedicated or AzureDiagnostics")
        inbound = baseline["azurerm_private_dns_resolver_inbound_endpoint.this"]["after"]["ip_configurations"][0]
        if inbound["private_ip_allocation_method"] != "Dynamic" or inbound.get("private_ip_address") is not None:
            raise ValueError("Logging must not convert the existing dynamic inbound IP to static")
        print("DNS logging contracts: null creates nothing new; enabling adds only policy/link/diagnostic; disabling retains every historical resource/output and dynamic allocation.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--module", required=True, choices=FIXTURES)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    parser.add_argument("--directory", type=Path)
    parser.add_argument("--read-log", type=Path, help="Check a previously captured terraform test -json -verbose log")
    args = parser.parse_args()
    directory = args.directory or ROOT / "modules" / args.module
    for test in (directory / "tests").glob("*.tftest.hcl"):
        source = test.read_text(encoding="utf-8")
        runs = re.findall(r'(?m)^\s*run\s+"[^"]+"\s*\{', source)
        commands = re.findall(r"(?m)^\s*command\s*=\s*(\w+)", source)
        if len(runs) != len(commands) or any(value != "plan" for value in commands):
            raise ValueError(f"Every test must explicitly use command = plan: {test}")
        if 'mock_provider "azurerm"' not in source:
            raise ValueError(f"Missing Azure provider mock: {test}")
    if args.read_log:
        output = args.read_log.read_text(encoding="utf-8-sig")
    else:
        if not args.terraform:
            parser.error("Terraform is required")
        env = {key: value for key, value in os.environ.items()
               if not key.startswith(("ARM_", "AZURE_", "TG_", "GRAFANA_", "TF_CLI_ARGS"))}
        result = subprocess.run([args.terraform, "test", "-json", "-verbose"], cwd=directory,
                                env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
        output = result.stdout
        if result.returncode:
            for line in output.splitlines():
                event = json.loads(line)
                if event.get("type") == "diagnostic" or event.get("@level") == "error":
                    print(event.get("@message", "Terraform test failed"))
            print(result.stderr)
            raise SystemExit(result.returncode)
    events = [json.loads(line) for line in output.splitlines() if line.strip()]
    summary = next(event["test_summary"] for event in reversed(events) if event.get("type") == "test_summary")
    if summary["status"] != "pass" or summary["failed"] or summary["errored"]:
        raise ValueError(f"Terraform tests did not pass: {summary}")
    check_plans(events, args.module)
    print(f"Success! {summary['passed']} passed, {summary['failed']} failed (mocked plan tests + configuration comparisons).")


if __name__ == "__main__":
    main()
