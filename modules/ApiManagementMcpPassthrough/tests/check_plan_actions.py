"""Inspect synthetic Terraform test actions and rendered XML, without Azure access.

Usage: python tests/check_plan_actions.py <terraform-test-jsonl>
Generate the log with: terraform test -json -verbose
"""
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET


def check_api(values, backend_path="/mcp"):
    # Compare JSON types/fields, not a Terraform index that could hide an array.
    assert values["type"] == "Microsoft.ApiManagement/service/apis@2025-09-01-preview"
    assert values["schema_validation_enabled"] is False
    assert values["body"] == {"properties": {
        "type": "mcp", "displayName": "finops", "path": "finops",
        "protocols": ["https"], "backendId": "finops",
        "subscriptionRequired": True,
        "mcpProperties": {
            "transportType": "streamable",
            "endpoints": {"message": {"uriTemplate": backend_path}},
        },
    }}


def check_backend(values, name="finops"):
    assert values["type"] == "Microsoft.ApiManagement/service/backends@2025-09-01-preview"
    assert values["schema_validation_enabled"] is True
    assert values["name"] == name
    assert values["body"] == {"properties": {
        "type": "Single", "protocol": "http", "url": f"https://{name}.example.com",
        "tls": {"validateCertificateChain": True, "validateCertificateName": True},
    }}
    # Origin only: the API owns the endpoint path; no backend credentials/headers.


def check_policy(xml, *, custom=False):
    root = ET.fromstring(xml)
    assert root.tag == "policies"
    assert [node.tag for node in root] == ["inbound", "backend", "outbound", "on-error"]
    inbound = root.find("inbound")
    assert [node.tag for node in inbound] == (["validate-jwt", "set-header"] if custom else ["validate-jwt"])
    jwt = inbound.find("validate-jwt")
    assert jwt.attrib == {
        "header-name": "Authorization", "require-scheme": "Bearer",
        "require-expiration-time": "true", "require-signed-tokens": "true",
        "failed-validation-httpcode": "401", "failed-validation-error-message": "Unauthorized",
    }
    tenant = "00000000-0000-0000-0000-000000000002"
    assert jwt.find("openid-config").attrib == {
        "url": f"https://login.microsoftonline.com/{tenant}/v2.0/.well-known/openid-configuration",
        "validate-connectivity": "false",
    }
    assert [node.text for node in jwt.findall("issuers/issuer")] == [f"https://login.microsoftonline.com/{tenant}/v2.0"]
    assert [node.text for node in jwt.findall("audiences/audience")] == (["api://example?a=1&b=2"] if custom else ["00000000-0000-0000-0000-000000000003"])
    claims = {node.attrib["name"]: node for node in jwt.findall("required-claims/claim")}
    assert set(claims) == {"ver", "tid", "azp", "roles"}
    for name, values in {
        "ver": ["2.0"], "tid": [tenant],
        "azp": ["00000000-0000-0000-0000-000000000004"] + (["00000000-0000-0000-0000-000000000005"] if custom else []),
        "roles": ["FinOps.Read"] + (["Role<&>"] if custom else []),
    }.items():
        assert [node.text for node in claims[name]] == values, name
        assert claims[name].attrib["match"] == ("any" if name == "azp" else "all"), name
    if custom:
        origin = inbound.find("set-header")
        assert origin.attrib == {"name": "Origin", "exists-action": "override"}
        assert origin.findtext("value") == "https://agent.example.com"
    backend = root.find("backend")
    assert [node.tag for node in backend] == ["forward-request"]
    assert backend[0].attrib == {
        "buffer-request-body": "false", "buffer-response": "false", "follow-redirects": "false",
    }
    for direction in ["outbound", "on-error"]:
        nodes = root.find(direction)
        assert len(nodes) == 3
        assert all(node.tag == "set-header" and node.attrib["exists-action"] == "delete" and not list(node) for node in nodes)
        assert {node.attrib["name"] for node in nodes} == {"Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key"}


def check_diagnostics(body):
    properties = body["properties"]
    assert properties["verbosity"] == "error" and properties["logClientIp"] is False
    for leg in ["frontend", "backend"]:
        for direction in ["request", "response"]:
            message = properties[leg][direction]
            assert message["body"] == {"bytes": 0} and message["headers"] == []
            assert message["dataMasking"]["headers"] == [
                {"mode": "Mask", "value": name} for name in
                ["Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key", "Cookie", "Set-Cookie"]
            ]
            assert message["dataMasking"]["queryParams"] == [
                {"mode": "Hide", "value": name} for name in
                ["access_token", "id_token", "refresh_token", "token", "code", "subscription-key"]
            ]
            assert "Authorization" in [entry["value"] for entry in message["dataMasking"]["headers"]]
            assert "access_token" in [entry["value"] for entry in message["dataMasking"]["queryParams"]]


def main():
    action_runs = {
        "f682_module_only_upgrade": 5, "f682_explicit_null_options": 5, "default_policy_render_unchanged": 5,
        "toolbox_unchanged_plan": 5, "toolbox_change_fixed_version": 5, "toolbox_remove_fixed_version": 5,
        "unchanged_publication": 5, "change_backend_path": 5, "change_backend_origin": 5,
        "unchanged_two_publications": 10, "remove_catalog_plan": 10,
        "remaining_publication_unchanged": 5,
        "resume_partial_plan": 5, "resume_second_plan": 5,
        "upgrade_published_plan": 5, "upgrade_second_plan": 5,
        "detect_subscription_drift_on_unchanged_plan": 5,
        "detect_endpoint_drift_on_unchanged_plan": 5,
    }
    found = set()
    policies = set()
    api_paths = set()
    summary = None
    with Path(sys.argv[1]).open(encoding="utf-8-sig") as stream:
        for line in stream:
            event = json.loads(line)
            name = event.get("@testrun")
            if event.get("type") == "test_summary":
                summary = event["test_summary"]
            if event.get("type") == "test_state" and name == "create_publication":
                resources = {resource["address"]: resource for resource in event["test_state"]["root_module"]["resources"]}
                check_api(resources["azapi_resource.this"]["values"])
                check_backend(resources["azapi_resource.backend"]["values"])
                api_paths.add("/mcp")
                check_policy(resources["azapi_resource.policy"]["values"]["body"]["properties"]["value"])
                check_diagnostics(resources["azapi_resource.diagnostics"]["values"]["body"])
                assert resources["azapi_resource.policy"]["values"]["schema_validation_enabled"] is True
                assert resources["azapi_resource.diagnostics"]["values"]["schema_validation_enabled"] is True
                release = resources["azapi_resource_action.subscription_free"]["values"]
                assert release["body"] == {"properties": {"subscriptionRequired": False}}
                assert release["method"] == "PATCH" and release["when"] == "apply"
                assert release["headers"] == {"If-Match": "*"}
                assert not release["action"] and release["response_export_values"] == []
                readback = resources["data.azapi_resource.publication"]["values"]
                assert readback["resource_id"] == resources["azapi_resource.this"]["values"]["id"]
                assert set(readback["response_export_values"]) == {"properties.subscriptionRequired", "properties.mcpProperties.endpoints", "properties.backendId"}
                assert readback["output"]["properties"]["subscriptionRequired"] is False
                assert readback["output"]["properties"]["backendId"] == "finops"
                backend_read = resources["data.azapi_resource.backend"]["values"]
                assert backend_read["resource_id"] == resources["azapi_resource.backend"]["values"]["id"]
                assert backend_read["output"]["properties"]["url"] == "https://finops.example.com"
                assert readback["output"]["properties"]["mcpProperties"]["endpoints"] == {"message": {"uriTemplate": "/mcp"}}
                policies.add("default")
            if event.get("type") != "test_plan":
                continue
            resources = [resource for resource in event["test_plan"].get("resource_changes", []) if resource.get("mode") == "managed"]
            if name in {"change_backend_path", "exact_backend_path_with_trailing_slash"}:
                api = next(resource for resource in resources if resource["address"] == "azapi_resource.this")
                backend_path = "/api/mcp/" if name == "exact_backend_path_with_trailing_slash" else "/api/mcp"
                check_api(api["change"]["after"], backend_path)
                api_paths.add(backend_path)
            if name == "origin_and_xml_escaping":
                policy = next(resource for resource in resources if resource["address"] == "azapi_resource.policy")
                check_policy(policy["change"]["after"]["body"]["properties"]["value"], custom=True)
                policies.add("custom")
            if name in {"resume_second_plan", "upgrade_second_plan"}:
                policy = next(resource for resource in resources if resource["address"] == "azapi_resource.policy")
                check_policy(policy["change"]["after"]["body"]["properties"]["value"])
                assert policy["change"]["after"]["read_query_parameters"] == {"format": ["rawxml"]}
            if name not in action_runs:
                continue
            assert len(resources) == action_runs[name], (name, len(resources))
            for resource in resources:
                address = resource["address"]
                expected = ["no-op"]
                if name in {"toolbox_change_fixed_version", "toolbox_remove_fixed_version"}:
                    if address == "azapi_resource.policy":
                        expected = ["update"]
                    if address == "azapi_resource_action.subscription_free":
                        expected = ["delete", "create"]
                if name == "change_backend_path" and address in {"azapi_resource.this", "azapi_resource.policy"}:
                    expected = ["update"]
                if name == "change_backend_path" and address == "azapi_resource_action.subscription_free":
                    expected = ["delete", "create"]
                if name == "change_backend_origin":
                    if address == "azapi_resource.backend":
                        expected = ["update"]
                    if address == "azapi_resource_action.subscription_free":
                        expected = ["delete", "create"]
                if name == "resume_partial_plan":
                    expected = {
                        "azapi_resource.this": ["update"],
                        "azapi_resource.backend": ["create"],
                        "azapi_resource.policy": ["update"],
                        "azapi_resource.diagnostics": ["create"],
                        "azapi_resource_action.subscription_free": ["create"],
                    }[address]
                if name == "upgrade_published_plan":
                    expected = {
                        "azapi_resource.backend": ["create"],
                        "azapi_resource.this": ["update"],
                        "azapi_resource.policy": ["update"],
                        "azapi_resource.diagnostics": ["no-op"],
                        "azapi_resource_action.subscription_free": ["delete", "create"],
                    }[address]
                    if address in {"azapi_resource.this", "azapi_resource.policy"}:
                        assert resource["change"]["before"]["id"] == resource["change"]["after"]["id"]
                    if address == "azapi_resource.this":
                        assert resource["change"]["before"]["body"]["properties"]["subscriptionRequired"] is False
                        assert resource["change"]["after"]["body"]["properties"]["subscriptionRequired"] is False
                        assert "backendId" not in resource["change"]["before"]["body"]["properties"]
                        assert resource["change"]["after"]["body"]["properties"]["backendId"] == "finops"
                        assert "serviceUrl" not in resource["change"]["after"]["body"]["properties"]
                if name == "remove_catalog_plan" and address.startswith('module.publication["catalog"].'):
                    expected = ["delete"]
                assert resource["change"]["actions"] == expected, (name, address, resource["change"]["actions"])
                if resource["type"] == "azapi_resource":
                    assert not resource["change"].get("replace_paths"), (name, address)
                # No service, identity, product, networking or tool resources.
                values = resource["change"].get("after") or resource["change"]["before"]
                assert values["type"].startswith("Microsoft.ApiManagement/service/apis@") or values["type"].startswith("Microsoft.ApiManagement/service/apis/") or values["type"] == "Microsoft.ApiManagement/service/backends@2025-09-01-preview", (name, address)
            found.add(name)
            print(f"{name}: expected actions, no service changes or API/policy replacement")
    assert found == set(action_runs), ("Missing action plans", set(action_runs) - found)
    assert policies == {"default", "custom"}, ("Missing rendered XML", policies)
    assert api_paths == {"/mcp", "/api/mcp", "/api/mcp/"}, ("Missing exact API dictionary body", api_paths)
    assert summary and summary["status"] == "pass", ("Test suite did not pass", summary)
    print("External backend/TLS, exact endpoint dictionary, JWT policy, streaming and token-safe diagnostics: passed")
    print("Offline action checks passed; live Azure idempotence and MCP calls remain downstream tests.")


if __name__ == "__main__":
    main()
