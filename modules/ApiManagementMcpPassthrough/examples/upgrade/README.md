# Upgrade an existing MCP publication

Run this procedure in the consumer repository with its existing backend/provider
configuration and authorized deployment process. No deployment runs in Modules.

For a publication pinned to `01b9d5dfa28389cb838443b22fab4eb262ffda70`, update
only the published Modules ref in the existing Terragrunt unit. The example
uses Contoso's fictional Git host. Keep your repository URL, name, path prefix,
state key and all access-policy/Origin settings.

```hcl
terraform {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/ApiManagementMcpPassthrough?ref=${get_env("MODULES_REF", "main")}" # new full published SHA
}

# Existing inputs remain, including api_management_id and access_policy.
# Example values, not deployment inventory:
# name             = "finops"
# path_prefix      = "finops"
# backend_origin   = "https://finops.example.com"
# backend_mcp_path = "/mcp"
```

1. Check that the existing APIM `backends/finops` name is available for this
   module; do not overwrite an unrelated/shared backend. Deployment permissions
   now include backend child read/write/delete.
2. Produce a complete refreshed plan of the existing publication unit. Expect
   one new `azapi_resource.backend`, an in-place API binding update, potentially
   an in-place policy write, and replacement of the subscription PATCH tracker.
   That tracker has no remote delete action. API/policy IDs, frontend URL and
   existing subscription-free access remain unchanged. No API, policy, gateway,
   network, external application or identity replacement is acceptable.
3. Apply only the reviewed consumer plan. The independent GETs must confirm the
   backend child name, origin, TLS flags, exact endpoint and subscriptionRequired
   false. Retain the original state; no API/policy import or state move is needed.
4. In the authorized pilot, verify private DNS/network access and anonymous
   rejection. Run initialize/tools/list and a permitted tool call through APIM;
   correlate backend HTTP logs to prove the exact `/mcp` path, not `/mcp/mcp`.
   Check the expected tools, principal/role and external backend identity without
   logging the Bearer. Keep the client's existing APIM URL.
5. Require a second complete plan with no differences before promoting the
   validated client connection. ARM metadata and mocked tests alone do not prove
   real tool routing, header forwarding, streaming or authorization.

The original Microsoft full-backend-URL sample omits endpoint properties. This
module retains the endpoint dictionary and follows Microsoft's sample at the
same ARM version: origin in the backend, path in the endpoint. Do not mix these
two conventions or add a rewrite policy just to hide a failed route test.
