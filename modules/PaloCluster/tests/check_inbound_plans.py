#!/usr/bin/env python3
"""Compare consumer compatibility and public-facade scope in mocked plan logs.

Pass the old revision's key_vault_network test log and the current full log.
No Terraform command, credentials or state is accessed by this reader.
"""
import argparse
import importlib.util
import json
from pathlib import Path


def read(path):
    plans, summary = {}, None
    with path.open(encoding="utf-8-sig") as stream:
        for line in stream:
            if not line.strip():
                continue
            event = json.loads(line)
            if event.get("type") == "test_summary":
                summary = event["test_summary"]
            if event.get("type") == "test_plan":
                outputs = json.dumps(event["test_plan"].get("output_changes", {}))
                if any(secret in outputs for secret in ("IN-Only-Mock-Password-42!", "IN-Explicit-Mock-Password-42!")):
                    raise AssertionError("A password was exposed through a module output")
                file = event.get("@testfile", "").replace("\\", "/")
                if file.endswith(("/key_vault_network.tftest.hcl", "/inbound.tftest.hcl")):
                    plans[event["@testrun"]] = event["test_plan"]
    if not summary or summary["status"] != "pass":
        raise AssertionError(f"Tests did not pass: {summary}")
    return plans


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("current", type=Path)
    args = parser.parse_args()
    spec = importlib.util.spec_from_file_location("contracts", Path(__file__).resolve().parents[3] / "scripts/test-connectivity-private-access.py")
    checks = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(checks)
    old, new = read(args.baseline), read(args.current)
    moved = {a: a + "[0]" for a in ("azurerm_lb.trust", "azurerm_lb_backend_address_pool.trust", "azurerm_lb_probe.trust", "azurerm_lb_rule.ha_ports")}
    added_outputs = {"mgmt_nic_ids", "untrust_nic_ids", "trust_nic_ids", "mgmt_ip_configuration_names",
                     "untrust_ip_configuration_names", "trust_ip_configuration_names", "external_public_ip_id",
                     "external_public_ip_address", "external_load_balancer_id", "external_backend_pool_id", "external_load_balancer_rule_ids"}
    for name in ("kv_public_default", "kv_public_true", "kv_public_null", "kv_public_false"):
        before = {moved.get(address, address): value for address, value in checks.resources(old[name]).items()}
        checks.require_same(before, checks.resources(new[name]), name + " existing managed resources")
        before_outputs, after_outputs = old[name]["output_changes"], new[name]["output_changes"]
        if after_outputs.keys() - before_outputs.keys() != added_outputs or before_outputs.keys() - after_outputs.keys():
            raise AssertionError("Unexpected output addition/removal")
        checks.require_same(before_outputs, {k: after_outputs[k] for k in before_outputs}, name + " existing outputs")
    base = checks.resources(new["in_external_generated_password"])
    public = checks.resources(new["public_no_rules"])
    rules = checks.resources(new["public_explicit_rules"])
    expected_public = {"azurerm_public_ip.untrust[0]", "azurerm_lb.untrust[0]", "azurerm_lb_backend_address_pool.untrust[0]",
                       "azurerm_lb_probe.untrust[0]", 'azurerm_network_interface_backend_address_pool_association.untrust["in-01"]',
                       'azurerm_network_interface_backend_address_pool_association.untrust["in-02"]'}
    if public.keys() - base.keys() != expected_public or base.keys() - public.keys():
        raise AssertionError("Public facade must add only PIP/LB/pool/probe/two untrust associations")
    if rules.keys() - public.keys() != {'azurerm_lb_rule.untrust["tls"]', 'azurerm_lb_rule.untrust["service-udp"]'} or public.keys() - rules.keys():
        raise AssertionError("Only explicit incoming rules may be added; no outbound/NAT rule or implicit publication")
    # Resource-level NIC mocks generate volatile read-only metadata; their
    # configured subnet/IP/forwarding and ordered references are checked in HCL.
    # VM and initial-secret plans must be byte-for-byte unchanged by the facade.
    for address in base:
        if address.startswith(("azurerm_linux_virtual_machine.", "azurerm_key_vault_secret.")):
            checks.require_same(base[address], public[address], address + " without rules")
            checks.require_same(base[address], rules[address], address + " with rules")
    print("PASS: four historical full plans/outputs preserved modulo declared moves; only explicit IN facade resources added; no password outputs.")


if __name__ == "__main__":
    main()
