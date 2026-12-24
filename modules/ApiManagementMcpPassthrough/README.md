# ApiManagementMcpPassthrough

Publishes one existing **Streamable HTTP MCP server** on an existing Azure API
Management service. The module owns a dedicated APIM backend child, an MCP API
child, its access policy, its Azure Monitor API diagnostic and a subscription
release action. It does not create or modify the APIM service, external MCP
application, networking, identities, role grants,
products, REST APIs or individual tools. The backend owns tool discovery and
authorization. Two module instances can publish independent routes on one gateway.

The native service primitive remains [ApiManagement](../ApiManagement/). Naming
and resource-group primitives are not applicable to this explicitly named child.
AzAPI is used because the pinned ARM MCP contract exposes passthrough transport
and endpoint properties directly; no service AVM composition is replaced.

## Requirements

| Dependency | Constraint / pinned contract | Verified locally |
| --- | --- | --- |
| Terraform | `>= 1.12.0` | `1.12.2`, matching CI |
| AzAPI | `~> 2.14` (`>= 2.14.0, < 3.0.0`) | `2.14.0` |
| API, backend, policy and API diagnostics ARM | `2025-09-01-preview` | Backend/policy/diagnostic schema validation retained; API exceptions below |
| Existing service read ARM | `2024-05-01` | `properties.gatewayUrl` |

MCP management uses a **preview** ARM version. This does not imply that a provider
mock has verified Azure acceptance. Microsoft documents MCP protocol 2025-06-18
and later, Streamable HTTP, tools/resources, and limitations including no prompts
or APIM workspaces. Check the current tier/region support of the existing service.

### External backend reference and exact path

The module creates `azapi_resource.backend` under the existing APIM service,
with the same child **name** as `var.name` (at most 80 characters). The API's
`properties.backendId` references that name, **not** the backend ARM ID. Each
publication owns one backend child; reserve that name in the separate `backends`
collection and do not share it with another publication/state. The module does
not create the application that implements MCP or any individual tool resources.

Microsoft's examples use two different path models:

| Official sample | Backend URL | API endpoint properties |
| --- | --- | --- |
| [Original MCP sample](https://github.com/Azure-Samples/AI-Gateway/blob/main/labs/mcp-from-api/src/ms-learn/mcp-server/pass-trought.bicep), `2024-06-01-preview` | Full URL (`/api/mcp` in its caller) | None; it also misspells `mcpPropperties` |
| [MCP OAuth sample](https://github.com/Azure-Samples/AI-Gateway/blob/main/labs/mcp-prm-oauth/src/bicep/apim-mcp/mcp-api.bicep), **`2025-09-01-preview`** | HTTPS origin only | Endpoint dictionary with `/mcp` |

This module follows the **same-version origin + endpoint model**: backend URL
is `trimsuffix(backend_origin, "/")`; the existing
`endpoints.message.uriTemplate` retains the exact `backend_mcp_path`. Thus the
configured destination is `https://mcp.example.com` plus `/mcp`, with the path
specified once. Do not include `/mcp` in `backend_origin`, or combine the older
full-URL model with this endpoint model. Legacy API `serviceUrl` is omitted from
the new body: the backend reference is the only configured routing selector.
No speculative `rewrite-uri` or `set-backend-service` policy is introduced.

The same-version sample uses endpoint key `mcp`, whereas this module preserves
`message` for compatibility with existing publications. The published
schema omits `backendId` despite the same-version Microsoft sample; the existing
API-only schema exception covers this omission too. These source checks support
the chosen configuration; they **do not prove the gateway's wire-level path or
precedence**. The consumer must confirm backend receipt of exactly `POST /mcp`
(or the configured path), never `/mcp/mcp`, and successful discovery/calls.

The backend uses ARM `protocol = "http"`, `type = "Single"`, an HTTPS URL, and
both `tls.validateCertificateChain` and `tls.validateCertificateName = true`.
Here `http` is the ARM protocol family; it does not downgrade the HTTPS URL.
No backend credentials, Authorization override or managed-identity substitution
are configured. Host/TLS use the backend hostname; Origin remains independently
configurable in the existing JWT policy.

An independent backend GET verifies its exact origin, protocol and both TLS
flags before the subscription-release action. An independent API GET verifies
`backendId` equals the child name, in addition to the existing subscription and
exact endpoint checks. Both outputs depend on both reads. A missing/wrong link,
wrong URL, duplicated URL path or disabled TLS validation fails readiness.

### Endpoint dictionary: published schema mismatch

The ARM API expects `mcpProperties.endpoints` to deserialize as
`Dictionary<string, McpEndpointContract>`. Sending the array in the published
`McpEndpoint[]` schema can return HTTP 400. The module sends an **object**
containing the exact backend path.

```hcl
mcpProperties = {
  transportType = "streamable"
  endpoints = {
    message = { uriTemplate = var.backend_mcp_path }
  }
}
```

The dictionary key replaces the array element's `name`; no nested `name` is sent.
Check the resource with an ARM GET after the PUT. For a backend configured at
`/mcp`, the expected value is `endpoints.message.uriTemplate = "/mcp"`.
A successful `deployments/validate` in Provider mode still requires that
service-side check.

A fully known, literal-body `terraform validate` probe using real AzAPI 2.14.0
reproduces the opposite embedded-schema requirement: the dictionary fails with
`expect array ... ObjectValue`; the old array passes when `backendId` is absent.
A separate literal-body probe confirms the embedded API schema also rejects
`backendId`; the strict backend resource/TLS schema passes. Therefore only
`azapi_resource.this` sets `schema_validation_enabled = false`. Policy,
diagnostic and backend resources retain schema validation. Provider constraints, ARM version,
input/output validations and the API/policy resource addresses are unchanged. Strict HCL assertions and the JSON checker compare the API body,
dictionary keys and exact paths; disabling the schema is not a substitute for
the downstream PUT test. Reevaluate this exception when a corrected published
schema/provider is available.

**Subscription-release correction in AzAPI 2.14.0:** `azapi_update_resource`
merges the API GET response, then filters it through `GetWriteOnly`. Its stale
array schema turns the confirmed endpoint dictionary into `null`. The API's
schema-validation flag does not bypass that updater filter. The module therefore
uses `azapi_resource_action.subscription_free` to send a targeted **PATCH** with
only `{ properties = { subscriptionRequired = false } }`. No endpoint or policy
body is merged into that request. The API Update ARM contract supports this PATCH.

A separate `data.azapi_resource.publication` GET follows the action. Before either
output is delivered, it requires `subscriptionRequired = false`, exactly one
`message` dictionary entry and **exact equality** of its `uriTemplate` with
`backend_mcp_path`, including any trailing slash. The action's cached output is
not readiness evidence. The GET also runs on subsequent unchanged plans.

A legacy publication configured only with `serviceUrl` can return an empty
tool list even when the external MCP server advertises tools. Check the API's
backend reference and exercise tool discovery through the gateway to confirm
that the request reaches the intended server.

No integration deployment or real MCP call is configured/run in this module
repository. The new backend binding and upgrade are verified **offline** only.
Backend PUT/API update acceptance, exact request path, original-token forwarding,
actual tool discovery/call and an empty second full plan remain consumer checks.

The caller configures AzAPI authentication/subscription. Its deployment identity
needs service read and child API/backend/policy/diagnostic read/write/delete
permissions. Backend read is required for the independent readiness check.
No data-plane agent permissions or app-role assignments are granted here.
Private DNS, approved PE, public-access closure, backend DNS/TLS reachability and
client network access are prerequisites owned by the consumer. This module reads
the service URL; it does not certify that the existing gateway is private.

## Inputs and outputs

| Input | Type | Default | Contract |
| --- | --- | --- | --- |
| `api_management_id` | `string` | required | Existing service ARM ID |
| `name` | `string` | required | Stable unique API and dedicated backend child name, 1-80 letters/digits/`_`/`-`, starting with a letter/digit |
| `path_prefix` | `string` | required | Unique client prefix such as `finops`; leading/trailing `/` normalized, no final `mcp`, query, fragment or dot segments |
| `backend_origin` | `string` | required | HTTPS DNS origin, optional port/trailing slash, **without the MCP path** |
| `backend_mcp_path` | `string` | `"/mcp"` | Exact backend endpoint, e.g. `/api/mcp`; trailing slash is preserved |
| `access_policy` | object, below | required | Tenant, audience, allowed clients and explicit application-role or delegated-user authorization |
| `backend_api_version` | `string` | `null` | Optional fixed, nonsecret `api-version` query value (e.g. `v1`); replaces all client values, no query in either URL input |
| `backend_origin_header` | `string` | `null` | Optional HTTPS HTTP `Origin` value required by the backend; no trailing slash |

```hcl
access_policy = {
  tenant_id          = "00000000-0000-0000-0000-000000000002"
  audiences          = ["00000000-0000-0000-0000-000000000003"]
  allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
  required_roles     = ["FinOps.Read"]
}
```

By default, the three collections are nonempty sets; **all** configured roles are required,
while any one accepted audience/client ID suffices. An agent's client/application
ID is compared with the v2 **`azp`** claim, not its service-principal object ID.
`oid` denotes the user in delegated tokens and the principal in app-only tokens;
it is not interchangeable with `azp`. The token must also have the configured
`tid`, `ver = 2.0`, a valid signature and expiry, and issuer
`https://login.microsoftonline.com/<tenant>/v2.0`. Invalid/missing tokens or claims
receive a generic 401. This initial module targets the public Azure Entra cloud.
Following Microsoft's VNet integration guidance, `openid-config` sets
`validate-connectivity="false"` to skip the deployment-time availability probe.
This does not disable runtime signature validation: the gateway must still reach
the Entra OpenID configuration/signing-key endpoints over HTTPS, including key
refresh. Consumers must allow that outbound DNS/network path.

Use the actual v2 token audience (normally the API application client ID), not
automatically the `api://.../.default` scope string used to request a token.
APIM forwards the **original Authorization Bearer**; no OBO exchange or APIM
managed-identity token substitution occurs. The backend must validate the same
token/audience and enforce its own permissions. In the default `application_roles` mode, both delegated and app-only tokens
must carry the required roles; that historical mode does not require an `scp` claim.
FinOps values are inputs, not module defaults. Do not put tokens in Terraform.

### Delegated users and token profiles (opt-in)

`access_policy` additionally accepts these optional fields:

| Field | Default | Contract |
| --- | --- | --- |
| `mode` | `"application_roles"` | `application_roles` or `delegated_user`; no automatic token-mode selection |
| `token_version` | `"2.0"` | `1.0` or `2.0`; selects metadata, issuer, version and client claim together |
| `required_roles` | `[]` | Nonempty in application-role mode; must be empty in delegated-user mode |
| `required_scopes` | `[]` | Nonempty in delegated-user mode; must be empty in application-role mode |

The historical required role list remains **semantically required** in the default
mode. Making its object attribute optional only allows the delegated contract.
Null optional attributes use their defaults. Missing/empty authorization lists,
null/blank elements, scope strings containing whitespace or APIM expression /
named-value markers (`@(`, `@{`, `{{`, `}}`), unsupported modes or
profiles, and a mixture of role and scope requirements fail validation.

| Token profile | OpenID metadata | Exact issuer | Client application claim |
| --- | --- | --- | --- |
| `1.0` | `https://login.microsoftonline.com/<tenant>/.well-known/openid-configuration` | `https://sts.windows.net/<tenant>/` | `appid` |
| `2.0` | `https://login.microsoftonline.com/<tenant>/v2.0/.well-known/openid-configuration` | `https://login.microsoftonline.com/<tenant>/v2.0` | `azp` |

Both profiles require the configured `tid`, exact `ver`, accepted `aud`, allowed
client application, signed token and future expiration. The `delegated_user` mode
emits `scp` with `match="all" separator=" "`: each configured permission must be
an entire element of the space-separated claim, in any order. For example,
`user_impersonation_extra` does not satisfy `user_impersonation`; app-only tokens
without `scp` fail. There is no substring test and no fallback between profiles.
APIM validates the token, then forwards the original Bearer for the backend to
validate again. The module does not exchange tokens or grant delegated consent.

For a Foundry Toolbox, use the audience and token profile actually received on
that route. An observed Azure CLI token for `https://ai.azure.com` was v1 with
`scp=user_impersonation`; that does **not** attest the Foundry client's `appid`.
Supply the client application ID evidenced during the Foundry acceptance test.
Do not allowlist Azure CLI as a shortcut, use a user/service-principal object ID,
or confuse that first caller with the Toolbox's downstream Dataverse OAuth client.
Foundry retains its UserEntraToken connection, Dataverse OAuth consent, destination
permissions and per-tool approvals. See the [Toolbox Terragrunt example](examples/toolbox/terragrunt.hcl).

### Fixed backend API version (opt-in)

`backend_api_version = "v1"` adds exactly one inbound
`set-query-parameter name="api-version" exists-action="override"` with one value,
after JWT validation. Microsoft documents that override retains only the listed
values, including when the client supplied conflicting or duplicate values.
Only a literal version identifier is accepted (letters, digits, `.`, `_`, `-`,
maximum 128 characters); expressions, query fragments and credentials are invalid.
Null emits no new policy. Other query parameters are not deliberately rewritten.

The backend origin remains an HTTPS origin, and `backend_mcp_path` an absolute
path without a query. For an example Toolbox, the origin is
`https://foundry.example.com`, the path is
`/api/projects/example/toolboxes/example/versions/1/mcp`, and the configured
backend request is that origin + path + `?api-version=v1`. The version in the
Toolbox path and the API protocol query version are independent. The client URL
remains `https://<gateway>/<prefix>/mcp`, without the backend query or path.
Changing the fixed query value updates the policy and replays the narrow
subscription-release action; it does not replace the API or backend child.

Microsoft permits API policies on native MCP servers, and documents this query
policy at API scope. The offline tests verify that exact configuration and the
documented override rule. They **do not prove** native MCP forwarding on each
protocol method: the consumer must confirm exactly one `api-version=v1` reaches
the Toolbox for `initialize`, `tools/list`, and tool calls, including missing,
conflicting and duplicate client values. See the [private acceptance procedure](examples/toolbox/README.md).

| Output | Meaning |
| --- | --- |
| `id` | ARM ID of the MCP API child |
| `mcp_url` | Complete client URL, `${observed_gateway_url}/${normalized_prefix}/mcp` |

Both outputs depend on the verified backend, policy, diagnostics and
subscription-free access. Use `mcp_url` directly in Foundry; **do not append `/mcp` again**. For a
prefix `finops`, origin `https://finops.example.com`, and path `/api/mcp`, the
frontend is `https://<gateway>/finops/mcp` and the configured destination is
`https://finops.example.com/api/mcp` (origin plus endpoint, once). The module
never adds another backend suffix; the actual request path is a pilot check.
It reads the existing service's gateway URL; custom-domain routing is outside
this initial interface.

## Traffic, policy ownership and diagnostics

The API exposes HTTPS only. `forward-request` disables request/response buffering
and redirects. The policy does not inspect bodies, retry calls, cache, rewrite
MCP payloads or alter `Accept`, `Content-Type`, `Mcp-Session-Id`,
`MCP-Protocol-Version` or `Last-Event-ID`. APIM derives the backend Host/TLS name
from the dedicated backend URL, rather than copying the incoming gateway hostname. An optional
Origin header does not change Host or Bearer. Response status and MCP headers
are preserved; credential response headers are removed. The backend must not
return tokens in tool results or response bodies. Timeouts and idle-connection
limits still apply: no-buffering does not promise unlimited stream duration.

The API policy deliberately has no `<base/>`: inherited policies must not replace
the user token, log it or buffer the stream. This owns this API's policy behavior;
it does **not** disable independent All APIs/Application Insights diagnostics or
external collectors. Consumers whose governance requires inherited policies
must resolve that contract before deployment, without silently adding `<base/>`.

The per-API `azuremonitor` diagnostic uses the built-in Azure Monitor logger,
zero body bytes and empty header lists on frontend/backend request/response.
Its five protected headers (Authorization, Proxy-Authorization,
Ocp-Apim-Subscription-Key, Cookie and Set-Cookie) use `mode = "Mask"`; Azure
rejects `Hide` for headers. Common token query names retain `mode = "Hide"`;
it creates no logger or diagnostic-settings destination. The service's existing
Azure Monitor export controls delivery and retention. No trace/event-hub logging
policy is introduced. Before publishing, check **all** inherited or independent
collectors (including Application Insights) for zero body capture and no
credential headers. Never send tokens in URLs: arbitrary secret query names or
tokens embedded in paths cannot be protected by a finite masking list. Check
backend logging too. These prerequisites also preserve streaming.

## Creation, retries and removal

ARM cannot attach a policy atomically within API creation. The graph is:

1. Create the dedicated HTTPS backend and independently verify its URL/TLS.
2. Create the MCP API referencing that backend, with `subscriptionRequired = true`.
3. Attach JWT policy and safe API diagnostics.
4. PATCH only `subscriptionRequired = false`, then independently GET the API and
   verify both subscription access and the exact backend endpoint.

The first resource ignores **only** `body.properties.subscriptionRequired`,
handing release to `azapi_resource_action.subscription_free`. Its PATCH targets
this API only, after backend verification, policy and diagnostic succeed. Changes
to the backend, API, policy or diagnostic replace the action tracker and rerun the same narrow PATCH;
this does not replace the API, policy or service. The action executes only on
apply, and deleting its Terraform tracker sends no remote DELETE.
`If-Match: *` is explicit for API creation/update/deletion and the release update.
After successful completion clients need **no APIM subscription key**. No key is
created, exported or passed to the backend. Existing all-access administrator
keys remain privileged; do not bind this publication to an open product elsewhere.

A failed first deployment retains subscription enforcement until the policy and
diagnostic dependencies succeed. Keep Terraform state and rerun a fresh plan;
do not remove protection to bypass an ARM error. This graph orders ARM writes,
but it does not prove gateway propagation timing: test anonymous rejection during
pilot rollout before switching clients. Existing global logging must already be
safe during this bootstrap. A subsequent unchanged real refresh/plan must be
checked before claiming service-side idempotence.

### Upgrade an existing publication from 01b9d5d

Keep the existing inputs, module instance address, `name`, `path_prefix`,
provider configuration and consumer state. Update only the module revision as
shown in [the upgrade example](examples/upgrade/README.md). There is no moved,
removed, API/policy import, or state deletion for this change.

Expected mocked upgrade: one backend child creation; API update in place to add
`backendId` and remove configured `serviceUrl`; policy may update in place because
its rawxml lookup is deferred behind the API update; diagnostic unchanged. The
subscription action tracker is replaced to replay its narrow PATCH (no remote
delete), while `subscriptionRequired=false` stays false on the existing API.
API/policy IDs and the Foundry URL stay identical. A second mocked plan has five
no-ops. The consumer's complete refreshed plan is the authority for real actions.

If a backend with the same name already exists, stop and resolve ownership;
do not overwrite a backend shared with other APIs or change the API name merely
to avoid the conflict. A previously unowned, deliberately reused backend requires
an explicit consumer adoption plan. New two-publication tests verify separate
backend children and retirement of only the selected route's resources.

### Earlier partial deployments and policy drift

`azapi_resource.this` and `azapi_resource.policy` keep their addresses and ARM
IDs. If a partial deployment contains only those two resources and the old
subscription updater never ran, retain the state. A refreshed plan should add
the backend, diagnostic and PATCH tracker and update the API binding in place.
The policy's new read-query metadata/format may require one in-place alignment.

If a different consumer already tracks `azapi_update_resource.subscription_free`,
the plan removes that old tracker and creates the action. AzAPI 2.14.0's updater
Delete is a no-op against Azure; the API/policy stay owned by their original
resources. Review those two tracker actions separately from business-resource
destruction. Do not use a cross-type `moved` block or remove the API from state.

Policy reads request `format=rawxml` on both the resource and a separate lookup.
A missing policy (404 only) selects the desired template for first creation.
When existing XML differs only by comments, outer whitespace or whitespace
between elements, the module reuses the exact observed XML. It does **not** trim
claim/attribute values, reorder elements or ignore policy changes. Tenant,
audience, allowed client, role, Origin and forwarding changes remain managed.
This conservative comparison is not general XML canonicalization; other textual
representations may still cause a safe policy update. Permission/server errors
are not treated as a missing policy.

The action has no live refresh of its own. Independent API readback makes an
unchanged plan fail if subscription access or the endpoint drifts. For an
unexpected `subscriptionRequired = true`, review a consumer plan with
`-replace='<module-address>.azapi_resource_action.subscription_free'` to replay
the narrow PATCH after policy/diagnostic validation. An endpoint mismatch needs
API investigation/correction, not bypassing the readiness check. No automatic
repeat PATCH is scheduled on an otherwise unchanged plan.

Stable caller keys isolate two module instances. A backend, role or prefix update
updates the affected backend/API/policy; a name or parent change replaces that
publication and its owned backend.
Removing one instance removes its API children, API and owned backend child,
never the service, external application or the other publication. The action tracker's removal does not delete the parent API.
For controlled depublication, first stop/revoke that route's clients at the
backend and verify rejection, then remove its module: normal Terraform teardown
deletes the policy before its API and is not an atomic access-revocation mechanism.
Do not concurrently mutate the same API from another state or the portal.

## Terragrunt example and downstream acceptance

See [examples/finops/terragrunt.hcl](examples/finops/terragrunt.hcl) for a
parameterized, environment-neutral FinOps consumer. Pin the published **full
commit SHA**. The consumer owns provider/backend generation and supplies its
existing APIM dependency and nonsecret publication settings. No new APIM service
or networking unit is required. Run deployment only from the consumer repository.

In the fictional Contoso example, the FinOps team publishes one MCP route on
its private APIM gateway. Before directing clients to the route, verify the
following from the intended client network.

- ARM accepts the backend and API binding as well as the policy/diagnostic bodies; the final
  API reports `subscriptionRequired = false` and retains the exact dictionary
  and backend path after release; a second full refresh/plan is empty. Stop
  cutover if the targeted PATCH does not preserve endpoints or any readback check fails.
- ARM backendId is the expected child name; that backend has the exact HTTPS
  origin and both TLS checks enabled. Inspect any residual serviceUrl on the
  existing API; stop if it conflicts with the effective backend route.
- Backend HTTP logs prove initialize/tools/list and a permitted tool call reach
  exactly the configured path, with the expected external tools. A successful
  initialize or empty APIM tools/list alone is not a passed routing test.
- Private DNS and TLS resolve/reach the gateway and backend from the actual client.
- Anonymous, wrong tenant/audience/client/role, v1, expired and unsigned requests
  fail; the allowed agent succeeds **without** an APIM subscription key.
- Backend recognizes the same `azp`/subject; its independently validated token is
  unchanged. Verify safely without printing or logging the raw token.
- Initialize, tools/list and a permitted FinOps call work; the backend alone
  defines the tool list. Session/protocol headers, streaming GET/POST, disconnect
  handling and DELETE (when implemented by the backend) pass through correctly.
- No `/mcp/mcp` route, response buffering, credential-bearing telemetry or tokens
  in responses; no secret is captured by global/backend diagnostics either.
- Two publications coexist; deleting one in an isolated consumer plan leaves
  the other and the service unchanged. Plan retirement while clients are revoked.

Foundry token acquisition/audience configuration, role consent and optional OAuth
discovery are consumer responsibilities. This module is a protected resource,
not an OAuth authorization server or metadata/discovery implementation.

## Offline validation

Every infrastructure provider is mocked in `tests/*.tftest.hcl`, including apply
and teardown. Tests cover ARM bodies, authentication contract, URL composition,
diagnostic exclusion, invalid inputs, two routes, unchanged plans and independent
removal. A synthetic partial-deployment fixture seeds the existing API/policy
addresses, verifies resume actions and checks a second plan with five no-ops. A separate fixture for the fully published
01b9d5d version checks in-place backend migration, unchanged IDs/client URL and
subscription access, and rejection of incorrect backend link/URL/TLS readbacks.
A frozen synthetic `f682dc4` completed-publication fixture additionally checks a
module-only FinOps upgrade with **five no-ops**, exact historical policy rendering,
unchanged endpoint/backend, and explicitly null new options. Toolbox tests cover
both delegated profiles, whole-scope requirements, invalid/incomplete contracts,
fixed query configuration and policy-only query changes.
Security/forwarding mutations remain detectable despite XML whitespace/comment
normalization; a missing policy and incorrect release readbacks are covered. They do not contact Azure or establish live MCP interoperability.

```text
terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate
terraform test -json -verbose > tests.jsonl
python tests/check_plan_actions.py tests.jsonl
python tests/check_toolbox_policy.py tests.jsonl
python tests/check_local_schema.py tests.jsonl --work-dir <new-external-cache-directory>
```

The JSON checker verifies actual resource actions in synthetic plans and parses
the rendered policy as XML. Keep test logs outside tracked source. The ordinary
CI Terraform test suite also checks the contract; action/XML evidence is an
additional offline check. `check_toolbox_policy.py` interprets the **rendered**
JWT claim rules against synthetic claims (correct user, missing/partial scope,
app-only token, wrong client/audience/tenant/issuer/version and expired claims),
and models the documented query override on duplicate values. This is not a JWT
signature implementation or an APIM runtime emulator. Real signed-token rejection,
private discovery/calls, user consent and an empty live second plan remain pilot checks.

`check_local_schema.py` consumes only that synthetic log, copies the initialized
AzAPI 2.14.0 plugin/lock configuration into a new isolated directory and invokes
backend-disabled init plus **validate only** (no plan/apply or Azure request).
It checks four cases: the complete API with its API-only workaround passes;
isolated endpoint-dictionary and backendId omissions fail embedded validation;
the old array without backendId passes as a control. The new backend body and
TLS flags retain strict native schema validation in all four cases. The scratch directory and JSON reports are retained.
Use `--terraform <path>` to select the CI Terraform executable. Mocked tests and
this schema probe do not establish wire-level idempotence; the corrected
diagnostic/PATCH/readback/second-plan checks above remain downstream work.

## References

- [Set query parameter: override and supported scopes](https://learn.microsoft.com/azure/api-management/set-query-parameter-policy)
- [APIM named-value substitution](https://learn.microsoft.com/azure/api-management/api-management-howto-properties)
- [Entra access-token versions and matching metadata](https://learn.microsoft.com/entra/identity-platform/access-tokens#v10-and-v20-tokens)

- [Microsoft MCP management and passthrough ARM example](https://learn.microsoft.com/azure/api-management/manage-mcp-servers-rest-api)
- [Expose an existing MCP server: endpoint and limitations](https://learn.microsoft.com/azure/api-management/expose-existing-mcp-server)
- [API schema, 2025-09-01-preview](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2025-09-01-preview/service/apis)
- [Backend schema, 2025-09-01-preview](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2025-09-01-preview/service/backends)
- [API diagnostic schema, 2025-09-01-preview](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2025-09-01-preview/service/apis/diagnostics)
- [JWT validation](https://learn.microsoft.com/azure/api-management/validate-jwt-policy) and [Entra claims](https://learn.microsoft.com/entra/identity-platform/access-token-claims-reference)
- [Forward request and streaming](https://learn.microsoft.com/azure/api-management/forward-request-policy)
- [Backend hostname behavior](https://learn.microsoft.com/azure/architecture/best-practices/host-name-preservation#implementation-guidance-for-common-azure-services)
- [API Update PATCH, 2025-09-01-preview](https://learn.microsoft.com/rest/api/apimanagement/api/update?view=rest-apimanagement-2025-09-01-preview)
- [AzAPI 2.14.0 action implementation](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/services/azapi_resource_action_resource.go) and [resource lookup](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/docs/data-sources/resource.md)
- [AzAPI 2.14.0 updater's schema filter](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/services/azapi_update_resource.go#L491) and [array conversion](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/azure/types/array_type.go#L45)

## Changelog

### Next global release

- Add opt-in fixed backend `api-version`, delegated-user authorization with exact
  scope matching, and explicit Entra v1/v2 profiles. Preserve FinOps defaults,
  policy rendering, endpoint/backend and all five resource addresses. Add frozen
  f682 upgrade checks, offline claim/query simulations and a private Toolbox
  candidate/rollback recipe; no Azure deployment is performed by these tests.

- Add a dedicated HTTPS APIM backend, reference its child name from the existing
  MCP API and independently verify the binding, URL and TLS before readiness.
  Use same-version Microsoft origin + endpoint composition, preserve existing
  API/policy addresses and Foundry URL, and document the in-place upgrade and
  remaining real routing acceptance checks.
- Correct the MCP endpoint collection from an array to a dictionary keyed by
  `message`, with an API-only embedded-schema exception for AzAPI 2.14.0. Add
  exact-body/path assertions and an offline native schema probe. The publication
  readback checks the exact `message.uriTemplate`.
- Fix diagnostic headers to `Mask`, keeping token query parameters `Hide` and
  body/header collection disabled on all four message paths.
- Stabilize policy `rawxml` reads and preserve ARM formatting only for equivalent
  content; retain detection of JWT and forwarding changes.
- Replace the unsafe merged subscription PUT with a targeted PATCH and independent
  exact-path readback. Keep API/policy addresses; document the tracker transition
  for any consumer that already applied the previous updater.
- Add an independent MCP Streamable HTTP passthrough publication with parameterized
  Entra v2 access, original Bearer forwarding, safe API diagnostics and a gated
  transition to subscription-free clients. No existing module or resource changes.
