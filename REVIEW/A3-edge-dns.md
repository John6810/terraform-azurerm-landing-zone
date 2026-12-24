# A3 — Edge and DNS module reviews

## ApiManagement — 2026-12-08

Scope: new native `azurerm_api_management` service primitive, reviewed against
base `09ee05648a3ba3e3d85f8940cef693bef27467e3`. A3 covers its gateway and network
responsibility. The requested implementation uses AzureRM rather than an MCP
publication stack. Existing modules are unchanged.

Evidence: resolved AzureRM **4.81.0** schema and
[versioned provider source](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.81.0/internal/services/apimanagement/api_management_resource.go),
Naming **0.4.3**, and the
[ARM service name contract](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2024-05-01/service).
The focused reviewer inspected source, examples and tests without executing
Azure operations. Parent validation and CI are recorded in the delivery PR.

| ID | Severity | Finding and evidence | Resolution |
| --- | --- | --- | --- |
| APIM-F1 | IMPORTANT | An unconditional `tenant_access { enabled = false }` still fails AzureRM's Create/Update guards on v2 and Consumption (provider lines 1015 and 1236). Mocked apply alone does not execute those guards. | Resolved: declare the block only on classic Developer/Basic/Standard/Premium; document the tier restriction. |
| APIM-F2 | MINOR | Requiring a 2-character name rejected a native-valid 1-character name; ARM and the provider allow 1-50 characters. | Resolved: use the matching 1-50 regex and add `single_character_name`. |

The Naming assertion was aligned with the actual pinned module output
(`apimappnprdgwcportal`, without separators). No shared naming implementation was
changed. Action-level test-log checks verify a no-op second plan and update-only
tags/public-access plans, in addition to resource-ID assertions.

Verdict: **COMPLIANT within the reviewed source/contract scope**, with both
findings resolved. This is not evidence of service deployment, regional capacity,
Private Endpoint approval, DNS reachability or API authentication. Public closure
requires the documented downstream sequence; no bypass/ignore hides the native
public-access attribute.

## ApiManagementMcpPassthrough — 2026-12-08

Scope: new child-only Streamable HTTP MCP publication on an existing APIM,
based on `d03984625a3e9eca2b5977596c66497bacb1a546`. A3 covers the gateway
publication boundary. No existing service/module is changed. The independent
reviewer inspected source, test contracts and official Microsoft references
without file edits or Azure calls.

Evidence: resolved AzAPI **2.14.0**, Terraform **1.12.2**, pinned
`Microsoft.ApiManagement/service/apis@2025-09-01-preview` and its policy/diagnostic
schemas, Microsoft passthrough examples, validate-jwt/forward-request policies,
Entra v2 claims and the documented built-in Azure Monitor API logger.

| ID | Severity | Finding and evidence | Resolution |
| --- | --- | --- | --- |
| APIM-MCP-F1 | MINOR | The initial API name validation admitted 1-256 characters, but the pinned ARM/REST API contract limits apiId to 80. Names of 81-256 characters would fail Azure validation. | Resolved: restrict to 1-80, correct the README, test 80 accepted and 81 rejected. |

The policy also follows Microsoft's VNet guidance by disabling only the
deployment-time OpenID connectivity probe. Runtime issuer/signature/expiry and
claim validation remain mandatory; Entra/JWKS outbound connectivity remains a
consumer prerequisite. No credentials or data-plane permissions are introduced.

Parent checks cover the pinned schema, formatting, mocked Terraform runs,
rendered XML, action-level no-op/update/removal plans, Terragrunt example format
and TFLint. The local Checkov 3.4.3 targeted scan reports no parsing failures but
**zero covered resources** for this AzAPI-only module; it is not evidence of ARM
body or policy security. The delivery PR records the final test and CI results.

Verdict: **COMPLIANT within the reviewed source/contract scope**, with F1 resolved.
Mocked idempotence does not prove Azure read/merge/PUT normalization, propagation,
token validation or MCP streaming. The README explicitly assigns private DNS,
JWT/JWKS, safe inherited/global/backend logging, two-route Azure acceptance and
a second full refresh/plan to the consumer. It documents both the subscription
bootstrap and the policy-before-API teardown window requiring controlled client
revocation. Preview ARM support must be verified by the pilot before cutover.

### Endpoint dictionary correction — 2026-12-08

The consumer of `4eff3ea72e45c3e4c696a58ed0b36019928f3fd0` reported a real
HTTP 400 on API creation: `mcpProperties.endpoints` could not deserialize from
an array into `Dictionary<string, McpEndpointContract>`. This new service-side
evidence supersedes the initial schema-based collection assumption above.
The failure is consumer-reported; no live call was made from Modules.

| ID | Severity | Finding and evidence | Resolution |
| --- | --- | --- | --- |
| APIM-MCP-F2 | IMPORTANT | The array in `main.tf` matched the published `McpEndpoint[]` schema but the service rejected its collection type. Provider 2.14.0 native local validation rejects the proposed dictionary instead. ARM Provider-mode deployment validation reportedly accepted both forms, so it was not a PUT acceptance test. | Array corrected to `{ message = { uriTemplate = var.backend_mcp_path } }`; embedded validation disabled only for the API. Strict complete-body/path assertions and a real-provider offline schema probe protect the workaround. **The message value's fields, successful PUT/readback and real second-plan idempotence remain unconfirmed until the consumer pilot.** |
| APIM-MCP-F3 | IMPORTANT | If the API GET returns a dictionary, AzAPI 2.14.0's updater merges it, calls `GetWriteOnly`, and converts the array-schema/object mismatch to `endpoints: null` before PUT (`azapi_update_resource.go:491,514,531`; `array_type.go:45-56`; `object_type.go:83-87`). The API's schema flag does not apply to this filter. Actual GET shape and Azure null semantics remain unobserved. | **Open: pilot acceptance required.** An address-preserving postcondition now detects a missing/non-dictionary message endpoint after release, alongside the subscription check. It cannot prevent the PUT or guarantee the exact path. No supported updater bypass was found. A durable provider fix or separately scoped PATCH/action migration may be necessary. |

Input/output contracts, resource addresses, API version/provider constraints,
JWT policy, diagnostics and subscription release are preserved. Existing
authentication/streaming/two-route tests remain. The new native schema probe
runs only backend-disabled init/validate against a synthetic literal body,
not a deployment or an ARM preflight. No state migration or Azure operation
is performed. The latest delivery PR records executed checks and their results.

Latest verdict: **offline correction validated; pilot candidate with open F3**.
The previous reviewed-scope verdict is retained as historical evidence, not
as proof that the original array or the new value shape was deployable.


### Partial-publication resume correction — 2026-12-08

Starting point: `eb4806e54ffee8086f6d452552d45003c5f36442`. New consumer evidence:
the API and policy were created successfully and ARM returned the dictionary
`endpoints.message.uriTemplate = "/mcp"`. The diagnostic failed because Azure
accepts only `Mask` for header entries; the subscription updater never executed.
These are consumer observations, not Azure operations performed by Modules.

| ID | Severity | Finding and evidence | Resolution |
| --- | --- | --- | --- |
| APIM-MCP-F2 | IMPORTANT | The consumer has now confirmed both the dictionary and `message.uriTemplate` value contract through a successful PUT/GET. | Resolved collection/value defect; keep the API-only embedded-schema exception while AzAPI's published schema remains array-shaped. |
| APIM-MCP-F3 | IMPORTANT | The observed dictionary activates the previously documented `GetWriteOnly` loss in the merged subscription PUT. | Replace only the release tracker with a direct `azapi_resource_action` PATCH containing `subscriptionRequired=false`, after policy/diagnostics. An independent GET guards false and the exact message path on every plan. The existing API/policy addresses and IDs remain unchanged. Pilot updater was absent; other consumers receive explicit tracker-transition guidance. |
| APIM-MCP-F4 | IMPORTANT | Twenty diagnostic header masking entries used `Hide`; the service requires `Mask` for headers. | Use `Mask` for all five headers on all four message paths, retaining `Hide` for query parameters, body bytes zero and empty collected headers. Exact-body assertions distinguish both modes. |
| APIM-MCP-F5 | IMPORTANT | Policy GET defaults to `xml`; even `rawxml` GET removes comments/reindents the same policy, producing persistent textual drift. | Request rawxml on resource refresh and a 404-tolerant direct lookup. Reuse observed XML only when comments/outer/inter-element whitespace account for the difference. Claims, attribute values, element order and forwarding remain compared; no policy lifecycle ignore. |

Provider evidence is AzAPI 2.14.0: action requests send the configured body
without updater GetWriteOnly merging; action Read is state-only and its Delete
performs no operation when `when=apply`. The old updater Delete also performs
no remote deletion. API Update PATCH is documented for 2025-09-01-preview.
Resource CreateUpdate retains the planned body after its read-after-write, while
subsequent Read adopts the refreshed body. Using identical rawxml reads lets the
lookup compare ARM's representation without suppressing a security change.

The independent review examines source/schema and lifecycle ordering, not live
Azure behavior. Synthetic mock tests seed only existing API/policy resources,
expect no API replacement, an in-place policy representation alignment and two
new diagnostic/PATCH trackers; the second plan has four no-ops. Mutated tenant,
audience, client, role, attribute/text whitespace and forwarding values remain
detectable. Independent-read guards reject subscription/path drift even on an
unchanged plan. Two-publication no-op and independent removal coverage remains.

Latest verdict: **source defects corrected; Azure acceptance still required for
the diagnostic/PATCH/normalization and the real second plan**. No infrastructure
or production state was read or modified. The action does not automatically
repair subscription drift: readback fails closed, and the README documents an
explicit consumer replacement of the narrow action tracker after plan review.
The delivery PR records the final executed check and CI results.


### External MCP backend binding - 2026-12-09

Starting point: `01b9d5dfa28389cb838443b22fab4eb262ffda70`. The consumer reported
that the publication initialized but returned an empty APIM tools list, with no
requests reaching the external application; direct discovery worked. ARM showed
backendId null and no backend children. No live observation was performed here.

| ID | Severity | Finding and evidence | Resolution |
| --- | --- | --- | --- |
| APIM-MCP-F6 | IMPORTANT | The serviceUrl-only configuration matched the REST documentation but did not bind the consumer publication to its external MCP server. The official AI-Gateway sample at the exact 2025-09-01-preview version uses backendId=backend.name, an origin-only HTTPS backend and a separate endpoint path. | Add a dedicated backend child with strict certificate chain/name validation. Bind the existing API by child name and omit serviceUrl from its configured body. Independent GETs verify the expected reference, URL/protocol/TLS, existing exact endpoint and subscription-free access before outputs. Preserve API/policy IDs and frontend URL. Runtime acceptance remains pending in the consumer. |

Evidence: [exact-version Microsoft sample](https://github.com/Azure-Samples/AI-Gateway/blob/main/labs/mcp-prm-oauth/src/bicep/apim-mcp/mcp-api.bicep),
[backend schema](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2025-09-01-preview/service/backends),
resolved AzAPI 2.14.0 and Terraform 1.12.2. The API's published/embedded schema
omits backendId; a literal native-provider validate probe isolates this omission,
separately from the known endpoint-array mismatch. Only the API retains the
schema exception; the backend/TLS schema is validated normally. API writes send
the planned body directly, without the updater GetWriteOnly merge/filter.

The older sample mentioned in the request uses a full backend URL and no endpoint
properties. Do not combine that model with a second configured path. The chosen
same-version sample uses endpoint key mcp, whereas this module retains message
and streamable to preserve the already accepted API contract. That difference,
legacy serviceUrl retention by ARM, actual path composition and tool dispatch
require pilot verification; no mock or schema check proves POST /mcp traffic.

An independent read-only review found no confirmed source blocker. Synthetic
upgrade tests seed all four previously published resources with subscription
access already false, then expect one new backend, in-place API/policy updates,
an unchanged diagnostic and a PATCH tracker replacement with no remote delete.
The next plan has five no-ops; separate tests preserve two publications and
independent retirement. Negative readbacks reject missing/wrong/ARM-ID backend
references, wrong HTTP/HTTPS origins, duplicate paths and disabled TLS checks.
JWT, Origin, original Bearer, diagnostics and streaming policy assertions remain.

Verdict: **backend binding corrected in source; real passthrough acceptance is
not yet established**. README and the upgrade example require actual backend
HTTP logs, external tools/list and tool invocation, identity/role checks,
anonymous rejection, private connectivity and an empty real second plan before
client promotion. No production state, Azure deployment or real MCP call was
performed from Modules. Delivery PR records the final executed check results.


### Foundry Toolbox delegated publication - 2026-12-09

Scope: ApiManagementMcpPassthrough extension from
f682dc474c54f3632ece7193b2b6c96327a9ef20. Existing F1-F6 history is retained.
The explicit delegated_user mode requires every scp element, with a space
separator and no substring comparison. token_version selects the tenant issuer,
OpenID metadata, ver and appid/azp together. The default remains application_roles
with v2 and the existing FinOps policy. backend_api_version is an optional literal
query override; the backend origin and absolute endpoint remain separate.

| Finding | Severity | Evidence and impact | Resolution |
| --- | --- | --- | --- |
| APIM-MCP-F7 | MINOR | A non-whitespace scope such as a named-value reference could be accepted as though it were a literal permission. APIM documents substitution inside element values. This is a configuration-contract defect, not a demonstrated remote-client bypass. | Reject named-value delimiters and expression markers in the new required_scopes input; retain historical role/audience inputs. Add four negative tests and document literal permissions. Direct expression execution in claim/value was not established; those markers are rejected defensively. |

Sources: [JWT required claims and separator](https://learn.microsoft.com/azure/api-management/validate-jwt-policy),
[Entra token versions](https://learn.microsoft.com/entra/identity-platform/access-tokens#v10-and-v20-tokens),
[query override semantics](https://learn.microsoft.com/azure/api-management/set-query-parameter-policy),
[named-value substitution](https://learn.microsoft.com/azure/api-management/api-management-howto-properties),
and [native MCP API policies](https://learn.microsoft.com/azure/api-management/expose-existing-mcp-server#configure-policies-for-the-mcp-server).

Independent source review found no blocking defect. The final module checks use
Terraform 1.12.2 and AzAPI 2.14.0, without dependency upgrades. A frozen synthetic
f682 publication plans five no-ops; default XML rendering is identical apart from
checkout line endings. Older resume/upgrade and two-route retirement checks remain.
The rendered-policy checker tests synthetic accepted/rejected claim sets and the
documented fixed-query override, including duplicates. It is not a cryptographic
JWT verifier or an APIM policy execution engine. Delivery PR records final counts.

Verdict: source contract implemented, F7 corrected. Real signature validation,
query propagation on each native MCP method, private Toolbox calls, user consent,
route comparison and a live second no-op plan remain consumer acceptance checks.
The example requires an attested Foundry client ID, not a CLI or Dataverse client.
No Azure deployment, production state read, consumer edit or agent promotion was
performed. The candidate procedure retains the direct route and requires no writes.


## ApiManagementRestMcp - 2026-12-10

New native REST-to-MCP publication module, reviewed from base
ed2dd7eb51e462cb148fb42d3dabfdacf8237087. Existing APIM service and other
publications remain caller-owned; no existing module is changed. AzAPI children
pin 2025-09-01-preview: REST import, native MCP API, stable per-tool resources,
HTTPS backend, two delegated policies and two redacted diagnostics. Narrow PATCH
trackers release subscription-free access only after secured bootstrap. Independent
reads check exact API paths/types, backend TLS and tool references/allowlist.

| Finding | Severity | Evidence and impact | Resolution |
| --- | --- | --- | --- |
| APIM-REST-MCP-F1 | MINOR | Example preview request used an inline operation object schema; APIM documents unsupported inline definitions. | Resolved: components.schemas.PreviewRequest and internal reference, preserving module/destination arguments. |
| APIM-REST-MCP-F2 | MINOR | tool_ids omitted the backend readback dependency promised for all outputs. | Resolved: depends_on now includes data.azapi_resource.backend, matching the other outputs. |

Independent reviewer checked both policies (all delegated scopes AND any allowed
role), tenant/issuer/audience/profile checks, original request Bearer without
response reflection, stable names, narrow PATCHes and versioned ARM evidence.
README distinguishes header/query credential validation from caller-owned payload
schemas; it does not claim exhaustive semantic scanning of bodies/responses.
It requires two-stage tool removal before removing REST operations from OpenAPI.

Executed locally: Terraform 1.12.2 fmt/init-backend-false/validate; 41 fully mocked
Terraform runs; five actual mock plan action comparisons (repeat no-ops, tool-only
addition/removal and isolation of a second publication); parsed v1/v2 policy and
synthetic accepted/rejected claim models on both APIs; native AzAPI 2.14.0 schema
validation of eight literal resource bodies with no bypass; TFLint 0.64.0 with
azurerm ruleset 0.29.0; Terragrunt 0.99.5 example formatting. Final CI results are
recorded in the delivery PR. Provider ranges and existing modules are unchanged.

Verdict: source contract reviewed, F1/F2 resolved. Mock plans and signature-policy
attributes are not proof of runtime JWT validation. Native MCP-to-REST Bearer
propagation, actual PUT/import fidelity, private tools/list and invocation,
backend destination authorization, global policy/telemetry behavior and an empty
real second plan remain mandatory consumer acceptance. No Azure request,
production-state inspection, consumer edit or promotion was performed here.

Evidence: [MCP ARM examples](https://learn.microsoft.com/azure/api-management/manage-mcp-servers-rest-api),
[OpenAPI import restrictions](https://learn.microsoft.com/azure/api-management/api-management-api-import-restrictions),
[JWT policy](https://learn.microsoft.com/azure/api-management/validate-jwt-policy),
[request/response header direction](https://learn.microsoft.com/azure/api-management/set-header-policy).


### Imported REST API readback correction - 2026-12-10

Base: 9d42b375d6fb0b26d40bdd503d21ce6833f24c83. The consumer reported
successful creation of all ten managed objects, followed by an apply/plan
postcondition failure because ARM 2025-09-01-preview omitted properties.type
for the imported REST API. The MCP response explicitly returned mcp. These are
consumer-supplied observations, not new Azure calls from Modules.

| Finding | Severity | Evidence and impact | Resolution |
| --- | --- | --- | --- |
| APIM-REST-MCP-F3 | IMPORTANT | publication[rest] required an explicit http type; a valid REST GET without that property failed the readiness check after resources existed. | Resolved: REST permits absent/http type, verifies HTTPS-only protocols, exact normalized serviceUrl/path and subscriptionRequired=false. MCP still requires explicit mcp. Unexpected explicit types, including null, fail. |

Export the whole properties object to retain protocols/serviceUrl and distinguish
absent type from explicit null. AzAPI 2.14.0 flattenOutput delegates list paths
to utils.ExtractObject, which drops null leaves but retains null members when
their parent object is selected. This version-specific source behavior was
inspected; mocked provider reads alone would not establish it.

Only the publication data-source readback changes. Comparison with the published
source confirms all managed resource/action blocks, input/output contracts,
provider constraints, JWT policies, diagnostics, TLS and tool-reference checks
remain identical. Seventeen added mock regressions cover both REST response
forms and rejection paths. The plan checker requires ten managed no-ops for
each valid form; previous tool lifecycle and two-publication checks remain.
Final executed counts and CI results are recorded in the delivery PR.

No consumer state, Azure deployment, policy execution or delegated end-to-end
request was inspected or run. The consumer must update its pin and confirm a
complete no-change plan against its existing state, then continue runtime
acceptance. No import, replacement or state migration is introduced.

Sources: [API GET 2025-09-01-preview](https://learn.microsoft.com/rest/api/apimanagement/api/get?view=rest-apimanagement-2025-09-01-preview),
[AzAPI output selection](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/services/resource.go),
[AzAPI object extraction](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/utils/json.go).
