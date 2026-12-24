"""Inspect mock Terraform plans and rendered policies. Never contact Azure.

The claim model interprets required-claims after signature verification; it is
NOT a JWT verifier or an APIM runtime. Pass terraform test -json -verbose output.
"""
from copy import deepcopy
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET


def accepts(jwt, claims):
    if claims.get("exp", 0) <= 1000:
        return False
    for key, path in [("iss", "issuers/issuer"), ("aud", "audiences/audience")]:
        if claims.get(key) not in [node.text for node in jwt.findall(path)]:
            return False
    for rule in jwt.findall("required-claims/claim"):
        value = claims.get(rule.attrib["name"])
        if value is None:
            return False
        if "separator" in rule.attrib:
            if not isinstance(value, str):
                return False
            values = value.split(rule.attrib["separator"])
        else:
            values = value if isinstance(value, list) else [value]
        matches = [node.text in values for node in rule]
        if not (all(matches) if rule.attrib["match"] == "all" else any(matches)):
            return False
    return True


def check_policy(xml, leg, version="2.0", origin=False):
    root = ET.fromstring(xml)
    inbound = root.find("inbound")
    assert [n.tag for n in inbound] == ["validate-jwt", "set-header"] + (["set-backend-service"] if leg == "rest" else []) + (["set-header"] if leg == "rest" and origin else [])
    jwt = inbound[0]
    assert jwt.attrib == {
        "header-name": "Authorization", "require-scheme": "Bearer",
        "require-expiration-time": "true", "require-signed-tokens": "true",
        "failed-validation-httpcode": "401", "failed-validation-error-message": "Unauthorized",
    }
    tenant = "00000000-0000-0000-0000-000000000002"
    issuer = f"https://sts.windows.net/{tenant}/" if version == "1.0" else f"https://login.microsoftonline.com/{tenant}/v2.0"
    client_claim = "appid" if version == "1.0" else "azp"
    rules = {n.attrib["name"]: n for n in jwt.findall("required-claims/claim")}
    assert set(rules) == {"tid", "ver", "scp", "roles", client_claim}
    assert rules["roles"].attrib["match"] == "any"
    assert rules["scp"].attrib == {"name": "scp", "match": "all", "separator": " "}
    assert jwt.find("openid-config").attrib == {
        "url": f"https://login.microsoftonline.com/{tenant}{'' if version == '1.0' else '/v2.0'}/.well-known/openid-configuration",
        "validate-connectivity": "false",
    }
    header = inbound[1]
    assert header.attrib == {"name": "Authorization", "exists-action": "override"}
    assert header.findtext("value") == '@(context.Request.Headers.GetValueOrDefault("Authorization", ""))'
    if leg == "rest":
        assert inbound[2].attrib == {"backend-id": "modules-rest"}
    assert root.find("backend/forward-request").attrib == {
        "buffer-request-body": "false", "buffer-response": "false", "follow-redirects": "false",
    }
    for section in ["outbound", "on-error"]:
        nodes = root.find(section)
        assert len(nodes) == 3
        assert {n.attrib["name"] for n in nodes} == {"Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key"}
        assert all(n.tag == "set-header" and n.attrib["exists-action"] == "delete" and not list(n) for n in nodes)
    valid = {"tid": tenant, "ver": version, "iss": issuer, "aud": "api://example-portal", "exp": 2000,
             client_claim: "00000000-0000-0000-0000-000000000003", "scp": "access_as_user", "roles": ["Catalogue.Reader"]}
    assert accepts(jwt, valid)
    assert accepts(jwt, dict(valid, scp="extra access_as_user another"))
    for role in [n.text for n in rules["roles"]]:
        assert accepts(jwt, dict(valid, roles=[role]))  # ANY role, not all roles.
    rejected = [
        {}, dict(valid, scp=None), dict(valid, scp=""), dict(valid, scp="access_as_user_extra"),
        dict(valid, scp="prefix_access_as_user"), dict(valid, roles=[]), dict(valid, roles=["Other"]),
        dict(valid, tid="different"), dict(valid, iss="https://example.com/"), dict(valid, aud="other"),
        dict(valid, ver="1.0" if version == "2.0" else "2.0"), dict(valid, exp=999),
        dict(valid, **{client_claim: "00000000-0000-0000-0000-000000000099"}),
    ]
    assert all(not accepts(jwt, claims) for claims in rejected)
    # Verify whole-element ALL semantics if a consumer adds a second scope.
    two_scopes = deepcopy(jwt)
    ET.SubElement(two_scopes.find("required-claims/claim[@name='scp']"), "value").text = "other_scope"
    assert not accepts(two_scopes, valid)
    assert accepts(two_scopes, dict(valid, scp="access_as_user other_scope"))


def main():
    events = [json.loads(line) for line in Path(sys.argv[1]).read_text(encoding="utf-8-sig").splitlines()]
    summaries = [e["test_summary"] for e in events if e["type"] == "test_summary"]
    assert len(summaries) == 1 and summaries[0]["status"] == "pass", summaries
    plans = {e["@testrun"]: e["test_plan"] for e in events if e["type"] == "test_plan"}
    expected_changes = {
        "unchanged": {}, "two_unchanged": {},
        "rest_http_type_readback": {}, "rest_omitted_type_readback": {},
        "add_tools_plan": {'azapi_resource.tool["search_modules"]': ["create"], 'azapi_resource.tool["preview_terragrunt"]': ["create"]},
        "remove_tools_plan": {'azapi_resource.tool["search_modules"]': ["delete"], 'azapi_resource.tool["preview_terragrunt"]': ["delete"]},
        "remove_first_tool": {'module.publication["first"].azapi_resource.tool["get_module"]': ["delete"]},
    }
    for name, expected in expected_changes.items():
        changes = [r for r in plans[name]["resource_changes"] if r["mode"] == "managed"]
        assert len(changes) >= 10, (name, len(changes))
        if name in {"rest_http_type_readback", "rest_omitted_type_readback"}:
            assert len(changes) == 10, (name, len(changes))
        actual = {r["address"]: r["change"]["actions"] for r in changes if r["change"]["actions"] != ["no-op"]}
        assert actual == expected, (name, actual, expected)
    pilot = next(e["test_state"] for e in events if e["type"] == "test_state" and e["@testrun"] == "pilot")
    resources = {r["address"]: r["values"] for r in pilot["root_module"]["resources"] if r["mode"] == "managed"}
    assert len(resources) == 10
    for resource in resources.values():
        if "schema_validation_enabled" in resource:
            assert resource["schema_validation_enabled"] is True
        assert "/service/" in resource.get("parent_id", resource.get("resource_id", ""))
        assert resource["type"] != "Microsoft.ApiManagement/service@2025-09-01-preview"
    for leg in ["rest", "mcp"]:
        check_policy(resources[f'azapi_resource.policy["{leg}"]']["body"]["properties"]["value"], leg)
        diagnostic = resources[f'azapi_resource.diagnostics["{leg}"]']["body"]["properties"]
        for side in ["frontend", "backend"]:
            for direction in ["request", "response"]:
                message = diagnostic[side][direction]
                assert message["body"] == {"bytes": 0} and message["headers"] == []
                assert message["dataMasking"]["headers"] == [{"mode": "Mask", "value": name} for name in ["Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key", "Cookie", "Set-Cookie"]]
                assert all(p["mode"] == "Hide" for p in message["dataMasking"]["queryParams"])
    for r in plans["v1_and_origin"]["resource_changes"]:
        if r["type"] == "azapi_resource" and r["name"] == "policy":
            check_policy(r["change"]["after"]["body"]["properties"]["value"], r["index"], "1.0", True)
    print("PASS: 7 mock plan action comparisons, including ten no-ops for both REST type readbacks; exact resource scope; v1/v2 JWT claim models on both APIs; request-only Bearer; redacted diagnostics.")
    print("No cryptographic JWT, Azure PUT or internal MCP-to-REST forwarding was executed.")


if __name__ == "__main__":
    main()
