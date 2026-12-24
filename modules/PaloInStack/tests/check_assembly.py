#!/usr/bin/env python3
"""Compare independent child fixtures with the stack and verify its dependency graph.

Inputs are mock-plan logs, provider schema and terraform graph output, never
consumer state. Computed mock metadata is excluded; configured attributes,
stable addresses, time anchors and every public output are checked separately.
"""
import argparse
import json
from pathlib import Path
import re


def read_plans(path):
    plans, summary = {}, None
    with path.open(encoding="utf-8-sig") as stream:
        for line in stream:
            event = json.loads(line)
            if event.get("type") == "test_plan":
                plans[event["@testrun"]] = event["test_plan"]
            if event.get("type") == "test_summary":
                summary = event["test_summary"]
    if not summary or summary["status"] != "pass" or summary["passed"] < 15:
        raise AssertionError(f"Assembly tests did not all pass: {summary}")
    return plans


def managed(plan):
    return {r["address"]: r for r in plan.get("resource_changes", []) if r["mode"] == "managed"}


def project(block, value):
    if not isinstance(value, dict):
        return value
    result = {k: value[k] for k, a in block.get("attributes", {}).items()
              if not a.get("computed") and k in value}
    for k, nested in block.get("block_types", {}).items():
        if k in value:
            result[k] = [project(nested["block"], v) for v in value[k]] if isinstance(value[k], list) else value[k]
    return result


def configuration(resource, schemas):
    schema = schemas[resource["provider_name"]]["resource_schemas"][resource["type"]]["block"]
    change = resource["change"]
    result = {k: project(schema, change.get(k, {})) for k in ("after", "after_unknown")}
    if resource["type"] in ("time_static", "time_offset"):
        result["anchor"] = {k: change["after"].get(k) for k in ("id", "rfc3339")}
    return result


def check(plans, schemas, graph, fixture):
    foundation = managed(plans["foundation"])
    expected = {}
    for component in ("vault", "access", "key", "des"):
        for old, resource in managed(plans["legacy_" + component]).items():
            if not old.startswith("module.subject."):
                raise AssertionError(f"Unexpected standalone fixture address: {old}")
            address = "module." + component + "." + old.removeprefix("module.subject.")
            expected[address] = configuration(resource, schemas)
    actual = {k: configuration(v, schemas) for k, v in foundation.items()}
    if actual != expected:
        delta = [k for k in actual.keys() | expected.keys() if actual.get(k) != expected.get(k)]
        raise AssertionError(f"Foundation differs from the four prefixed child calls: {delta}")
    if len(foundation) != 13:
        raise AssertionError(f"Expected 13 foundation resources, got {len(foundation)}")
    vault = foundation["module.vault.module.kv.azurerm_key_vault.this"]["change"]["after"]
    pe = foundation['module.vault.module.pe.azurerm_private_endpoint.this["this"]']["change"]["after"]
    if vault["public_network_access_enabled"] or not vault["rbac_authorization_enabled"] or not vault["purge_protection_enabled"]:
        raise AssertionError("The composed vault must remain private, RBAC-enabled and purge-protected")
    connection = pe["private_service_connection"][0]
    if connection["private_connection_resource_id"] != fixture["vault_id"] or connection["subresource_names"] != ["vault"]:
        raise AssertionError("The PE must target the composed vault")
    if pe["private_dns_zone_group"][0]["private_dns_zone_ids"] != fixture["stack_inputs"]["vault"]["private_dns_zone_ids"]:
        raise AssertionError("The vault PE must retain the supplied DNS zones")
    for run in ("foundation_without_appliance_inputs", "null_flag", "enabled", "enabled_without_facade", "enabled_explicit_rules"):
        current = managed(plans[run])
        for address, value in actual.items():
            if address not in current or configuration(current[address], schemas) != value:
                raise AssertionError(f"{run} changes foundation resource {address}")
        if any(not k.startswith("module.appliances[0].") for k in current.keys() - foundation.keys()):
            raise AssertionError("Only appliance resources may be added by the flag")
    generated = managed(plans["foundation_generated_des_name"])
    old_generated = {"module.des." + k.removeprefix("module.subject."): configuration(v, schemas)
                     for k, v in managed(plans["legacy_des_generated_name"]).items()}
    if {k: configuration(v, schemas) for k, v in generated.items() if k.startswith("module.des.")} != old_generated:
        raise AssertionError("Generated DES Naming/time resources changed beyond the module.des prefix")

    enabled = managed(plans["enabled"])
    added = {k.removeprefix("module.appliances[0]."): v for k, v in enabled.items() if k not in foundation}
    allowed = {"time_static.time", "random_password.admin[0]", "azurerm_key_vault_secret.admin_password[0]",
               "azurerm_public_ip.untrust[0]", "azurerm_lb.untrust[0]", "azurerm_lb_backend_address_pool.untrust[0]", "azurerm_lb_probe.untrust[0]"}
    for key in ("in-01", "in-02"):
        allowed |= {f'azurerm_network_interface.{nic}["{key}"]' for nic in ("mgmt", "untrust", "trust")}
        allowed |= {f'azurerm_linux_virtual_machine.this["{key}"]', f'azurerm_network_interface_backend_address_pool_association.untrust["{key}"]'}
    if added.keys() != allowed:
        raise AssertionError(f"Unexpected appliance resources: {added.keys() ^ allowed}")
    pip = added["azurerm_public_ip.untrust[0]"]["change"]["after"]
    if pip["sku"] != "Standard" or pip["allocation_method"] != "Static" or set(pip["zones"]) != {"1", "2", "3"}:
        raise AssertionError("Facade must use a Standard static three-zone public IP")
    if added["azurerm_lb.untrust[0]"]["change"]["after"]["sku"] != "Standard":
        raise AssertionError("Facade LB must be Standard")
    for key, firewall in fixture["stack_inputs"]["appliances"]["firewalls"].items():
        vm = added[f'azurerm_linux_virtual_machine.this["{key}"]']["change"]["after"]
        if vm["os_disk"][0]["disk_encryption_set_id"] != fixture["des_id"] or vm["zone"] != firewall["zone"]:
            raise AssertionError("Both zonal VMs must consume this stack's DES")
        if vm["allow_extension_operations"] or not vm["provision_vm_agent"] or not vm["encryption_at_host_enabled"]:
            raise AssertionError("Appliance/host-encryption guard changed")
        if vm["source_image_reference"][0]["version"] != "12.1.706" or vm["tags"]["PanosVersion"] != "12.1.7-h6":
            raise AssertionError("The caller's confirmed PAN-OS/image values were not forwarded")
        for nic in ("mgmt", "untrust", "trust"):
            attrs = added[f'azurerm_network_interface.{nic}["{key}"]']["change"]["after"]
            if attrs["ip_configuration"][0]["private_ip_address"] != firewall[nic + "_ip"]:
                raise AssertionError("Caller NIC IP changed")
            if attrs["ip_forwarding_enabled"] != (nic != "mgmt") or attrs["ip_configuration"][0]["public_ip_address_id"] is not None:
                raise AssertionError("Only traffic NICs may forward; NICs must not receive management public IPs")
    secret = added["azurerm_key_vault_secret.admin_password[0]"]["change"]
    if secret["after"]["key_vault_id"] != fixture["vault_id"] or secret["after"].get("value") is not None:
        raise AssertionError("Password storage must target the composed vault; fixtures must not contain a password")
    explicit = managed(plans["enabled_explicit_rules"])
    if set(explicit) - set(enabled) != {'module.appliances[0].azurerm_lb_rule.untrust["https"]', 'module.appliances[0].azurerm_lb_rule.untrust["udp"]'}:
        raise AssertionError("Only the two explicit TCP/UDP rules may be added")
    for address in explicit.keys() - enabled.keys():
        rule = explicit[address]["change"]["after"]
        if rule["protocol"] not in ("Tcp", "Udp") or not rule["disable_outbound_snat"] or min(rule["frontend_port"], rule["backend_port"]) <= 0:
            raise AssertionError("Public rules must not enable HA ports or implicit outbound SNAT")
    for run, expected_count in (("fresh_foundation_unknown_ids", 13), ("fresh_enabled_unknown_ids", 30)):
        if len(managed(plans[run])) != expected_count:
            raise AssertionError("Fresh private creation must plan with unknown resource IDs")

    output_names = {"key_vault_id", "key_vault_uri", "private_endpoint_id", "private_endpoint_ip", "access_role_assignment_ids", "key_versionless_id", "disk_encryption_set_id", "des_principal_id", "des_role_assignment_id",
                    "vm_ids", "vm_names", "mgmt_nic_ids", "untrust_nic_ids", "trust_nic_ids", "mgmt_private_ips", "untrust_private_ips", "trust_private_ips", "mgmt_ip_configuration_names", "untrust_ip_configuration_names", "trust_ip_configuration_names", "external_load_balancer_rule_ids", "external_public_ip_id", "external_public_ip_address", "external_load_balancer_id", "external_backend_pool_id"}
    for run in ("foundation", "enabled"):
        outputs = plans[run]["output_changes"]
        if outputs.keys() != output_names or any(v.get("after_sensitive") for v in outputs.values()):
            raise AssertionError("Outputs must be only the documented nonsensitive scalar/ID maps")

    edges = {}
    for a, b in re.findall(r'"([^"\n]+)"\s*->\s*"([^"\n]+)"', graph):
        edges.setdefault(a, set()).add(b)
    def reaches(a, b):
        pending, seen = ["[root] " + a + " (expand)"], set()
        target = "[root] " + b + " (expand)"
        while pending:
            item = pending.pop()
            if item == target:
                return True
            if item not in seen:
                seen.add(item)
                pending.extend(edges.get(item, []))
        return False
    vault = "module.vault.module.kv.azurerm_key_vault.this"
    pe = 'module.vault.module.pe.azurerm_private_endpoint.this'
    access = "module.access.azurerm_role_assignment.identities"
    key = "module.key.azurerm_key_vault_key.rotation_managed"
    des = "module.des.azurerm_disk_encryption_set.this"
    grant = "module.des.module.key_access.azurerm_role_assignment.this"
    for a, b in ((access, pe), (access, vault), (key, access), (key, pe), (des, key), (grant, des),
                 ("module.appliances.azurerm_linux_virtual_machine.this", grant),
                 ("module.appliances.azurerm_key_vault_secret.admin_password", grant),
                 ("module.appliances.azurerm_key_vault_secret.admin_password", access)):
        if not reaches(a, b):
            raise AssertionError(f"Missing complete prerequisite edge: {a} -> {b}")
    print("PASS: four prefix mappings, 13 unchanged foundation resources, preserved Naming/time, 17 appliance additions, fresh unknown-ID plans, safe outputs and full dependency graph.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("log", type=Path)
    p.add_argument("schema", type=Path)
    p.add_argument("graph", type=Path)
    args = p.parse_args()
    fixture = json.loads(Path(__file__).with_name("fixtures").joinpath("platform.json").read_text(encoding="utf-8"))
    check(read_plans(args.log), json.loads(args.schema.read_text(encoding="utf-8-sig"))["provider_schemas"], args.graph.read_text(encoding="utf-8-sig"), fixture)


if __name__ == "__main__":
    main()
