#!/usr/bin/env python3
"""Offline WAF contract gate used by CI; no Azure deployment or consumer state.

Runs mocked plans without Azure credentials/CLI, inspects configured attributes,
unknown IDs and dependency edges, then invokes native AzureRM synthetic diffs.
Only committed dummy fixtures are used. Init/provider downloads are separate.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

REPO = Path(__file__).resolve().parents[1]
NAMES = ("ApplicationGatewayManaged", "WafStack")


def read_plans(path, expected):
    plans, summary = {}, None
    for line in path.read_text(encoding="utf-8-sig").splitlines():
        event = json.loads(line)
        if event.get("type") == "test_plan":
            plans[event["@testrun"]] = event["test_plan"]
        if event.get("type") == "test_summary":
            summary = event["test_summary"]
        if event.get("diagnostic", {}).get("severity") == "error":
            raise AssertionError(event["diagnostic"].get("summary"))
    if not summary or summary["status"] != "pass" or summary["passed"] != expected:
        raise AssertionError(f"Expected {expected} successful mock scenarios: {summary}")
    return plans


def managed(plan):
    return {r["address"]: r for r in plan["resource_changes"] if r["mode"] == "managed"}


def attributes(resource):
    return resource["change"]["after"]


def project(block, value):
    if not isinstance(value, dict):
        return value
    result = {k: value[k] for k, a in block.get("attributes", {}).items()
              if not a.get("computed") and k in value}
    for k, b in block.get("block_types", {}).items():
        if k in value:
            result[k] = [project(b["block"], v) for v in value[k]] if isinstance(value[k], list) else value[k]
    return result


def configured(resource, schemas):
    schema = schemas[resource["provider_name"]]["resource_schemas"][resource["type"]]["block"]
    return {k: project(schema, resource["change"].get(k, {})) for k in ("after", "after_unknown")}


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def check_outputs(plan, names):
    outputs = plan["output_changes"]
    require(set(outputs) == set(names), "Only documented safe outputs may be exposed")
    require(not any(v.get("after_sensitive") for v in outputs.values()), "No sensitive output may escape")


def reaches(graph, source, target):
    edges = {}
    for a, b in re.findall(r'"([^"\n]+)"\s*->\s*"([^"\n]+)"', graph):
        edges.setdefault(a, set()).add(b)
    pending, seen = ["[root] " + source + " (expand)"], set()
    expected = "[root] " + target + " (expand)"
    while pending:
        node = pending.pop()
        if node == expected:
            return True
        if node not in seen:
            seen.add(node)
            pending.extend(edges.get(node, []))
    return False


def check_stack(plans, schemas, graph):
    base = managed(plans["foundation_unknown_ids"])
    expected = {
        "module.vault.time_static.time",
        "module.vault.module.kv.time_static.time",
        "module.vault.module.kv.azurerm_key_vault.this",
        "module.vault.module.pe.time_static.time",
        'module.vault.module.pe.azurerm_private_endpoint.this["this"]',
        "module.identity.time_static.time",
        "module.identity.azurerm_user_assigned_identity.this",
        'module.identity.module.role_assignments["certificates"].azurerm_role_assignment.this',
        'module.vault_diagnostics.azurerm_monitor_diagnostic_setting.this["vault"]',
    }
    require(set(base) == expected, "Foundation must contain only vault/PE/time/UAMI/certificate grant/optional diagnostics")
    kv = attributes(base["module.vault.module.kv.azurerm_key_vault.this"])
    require(kv["sku_name"] == "standard" and kv["rbac_authorization_enabled"] and kv["purge_protection_enabled"] and kv["soft_delete_retention_days"] == 90, "Vault defaults changed")
    require(not any(kv[k] for k in ("public_network_access_enabled", "enabled_for_disk_encryption", "enabled_for_deployment", "enabled_for_template_deployment")), "Private vault must not enable public/VM/deployment/template access")
    acl = kv["network_acls"][0]
    require(acl["default_action"] == "Deny" and acl["bypass"] == "None" and not acl["ip_rules"] and not acl["virtual_network_subnet_ids"], "No trusted-service, IP or service-endpoint bypass is allowed")
    grant = base['module.identity.module.role_assignments["certificates"].azurerm_role_assignment.this']
    values, unknown = attributes(grant), grant["change"]["after_unknown"]
    require(values["role_definition_name"] == "Key Vault Secrets User" and values["principal_type"] == "ServicePrincipal" and values["skip_service_principal_aad_check"], "Only the exact certificate-reader role may be granted")
    require(unknown.get("scope") is True and unknown.get("principal_id") is True, "First-plan vault scope and principal must remain genuinely unknown")
    pe = attributes(base['module.vault.module.pe.azurerm_private_endpoint.this["this"]'])
    require(pe["private_service_connection"][0]["subresource_names"] == ["vault"] and len(pe["private_dns_zone_group"]) == 1, "The vault PE/DNS must be composed")
    ds = attributes(base['module.vault_diagnostics.azurerm_monitor_diagnostic_setting.this["vault"]'])
    require({v["category"] for v in ds["enabled_log"]} == {"AuditEvent"} and ds.get("log_analytics_destination_type") is None, "Vault diagnostics use AuditEvent with the destination type left unset")
    simple = managed(plans["foundation_without_diagnostics"])
    require(set(base) - set(simple) == {'module.vault_diagnostics.azurerm_monitor_diagnostic_setting.this["vault"]'}, "Only diagnostics may disappear when disabled")
    allowed_additions = {
        "module.gateway[0].time_static.time",
        "module.gateway[0].azurerm_public_ip.this[0]",
        "module.gateway[0].azurerm_web_application_firewall_policy.this",
        "module.gateway[0].azurerm_application_gateway.this",
        'module.gateway[0].module.diagnostics.azurerm_monitor_diagnostic_setting.this["gateway"]',
    }
    for name in ("gateway_enabled", "gateway_configuration_changed"):
        current = managed(plans[name])
        require(set(current) - set(base) == allowed_additions, "Only gateway-owned resources may be added")
        for addr, value in base.items():
            require(configured(value, schemas) == configured(current[addr], schemas), f"Foundation changed at {addr}")
    names = ("key_vault_id", "key_vault_name", "key_vault_uri", "private_endpoint_id", "private_endpoint_ip",
             "identity_id", "identity_principal_id", "identity_client_id", "certificate_reader_role_assignment_id",
             "application_gateway_id", "waf_policy_id", "public_ip_address", "public_ip_id")
    for name in ("foundation_unknown_ids", "gateway_enabled"):
        check_outputs(plans[name], names)
    gateway = "module.gateway.azurerm_application_gateway.this"
    grant_node = "module.identity.module.role_assignments.azurerm_role_assignment.this"
    for prerequisite in (grant_node, "module.vault.module.kv.azurerm_key_vault.this", "module.vault.module.pe.azurerm_private_endpoint.this"):
        require(reaches(graph, gateway, prerequisite), f"Gateway missing complete prerequisite: {prerequisite}")
    require(reaches(graph, grant_node, "module.identity.azurerm_user_assigned_identity.this"), "Grant must use the created UAMI")
    require(reaches(graph, gateway, "azurerm_public_ip.this"), "Gateway must depend on the independently owned reservation")
    require(set(managed(plans["reservation_explicit_null"])) == set(base), "Explicit null must retain the original foundation")
    pip_addr = "azurerm_public_ip.this[0]"
    for scenario in ("reservation_unknown_ids", "reservation_outputs", "reserved_gateway_unknown_ids", "reserved_gateway_known_ip"):
        current = managed(plans[scenario])
        additions = {pip_addr}
        if scenario.startswith("reserved_gateway"):
            additions |= allowed_additions - {"module.gateway[0].azurerm_public_ip.this[0]"}
        require(set(current) == set(base) | additions, f"Unexpected ownership/addition in {scenario}")
        for addr, value in base.items():
            require(configured(value, schemas) == configured(current[addr], schemas), f"Reservation changed foundation at {addr}")
        pip = attributes(current[pip_addr])
        require(pip["ip_version"] == "IPv4" and pip["sku"] == "Standard" and pip["sku_tier"] == "Regional" and pip["allocation_method"] == "Static", "Wrong reserved IP shape")
        require(not pip.get("domain_name_label") and not pip.get("public_ip_prefix_id") and not pip.get("ip_tags") and not pip.get("edge_zone") and not pip.get("ddos_protection_plan_id") and pip.get("ddos_protection_mode") != "Enabled", "Implicit paid/extra PIP feature")
        require(configured(current[pip_addr], schemas)["after"] == configured(managed(plans["reservation_unknown_ids"])[pip_addr], schemas)["after"], "Gateway activation changed the reserved IP attributes")
        check_outputs(plans[scenario], names)
    unknown = managed(plans["reserved_gateway_unknown_ids"])
    require(unknown[pip_addr]["change"]["after_unknown"]["id"] is True, "Reserved IP ID must genuinely be unknown")
    gw_addr = "module.gateway[0].azurerm_application_gateway.this"
    require(unknown[gw_addr]["change"]["after_unknown"]["frontend_ip_configuration"][0]["public_ip_address_id"] is True, "Unknown IP must reach the frontend without count/for_each errors")
    known = managed(plans["reserved_gateway_known_ip"])
    require(attributes(known[gw_addr])["frontend_ip_configuration"][0]["public_ip_address_id"] == attributes(known[pip_addr])["id"], "Frontend must use the exact reserved ID")
    inputs_unknown = managed(plans["unknown_foundation_inputs"])
    expected_unknown = {"terraform_data.inputs"} | {"module.stack." + a for a in set(base) | {pip_addr} | (allowed_additions - {"module.gateway[0].azurerm_public_ip.this[0]"})}
    require(set(inputs_unknown) == expected_unknown, "Unknown inputs changed resource cardinality")
    pip_unknown = inputs_unknown["module.stack." + pip_addr]["change"]["after_unknown"]
    pe_unknown = inputs_unknown['module.stack.module.vault.module.pe.azurerm_private_endpoint.this["this"]']["change"]["after_unknown"]
    require(pip_unknown["id"] is True and pip_unknown["name"] is True and pe_unknown["subnet_id"] is True, "Fixture must keep supplied network IDs/PIP name and computed PIP ID genuinely unknown")
    require(attributes(inputs_unknown['module.stack.module.vault.module.pe.azurerm_private_endpoint.this["this"]'])["private_service_connection"][0]["subresource_names"] == ["vault"], "Deferred network inputs must retain the vault private endpoint")
    print("PASS: independent reservation adds exactly one PIP; gateway activation preserves it and all foundation attributes.")
    print("PASS: 9 unchanged foundation addresses/values, 5 gateway additions, genuine unknown IDs, least privilege, private DNS and dependency graph.")


def check_leaf(plans, schemas, graph):
    base = managed(plans["complete_gateway"])
    require(set(base) == {"time_static.time", "azurerm_public_ip.this[0]", "azurerm_web_application_firewall_policy.this", "azurerm_application_gateway.this"}, "Leaf must create only the gateway, policy, PIP and time")
    gw = attributes(base["azurerm_application_gateway.this"])
    require(len(gw["identity"][0]["identity_ids"]) == 1, "Exactly one UAMI is allowed")
    require(gw["ssl_policy"][0]["policy_type"] == "Predefined" and gw["ssl_policy"][0]["policy_name"] in ("AppGwSslPolicy20220101S", "AppGwSslPolicy20220101"), "Only minimum TLS 1.2 policies are allowed")
    require(gw["frontend_ip_configuration"][0]["name"] == "public" and gw["http_listener"][0]["frontend_ip_configuration_name"] == "public", "Public frontend must actually serve the listener")
    require(all(c["data"] is None and c["password"] is None and "/secrets/" in c["key_vault_secret_id"] for c in gw["ssl_certificate"]), "Listener certificates must be URI references, never material")
    require(all(l.get("firewall_policy_id") is None for l in gw["http_listener"]) and not gw.get("url_path_map"), "No per-listener/path policy override may escape global WAF")
    changed = managed(plans["tracked_publication_changes"])
    for field in ("ssl_certificate", "backend_address_pool", "backend_http_settings", "http_listener", "probe", "request_routing_rule"):
        require(gw[field] != attributes(changed["azurerm_application_gateway.this"])[field], f"Missing planned publication change: {field}")
    policy = attributes(managed(plans["targeted_waf_tuning"])["azurerm_web_application_firewall_policy.this"])
    require(policy != attributes(base["azurerm_web_application_firewall_policy.this"]), "Targeted WAF tuning must remain planned")
    extra = managed(plans["private_frontend_redirect_roots_diagnostics"])
    require(set(extra) - set(base) == {'module.diagnostics.azurerm_monitor_diagnostic_setting.this["gateway"]'}, "Private frontend/redirect/CA are nested objects, not additional owners")
    gw = attributes(extra["azurerm_application_gateway.this"])
    for listener in gw["http_listener"]:
        if listener["protocol"] == "Http":
            rule = next(r for r in gw["request_routing_rule"] if r["http_listener_name"] == listener["name"])
            require(rule["redirect_configuration_name"] and rule["backend_address_pool_name"] is None and rule["backend_http_settings_name"] is None, "HTTP may only redirect to HTTPS")
    ds = attributes(extra['module.diagnostics.azurerm_monitor_diagnostic_setting.this["gateway"]'])
    require({v["category"] for v in ds["enabled_log"]} == {"ApplicationGatewayAccessLog", "ApplicationGatewayFirewallLog"} and ds["log_analytics_destination_type"] == "Dedicated", "Only v2 access/firewall categories are supported")
    check_outputs(plans["complete_gateway"], ("id", "name", "waf_policy_id", "public_ip_id", "public_ip_address", "private_ip_address"))
    for scenario in ("external_public_ip", "external_name_unspecified", "gateway_zone_subset"):
        require(set(managed(plans[scenario])) == set(base) - {"azurerm_public_ip.this[0]"}, "External IP must never be managed by the leaf")
    # Data already read at plan time need not appear in resource_changes.
    require(reaches(graph, "azurerm_application_gateway.this", "data.azurerm_public_ip.existing"), "Frontend must depend on the external ARM read and its postconditions")
    # Resource-local CKV_AZURE_217 bootstrap exception must not hide an HTTP
    # application in normal mode. Inspect every successful normal publication.
    for scenario in ("complete_gateway", "tracked_publication_changes", "targeted_waf_tuning", "private_frontend_redirect_roots_diagnostics", "external_public_ip", "external_name_unspecified", "gateway_zone_subset", "normal_bootstrap_false", "normal_bootstrap_null"):
        current = managed(plans[scenario])
        gateway = attributes(current["azurerm_application_gateway.this"])
        require(not attributes(current["azurerm_web_application_firewall_policy.this"])["custom_rules"], "Normal mode must not retain a bootstrap WAF rule")
        for listener in gateway["http_listener"]:
            if listener["protocol"] == "Https":
                require(listener["ssl_certificate_name"], "Normal HTTPS must have a certificate reference")
            else:
                require(listener["protocol"] == "Http", "Unknown listener protocol")
                routes = [r for r in gateway["request_routing_rule"] if r["http_listener_name"] == listener["name"]]
                require(len(routes) == 1 and routes[0]["redirect_configuration_name"] and not routes[0]["backend_address_pool_name"] and not routes[0]["backend_http_settings_name"], "Normal HTTP may only redirect to HTTPS")
    print("PASS: public WAF_v2, exactly one UAMI, URI-only TLS, managed publication/policy changes and redirect-only HTTP.")


def check_bootstrap(plans, schemas, name):
    """Inspect evaluated attributes, including the actual blocking condition."""
    stack = name == "WafStack"
    prefix = "module.gateway[0]." if stack else ""
    scenarios = ("bootstrap_reserved_unknown", "bootstrap_reserved_known", "bootstrap_internal_ip") if stack else ("closed_bootstrap", "bootstrap_null_maps")
    for scenario in scenarios:
        current = managed(plans[scenario])
        gw = attributes(current[prefix + "azurerm_application_gateway.this"])
        policy = attributes(current[prefix + "azurerm_web_application_firewall_policy.this"])
        require(len(gw["http_listener"]) == len(gw["backend_address_pool"]) == len(gw["backend_http_settings"]) == len(gw["request_routing_rule"]) == 1, "Bootstrap must have exactly one closed route")
        listener, pool, settings, route = (gw[k][0] for k in ("http_listener", "backend_address_pool", "backend_http_settings", "request_routing_rule"))
        require(listener["name"] == "bootstrap-http" and listener["protocol"] == "Http" and listener["frontend_port_name"] == "port-80" and listener["frontend_ip_configuration_name"] == "public", "Wrong bootstrap listener")
        require(not any(listener.get(k) for k in ("host_name", "host_names", "require_sni", "ssl_certificate_name", "firewall_policy_id")), "Bootstrap listener must have no hostname, certificate, SNI or policy override")
        require(len(gw["frontend_port"]) == 1 and gw["frontend_port"][0]["port"] == 80, "Bootstrap has extra frontend ports")
        require(pool["name"] == "bootstrap-empty" and not pool["ip_addresses"] and not pool["fqdns"], "Bootstrap pool must truly be empty")
        require(settings["name"] == "bootstrap-http" and settings["protocol"] == "Http" and settings["port"] == 80 and settings["cookie_based_affinity"] == "Disabled", "Wrong bootstrap HTTP settings")
        require(not any(settings.get(k) for k in ("probe_name", "sni_name", "host_name", "pick_host_name_from_backend_address", "trusted_root_certificate_names", "authentication_certificate", "path")), "Bootstrap must not configure TLS/SNI/host/root/probe options")
        require(route["name"] == "bootstrap-only" and route["rule_type"] == "Basic" and route["priority"] == 20000 and route["http_listener_name"] == "bootstrap-http" and route["backend_address_pool_name"] == "bootstrap-empty" and route["backend_http_settings_name"] == "bootstrap-http" and not route["redirect_configuration_name"], "Wrong closed bootstrap route")
        require(not any(gw[k] for k in ("ssl_certificate", "trusted_root_certificate", "probe", "redirect_configuration", "url_path_map")), "Bootstrap must contain no application or certificate objects")
        require(policy["policy_settings"][0]["enabled"] and policy["policy_settings"][0]["mode"] == "Prevention", "Bootstrap requires Prevention")
        require(len(policy["custom_rules"]) == 1, "Exactly one blocking rule required")
        rule = policy["custom_rules"][0]
        require(rule["name"] == "BootstrapBlockAll" and rule["enabled"] and rule["priority"] == 1 and rule["rule_type"] == "MatchRule" and rule["action"] == "Block", "Bootstrap block rule disabled or changed")
        require(len(rule["match_conditions"]) == 1, "Bootstrap match condition changed")
        condition = rule["match_conditions"][0]
        require(condition["operator"] == "Regex" and condition["match_values"] == [".*"] and not condition["negation_condition"] and not condition["transforms"], "Bootstrap must block all request URIs without negation/transforms")
        require(condition["match_variables"] == [{"variable_name": "RequestUri", "selector": None}], "Bootstrap match variable/selector changed")
        managed_rules = policy["managed_rules"][0]
        require(not managed_rules["exclusion"] and all(not r["rule_group_override"] for r in managed_rules["managed_rule_set"]), "Bootstrap WAF tuning bypass")
        if stack:
            reference = {"bootstrap_internal_ip": "gateway_enabled", "bootstrap_reserved_known": "reserved_gateway_known_ip", "bootstrap_reserved_unknown": "reserved_gateway_unknown_ids"}[scenario]
            normal = managed(plans[reference])
            require(set(current) == set(normal), "Bootstrap must use the same definitive resource addresses")
            for address in current:
                if address not in {prefix + "azurerm_application_gateway.this", prefix + "azurerm_web_application_firewall_policy.this"}:
                    require(configured(current[address], schemas) == configured(normal[address], schemas), "Bootstrap changed foundation/IP/diagnostics: " + address)
            require(set(plans[scenario]["output_changes"]) == set(plans[reference]["output_changes"]), "Bootstrap changed output contract")
    if stack:
        unknown = managed(plans["bootstrap_reserved_unknown"])
        require(unknown["azurerm_public_ip.this[0]"]["change"]["after_unknown"]["id"] is True, "Bootstrap PIP ID must remain genuinely unknown")
        require(unknown[prefix + "azurerm_application_gateway.this"]["change"]["after_unknown"]["frontend_ip_configuration"][0]["public_ip_address_id"] is True, "Unknown PIP ID must reach bootstrap frontend")
        known = managed(plans["bootstrap_reserved_known"])
        require(attributes(known[prefix + "azurerm_application_gateway.this"])["frontend_ip_configuration"][0]["public_ip_address_id"] == attributes(known["azurerm_public_ip.this[0]"])["id"], "Bootstrap must use the reservation's exact ID")
    else:
        normal = managed(plans["complete_gateway"])
        for scenario in ("normal_bootstrap_false", "normal_bootstrap_null"):
            require({a: configured(r, schemas) for a, r in managed(plans[scenario]).items()} == {a: configured(r, schemas) for a, r in normal.items()}, "False/null bootstrap changed normal configuration")
    print("PASS: exact closed bootstrap HTTP/pool/route and effective Prevention RequestUri Regex block; no application bypass.")


def configuration_type(path, variable):
    text = path.read_text(encoding="utf-8")
    text = text[text.index('variable "' + variable + '"'):]
    text = re.sub(r"#[^\n]*", "", text)
    start = re.search(r"type\s*=\s*object\(", text).end()
    depth, end = 1, start
    while depth:
        depth += (text[end] == "(") - (text[end] == ")")
        end += 1
    return re.sub(r"\s+", "", text[start:end])


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--module", choices=NAMES, required=True)
    p.add_argument("--terraform", default=shutil.which("terraform"))
    p.add_argument("--mock-log", type=Path, help="Reuse an already successful mock log locally")
    args = p.parse_args()
    require(args.terraform is not None, "Terraform is required")
    module = REPO / "modules" / args.module
    tf = str(Path(args.terraform).resolve())
    report = Path(tempfile.mkdtemp(prefix="waf-contracts-"))
    env = {k:v for k,v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    env.update(CHECKPOINT_DISABLE="1", TF_INPUT="false", TF_IN_AUTOMATION="true", PATH=os.defpath)
    if not args.mock_log:
        args.mock_log = report / "mock.jsonl"
        with args.mock_log.open("w", encoding="utf-8") as stream:
            run = subprocess.run([tf, "test", "-json", "-verbose"], cwd=module, env=env, stdout=stream, stderr=subprocess.STDOUT)
        require(run.returncode == 0, f"Mock test failed; inspect {args.mock_log}")
    expected = sum(len(re.findall(r'^run "', p.read_text(encoding="utf-8"), re.M)) for p in (module / "tests").glob("*.tftest.hcl"))
    plans = read_plans(args.mock_log, expected)
    schemas = json.loads(subprocess.check_output([tf, "providers", "schema", "-json"], cwd=module, env=env))["provider_schemas"]
    leaf_type = configuration_type(REPO / "modules/ApplicationGatewayManaged/variables.tf", "configuration")
    require(leaf_type == configuration_type(REPO / "modules/WafStack/variables.tf", "gateway"), "Leaf and stack configuration types must stay identical")
    require(leaf_type == configuration_type(REPO / "modules/ApplicationGatewayManaged/CONTRACT.md", "configuration"), "The published gateway type must match the implementation")
    for module_name, variable, filename in (("ApplicationGatewayManaged", "existing_public_ip", "public_ip.tf"), ("WafStack", "public_ip", "variables.tf")):
        require(configuration_type(REPO / "modules" / module_name / filename, variable) == configuration_type(REPO / "modules/ApplicationGatewayManaged/CONTRACT.md", variable), f"Published {variable} type drifted")
    if args.module == "WafStack":
        graph = subprocess.check_output([tf, "graph", "-type=plan"], cwd=module, env=env).decode("utf-8")
        (report / "graph.dot").write_text(graph, encoding="utf-8")
        check_stack(plans, schemas, graph)
    else:
        graph = subprocess.check_output([tf, "graph", "-type=plan"], cwd=module, env=env).decode("utf-8")
        check_leaf(plans, schemas, graph)
    check_bootstrap(plans, schemas, args.module)
    spec = importlib.util.spec_from_file_location("waf_native", Path(__file__).with_name("check-waf-native.py"))
    native = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(native)
    native.check(args.module, tf)
    print(f"PASS: {args.module} complete offline contract gate. Reports: {report}")


if __name__ == "__main__":
    main()
