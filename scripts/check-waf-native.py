#!/usr/bin/env python3
"""Native diffs against the published WAF implementation with the selected AzureRM.

Init may download providers/modules. Plan/show run with fake CLI responses,
-refresh=false, update checks disabled and a rejecting proxy. No apply/refresh,
Azure request, secret lookup, real backend or source-state merge is performed.
"""
import argparse
import base64
import copy
import errno
from datetime import datetime, timedelta, timezone
import http.server
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import uuid

REPO = Path(__file__).resolve().parents[1]
SUB = "00000000-0000-0000-0000-000000000000"
TENANT = "00000000-0000-0000-0000-000000000001"
PRINCIPAL = "00000000-0000-0000-0000-000000000003"


class RejectProxy(http.server.BaseHTTPRequestHandler):
    attempts = []
    def do_CONNECT(self):
        type(self).attempts.append(self.path.split("?")[0])
        self.send_error(403, "Offline test: network requests are forbidden")
    do_GET = do_CONNECT
    do_POST = do_CONNECT
    def log_message(self, *args):
        pass


def fake_cli(path):
    path.mkdir()
    account = {"id": SUB, "tenantId": TENANT, "isDefault": True, "state": "Enabled",
               "name": "Offline fixture", "user": {"type": "servicePrincipal", "name": "offline-fixture"}}
    encode = lambda v: base64.urlsafe_b64encode(json.dumps(v).encode()).rstrip(b"=").decode()
    claims = {"aud": "https://management.azure.com/", "tid": TENANT, "oid": PRINCIPAL,
              "appid": "00000000-0000-0000-0000-000000000002", "idtyp": "app",
              "nbf": int(time.time()) - 60, "exp": int(time.time()) + 3600}
    token = encode({"alg": "RS256", "typ": "JWT"}) + "." + encode(claims) + ".offline-not-a-signature"
    response = {"accessToken": token, "expiresOn": "2099-01-01 00:00:00.000000",
                "expires_on": 4070908800, "subscription": SUB, "tenant": TENANT, "tokenType": "Bearer"}
    program = f"""import json, sys
a = sys.argv[1:]
if a[0] == "version": print(json.dumps({{"azure-cli": "2.80.0"}}))
elif a[:2] == ["account", "get-access-token"]: print(json.dumps({response!r}))
elif a[:2] == ["account", "show"]: print(json.dumps({account!r}))
elif a[:2] == ["account", "list"]: print(json.dumps([{account!r}]))
else: raise SystemExit("Unsupported fake CLI operation: " + repr(a))
"""
    if os.name == "nt":
        (path / "az.py").write_text(program, encoding="utf-8")
        (path / "az.cmd").write_text(f'@echo off\n"{sys.executable}" "{path / "az.py"}" %*\n', encoding="utf-8")
    else:
        exe = path / "az"
        exe.write_text(f"#!{sys.executable}\n" + program, encoding="utf-8")
        exe.chmod(0o700)


def sdk_zero(kind):
    if isinstance(kind, str):
        return {"string": "", "number": 0, "bool": False}.get(kind)
    return {} if kind[0] in ("map", "object") else []


def fill_sdk(value, block):
    result = copy.deepcopy(value or {})
    for k, schema in block.get("attributes", {}).items():
        if result.get(k) is None:
            result[k] = sdk_zero(schema["type"])
    for k, schema in block.get("block_types", {}).items():
        if schema["nesting_mode"] in ("list", "set"):
            result[k] = [fill_sdk(v, schema["block"]) for v in result.get(k) or []]
    return result


def synthetic_state(seed, schemas, inputs, name):
    resources = [r for r in seed["resource_changes"] if r["mode"] == "managed"]
    expected = (3, 4) if name == "ApplicationGatewayManaged" else (9, 10, 14)
    assert len(resources) in expected and all(r["change"]["actions"] in (["create"], ["no-op"], ["update"]) for r in resources)
    times = sorted({r.get("module_address", "") for r in resources if r["type"] == "time_static"})
    dates = {m: datetime(2026, 10, 23, i, tzinfo=timezone.utc) for i, m in enumerate(times)}
    rg = f"/subscriptions/{SUB}/resourceGroups/{inputs['resource_group_name']}"
    vault_name = inputs.get("vault", {}).get("name", "kv-example-waf")
    vault_id = rg + "/providers/Microsoft.KeyVault/vaults/" + vault_name
    identity_id = rg + "/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-example-waf"
    cfg = inputs.get("configuration", inputs.get("gateway") or {})
    pip_id = rg + "/providers/Microsoft.Network/publicIPAddresses/" + cfg.get("public_ip_name", "pip-example-waf")
    waf_id = rg + "/providers/Microsoft.Network/applicationGatewayWebApplicationFirewallPolicies/" + cfg.get("waf_policy_name", "waf-example")
    gateway_id = rg + "/providers/Microsoft.Network/applicationGateways/" + cfg.get("name", "agw-example-waf")
    groups = {}
    for r in resources:
        typ, module = r["type"], r.get("module_address", "")
        schema = schemas[r["provider_name"]]["resource_schemas"][typ]
        attrs = copy.deepcopy(r["change"]["after"])
        if typ == "time_static":
            value = dates[module]
            stamp = value.strftime("%Y-%m-%dT%H:%M:%SZ")
            attrs.update(id=stamp, rfc3339=stamp, year=value.year, month=value.month, day=value.day,
                         hour=value.hour, minute=value.minute, second=value.second, unix=int(value.timestamp()))
        else:
            attrs = fill_sdk(attrs, schema["block"])
            if "tags" in attrs:
                component = "vault" if module.startswith("module.vault") else "identity" if module.startswith("module.identity") else ""
                attrs["tags"] = {**inputs["tags"], **inputs.get(component, {}).get("tags", {})}
                if typ == "azurerm_public_ip" and name == "WafStack" and not module:
                    attrs["tags"].update(inputs["public_ip"].get("tags", {}))
                else:
                    attrs["tags"]["CreatedOn"] = (dates[module] + timedelta(hours=1)).strftime("%d-%m-%Y %H:%M")
            if typ == "azurerm_key_vault":
                attrs.update(id=vault_id, vault_uri=f"https://{vault_name}.vault.azure.net/")
            elif typ == "azurerm_private_endpoint":
                pe_id = rg + "/providers/Microsoft.Network/privateEndpoints/" + attrs["name"]
                attrs["id"] = pe_id
                attrs["tags"].update(TargetResource=vault_id, SubresourceType="vault")
                attrs["private_service_connection"][0].update(private_connection_resource_id=vault_id, private_ip_address=inputs["vault"]["pe_private_ip_address"])
                attrs["private_dns_zone_group"][0]["id"] = pe_id + "/privateDnsZoneGroups/default"
            elif typ == "azurerm_user_assigned_identity":
                attrs.update(id=identity_id, principal_id=PRINCIPAL, client_id="00000000-0000-0000-0000-000000000004", tenant_id=TENANT)
            elif typ == "azurerm_role_assignment":
                assignment = str(uuid.uuid5(uuid.NAMESPACE_URL, r["address"]))
                attrs.update(name=assignment, id=vault_id+"/providers/Microsoft.Authorization/roleAssignments/"+assignment,
                             principal_id=PRINCIPAL, scope=vault_id,
                             role_definition_id=f"/subscriptions/{SUB}/providers/Microsoft.Authorization/roleDefinitions/"+str(uuid.uuid5(uuid.NAMESPACE_URL, attrs["role_definition_name"])))
            elif typ == "azurerm_monitor_diagnostic_setting":
                attrs["target_resource_id"] = vault_id if module.startswith("module.vault") else gateway_id
                attrs["id"] = attrs["target_resource_id"] + "|" + attrs["name"]
            elif typ == "azurerm_public_ip":
                attrs.update(id=pip_id, ip_address="203.0.113.10")
            elif typ == "azurerm_web_application_firewall_policy":
                attrs["id"] = waf_id
            elif typ == "azurerm_application_gateway":
                attrs.update(id=gateway_id, firewall_policy_id=waf_id)
                attrs["identity"][0]["identity_ids"] = [inputs["identity_id"] if name == "ApplicationGatewayManaged" else identity_id]
                attrs["frontend_ip_configuration"][0]["public_ip_address_id"] = pip_id
            else:
                raise AssertionError("Unexpected synthetic resource: " + typ)
        group = groups.setdefault((module, typ, r["name"]), {
            "mode": "managed", "type": typ, "name": r["name"],
            "provider": 'provider["' + r["provider_name"] + '"]', "instances": []})
        if module:
            group["module"] = module
        instance = {"schema_version": schema["version"], "attributes": attrs}
        # Persist the provider's sensitivity marks just as a real Terraform
        # state would. Missing marks on the SSL-certificate set otherwise
        # produce a metadata-only Update with identical before/after values.
        sensitive = [[{"type": "get_attr", "value": k}] for k, v in r["change"].get("after_sensitive", {}).items() if v is True]
        if sensitive:
            instance["sensitive_attributes"] = sensitive
        if "index" in r:
            instance["index_key"] = r["index"]
        group["instances"].append(instance)
    return {"version": 4, "serial": 1, "lineage": "00000000-0000-0000-0000-000000000023", "outputs": {}, "resources": list(groups.values())}


def check(name, terraform):
    fixtures = REPO / "modules"
    leaf = json.loads((fixtures / "ApplicationGatewayManaged/tests/fixtures/gateway.json").read_text(encoding="utf-8"))
    inputs = leaf if name == "ApplicationGatewayManaged" else json.loads((fixtures / "WafStack/tests/fixtures/foundation.json").read_text(encoding="utf-8"))
    git = shutil.which("git")
    assert git, "Terraform module installation requires the Git executable"
    work = Path(tempfile.mkdtemp(prefix="waf-native-"))
    dependencies = ("ApplicationGatewayManaged", "WafStack", "KeyVaultStack", "KeyVault", "PrivateEndpoint",
                    "ManagedIdentity", "RoleAssignment", "Naming", "ResourceLock", "DiagnosticSettings")
    for dependency in dependencies:
        dest = work / "modules" / dependency
        dest.mkdir(parents=True)
        for source in fixtures.joinpath(dependency).glob("*.tf"):
            # Compare implementations under the same provider schema and lock.
            # The historical version constraint applied to the 4.x release.
            if dependency in ("ApplicationGatewayManaged", "WafStack") and source.name != "version.tf":
                if dependency == "ApplicationGatewayManaged" and source.name == "public_ip.tf":
                    continue  # This resource was introduced after the baseline.
                baseline = source.parent / "tests/fixtures/native-baseline" / (source.name + ".txt")
                shutil.copyfile(baseline, dest / source.name)
            else:
                shutil.copy2(source, dest / source.name)
    root = work / "modules" / name
    # Provider binaries are immutable. Reuse the initialized test module with
    # hard links on the same filesystem instead of filling disk with copies.
    cached = fixtures / name
    if (cached / ".terraform/providers").exists():
        def reuse_binary(source, destination):
            try:
                os.link(source, destination)
            except OSError as error:
                if error.errno not in (errno.EXDEV, errno.EPERM):
                    raise
                shutil.copy2(source, destination)
        shutil.copytree(cached / ".terraform/providers", root / ".terraform/providers", copy_function=reuse_binary)
        shutil.copytree(cached / ".terraform/modules", root / ".terraform/modules")
        shutil.copy2(cached / ".terraform.lock.hcl", root / ".terraform.lock.hcl")
    root.joinpath("offline-provider.tf.json").write_text(json.dumps({"provider": {"azurerm": {
        "features": {}, "subscription_id": SUB, "tenant_id": TENANT, "use_cli": True, "use_msi": False,
        "resource_provider_registrations": "none"}}}), encoding="utf-8")
    root.joinpath("fixture.auto.tfvars.json").write_text(json.dumps(inputs), encoding="utf-8")
    fake_cli(work / "fake-cli")
    env = {k:v for k,v in os.environ.items() if not k.startswith(("ARM_", "AZURE_", "TF_", "TG_", "GRAFANA_"))}
    env.update(CHECKPOINT_DISABLE="1", TF_INPUT="false", TF_IN_AUTOMATION="true",
               ARM_PROVIDER_ENHANCED_VALIDATION_LOCATIONS="false", ARM_PROVIDER_ENHANCED_VALIDATION_RESOURCE_PROVIDERS="false",
               PATH=os.pathsep.join((str(work/"fake-cli"), str(Path(git).parent), os.defpath)))
    if os.environ.get("TF_PLUGIN_CACHE_DIR"):
        env["TF_PLUGIN_CACHE_DIR"] = os.environ["TF_PLUGIN_CACHE_DIR"]

    def command(*args):
        result = subprocess.run([terraform, *args], cwd=root, env=env, capture_output=True,
                                text=True, encoding="utf-8", errors="replace", timeout=240)
        if result.returncode:
            raise RuntimeError(result.stdout + result.stderr)
        return result.stdout

    print(f"Native {name}: initializing isolated fixture {root}", flush=True)
    command("init", "-backend=false", "-no-color")
    schemas = json.loads(command("providers", "schema", "-json"))["provider_schemas"]
    RejectProxy.attempts = []
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), RejectProxy)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    for key in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        env[key] = env[key.lower()] = f"http://127.0.0.1:{server.server_port}"
    env["NO_PROXY"] = env["no_proxy"] = ""

    def plan(label, desired, state=None):
        root.joinpath("fixture.auto.tfvars.json").write_text(json.dumps(desired), encoding="utf-8")
        args = ["plan", "-refresh=false", "-no-color", "-out="+label+".tfplan"]
        if state is not None:
            root.joinpath("synthetic.tfstate").write_text(json.dumps(state), encoding="utf-8")
            args.append("-state=synthetic.tfstate")
        log = command(*args)
        root.joinpath(label+".log").write_text(log, encoding="utf-8")
        raw = command("show", "-json", label+".tfplan")
        root.joinpath(label+".json").write_text(raw, encoding="utf-8")
        assert not RejectProxy.attempts, f"Forbidden network requests blocked: {RejectProxy.attempts}"
        return json.loads(raw)

    try:
        seed = plan("legacy_creation", inputs)
        state = synthetic_state(seed, schemas, inputs, name)
        legacy_gateway = {**inputs, "gateway": leaf["configuration"]} if name == "WafStack" else None
        legacy_gateway_seed = plan("legacy_gateway_creation", legacy_gateway) if legacy_gateway else None
        # Switch only the two modules under test to the current production code.
        for dependency in ("ApplicationGatewayManaged", "WafStack"):
            for source in fixtures.joinpath(dependency).glob("*.tf"):
                shutil.copy2(source, work / "modules" / dependency / source.name)
        # Native diffs exercise owned resources and the exact frontend reference.
        # The external ARM lookup is covered by mocks; never contact Azure here.
        (work / "modules/ApplicationGatewayManaged/native_override.tf.json").write_text(json.dumps({
            "data": {"azurerm_public_ip": {"existing": {"count": 0}}},
            "output": {"public_ip_address": {"value": '${var.existing_public_ip == null ? azurerm_public_ip.this[0].ip_address : "203.0.113.10"}'}},
        }), encoding="utf-8")

        def resources(result):
            return {r["address"]: r for r in result["resource_changes"] if r["mode"] == "managed"}

        def migrated(address):
            return address + "[0]" if address.endswith("azurerm_public_ip.this") else address

        current_seed = plan("current_creation", inputs)
        old, new = resources(seed), resources(current_seed)
        assert {migrated(a) for a in old} == set(new), "Default resource composition changed"
        for address, resource in old.items():
            assert resource["change"] == new[migrated(address)]["change"], "Default resource attributes changed"
        for output, change in seed["output_changes"].items():
            assert current_seed["output_changes"][output] == change, "Existing output changed"
        print(f"PASS native {name}: default creation matches published baseline (apart from the declared PIP address move).", flush=True)

        def verify(label, desired, prior, additions=None, updates=None, deletions=None):
            additions, updates, deletions = additions or set(), updates or set(), deletions or set()
            before = set()
            for resource in prior["resources"]:
                for instance in resource["instances"]:
                    address = (resource.get("module", "") + "." if resource.get("module") else "") + resource["type"] + "." + resource["name"]
                    if "index_key" in instance:
                        address += "[" + json.dumps(instance["index_key"]) + "]"
                    before.add(address)
            result = plan(label, desired, prior)
            current = resources(result)
            assert set(current) == {migrated(a) for a in before} | additions, f"{label}: unexpected resource addresses"
            for address in before:
                target = migrated(address)
                change = current[target]["change"]
                expected = ["delete"] if target in deletions else ["update"] if target in updates else ["no-op"]
                assert change["actions"] == expected, f"{label}: {target}: {change['actions']} != {expected}"
                assert not change.get("replace_paths"), f"{label}: replacement at {target}"
                if address != target:
                    assert current[target].get("previous_address") == address, "Missing explicit moved address"
                    assert change["before"] == change["after"], "Moved PIP attributes changed"
            for address in additions:
                assert current[address]["change"]["actions"] == ["create"], "Unexpected action on an addition"
            print(f"PASS native {name}/{label}: existing={len(before)}, updates={len(updates)}, additions={len(additions)}, explicit deletions={len(deletions)}, no replacement.", flush=True)
            return result

        verify("unchanged", inputs, state)
        if name == "WafStack":
            enabled = copy.deepcopy(inputs)
            enabled["gateway"] = leaf["configuration"]
            gateway_additions = {"module.gateway[0]." + a for a in (
                "time_static.time", "azurerm_public_ip.this[0]", "azurerm_web_application_firewall_policy.this",
                "azurerm_application_gateway.this", 'module.diagnostics.azurerm_monitor_diagnostic_setting.this["gateway"]')}
            verify("enable_gateway", enabled, state, additions=gateway_additions)
            reservation = {**inputs, "public_ip": {"name": "pip-example-waf", "availability_zones": ["1", "2", "3"], "tags": {"Purpose": "Reservation", "Component": "frontend"}}}
            pip_address = "azurerm_public_ip.this[0]"
            reserved_plan = verify("reserve_public_ip", reservation, state, additions={pip_address})
            reserved_state = synthetic_state(reserved_plan, schemas, reservation, name)
            verify("reservation_unchanged", reservation, reserved_state)
            deployed = verify("enable_reserved_gateway", {**reservation, "gateway": leaf["configuration"]}, reserved_state,
                              additions=gateway_additions - {"module.gateway[0].azurerm_public_ip.this[0]"})
            owned = resources(deployed)
            pip = owned[pip_address]["change"]
            assert pip["before"] == pip["after"], "Reserved IP ID/address/name/zones/tags changed"
            frontend = owned["module.gateway[0].azurerm_application_gateway.this"]["change"]["after"]["frontend_ip_configuration"][0]
            assert frontend["public_ip_address_id"] == pip["after"]["id"], "Frontend did not consume the reservation"
            assert deployed["output_changes"]["public_ip_id"]["after"] == pip["after"]["id"]
            assert deployed["output_changes"]["public_ip_address"]["after"] == pip["after"]["ip_address"]
            verify("legacy_gateway_upgrade", legacy_gateway, synthetic_state(legacy_gateway_seed, schemas, legacy_gateway, name))
            verify("explicit_reservation_removal", inputs, reserved_state, deletions={pip_address})
        else:
            changed = copy.deepcopy(inputs)
            c = changed["configuration"]
            c["certificates"]["web"] = "https://kv-example-waf.vault.azure.net/secrets/web-renewed"
            c["backend_pools"]["web"]["ip_addresses"] = ["10.20.3.28"]
            c["backend_settings"]["web"]["port"] = 8443
            c["listeners"]["web"]["host_names"] = ["updated.example.invalid"]
            c["probes"]["web"]["path"] = "/healthz"
            c["routing_rules"]["web"]["priority"] = 101
            changed_plan = verify("publication_changes", changed, state, updates={"azurerm_application_gateway.this"})
            change = resources(changed_plan)["azurerm_application_gateway.this"]["change"]
            for field in ("ssl_certificate", "backend_address_pool", "backend_http_settings", "http_listener", "probe", "request_routing_rule"):
                assert change["before"][field] != change["after"][field], "Ignored publication field: " + field
            changed = copy.deepcopy(inputs)
            changed["configuration"]["waf"] = {"mode": "Detection"}
            verify("policy_change", changed, state, updates={"azurerm_web_application_firewall_policy.this"})
            external = {**inputs, "existing_public_ip": {"id": f"/subscriptions/{SUB}/resourceGroups/{inputs['resource_group_name']}/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", "sku_tier": "Regional"}}
            external_seed = plan("external_creation", external)
            assert not any(r["type"] == "azurerm_public_ip" for r in resources(external_seed).values()), "Leaf tried to own the external PIP"
            gw = resources(external_seed)["azurerm_application_gateway.this"]["change"]["after"]
            assert gw["frontend_ip_configuration"][0]["public_ip_address_id"] == external["existing_public_ip"]["id"]
            external_state = synthetic_state(external_seed, schemas, external, name)
            verify("external_unchanged", external, external_state)
            verify("external_policy_change", {**external, "configuration": changed["configuration"]}, external_state, updates={"azurerm_web_application_firewall_policy.this"})

        # Bootstrap is a nested configuration of the same definitive gateway.
        # Use real AzureRM planning and synthetic state, not mock replacements.
        bootstrap_cfg = json.loads((fixtures / "ApplicationGatewayManaged/tests/fixtures/bootstrap.json").read_text(encoding="utf-8"))["configuration"]
        cfg_key = "configuration" if name == "ApplicationGatewayManaged" else "gateway"
        bootstrap = {**inputs, cfg_key: bootstrap_cfg}
        prefix = "" if name == "ApplicationGatewayManaged" else "module.gateway[0]."
        gw_address = prefix + "azurerm_application_gateway.this"
        policy_address = prefix + "azurerm_web_application_firewall_policy.this"
        if name == "WafStack":
            bootstrap["public_ip"] = reservation["public_ip"]
            boot_plan = verify("reserve_to_bootstrap", bootstrap, reserved_state,
                               additions=gateway_additions - {"module.gateway[0].azurerm_public_ip.this[0]"})
        else:
            boot_plan = plan("bootstrap_creation", bootstrap)
        boot_resources = resources(boot_plan)
        gateway = boot_resources[gw_address]["change"]["after"]
        policy = boot_resources[policy_address]["change"]["after"]
        assert len(gateway["http_listener"]) == len(gateway["backend_address_pool"]) == len(gateway["backend_http_settings"]) == len(gateway["request_routing_rule"]) == 1
        assert gateway["http_listener"][0]["protocol"] == "Http" and not gateway["ssl_certificate"]
        assert not gateway["backend_address_pool"][0]["ip_addresses"] and not gateway["backend_address_pool"][0]["fqdns"]
        assert gateway["backend_http_settings"][0]["protocol"] == "Http" and not gateway["backend_http_settings"][0]["sni_name"]
        assert not gateway["backend_http_settings"][0]["probe_name"] and not gateway["backend_http_settings"][0]["trusted_root_certificate_names"]
        assert policy["policy_settings"][0]["enabled"] and policy["policy_settings"][0]["mode"] == "Prevention"
        rule = policy["custom_rules"][0]
        assert len(policy["custom_rules"]) == 1 and rule["enabled"] and rule["action"] == "Block" and rule["priority"] == 1
        condition = rule["match_conditions"][0]
        assert len(rule["match_conditions"]) == 1 and condition["operator"] == "Regex" and condition["match_values"] == [".*"] and not condition["negation_condition"]
        assert condition["match_variables"] == [{"variable_name": "RequestUri", "selector": None}]
        boot_state = synthetic_state(boot_plan, schemas, bootstrap, name)
        stable_boot = verify("bootstrap_unchanged", bootstrap, boot_state)
        https = {**bootstrap, cfg_key: {**leaf["configuration"], "bootstrap_mode": False, "autoscale": bootstrap_cfg["autoscale"]}}
        transition = verify("bootstrap_to_https", https, boot_state, updates={gw_address, policy_address})
        planned = resources(transition)
        # Only application nested blocks and the internal custom WAF rule change.
        nested = {"frontend_port", "http_listener", "ssl_certificate", "backend_address_pool", "backend_http_settings", "probe", "request_routing_rule"}
        for address, allowed_fields in ((gw_address, nested), (policy_address, {"custom_rules"})):
            change = planned[address]["change"]
            differences = {k for k in change["before"] if change["before"][k] != change["after"].get(k)}
            assert differences <= allowed_fields, f"Bootstrap transition changed non-application fields at {address}: {differences - allowed_fields}"
            assert change["before"]["id"] == change["after"]["id"]
            assert not planned[address].get("previous_address"), "Bootstrap must not move resources"
        assert not planned[policy_address]["change"]["after"]["custom_rules"]
        assert all(l["protocol"] == "Https" for l in planned[gw_address]["change"]["after"]["http_listener"])
        for output, value in stable_boot["output_changes"].items():
            assert transition["output_changes"][output]["after"] == value["after"], f"Bootstrap transition changed output {output}"
        https_state = synthetic_state(transition, schemas, https, name)
        verify("https_after_bootstrap_unchanged", https, https_state)
        verify("https_to_bootstrap_explicit_outage", bootstrap, https_state, updates={gw_address, policy_address})
        print(f"PASS native {name}: bootstrap/HTTPS update only nested publication and BlockAll; same IDs, outputs, diagnostics and foundation.", flush=True)
        print(f"PASS native {name}: zero outbound plan requests.", flush=True)
    finally:
        server.shutdown()
        server.server_close()
        print(f"Native synthetic reports: {root}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--module", choices=("ApplicationGatewayManaged", "WafStack"), required=True)
    parser.add_argument("--terraform", default=shutil.which("terraform"))
    args = parser.parse_args()
    if not args.terraform:
        parser.error("Terraform is required")
    check(args.module, str(Path(args.terraform).resolve()))
