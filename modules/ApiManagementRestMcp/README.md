# ApiManagementRestMcp

Publishes an explicit selection of imported REST operations as **native APIM MCP
tools** on an existing gateway. It creates a supporting REST API, a native MCP
API, one tool child per selected operation, a strict HTTPS REST backend, two API
policies and two Azure Monitor diagnostics. It does not create or update the
APIM service, networking, identities, roles, Foundry connections or other
publications. `ApiManagementMcpPassthrough` remains the separate module for an
already implemented external MCP server.

```text
Client /modules/mcp -> MCP API: delegated JWT -> selected ARM tool
                                             -> REST API: delegated JWT -> HTTPS backend
Client /modules-rest/api/modules/{name} ------> REST API: delegated JWT -> HTTPS backend
```

The second hop must retain the same user Bearer. Both APIs fail closed when it
is absent or invalid. Offline tests verify policy intent and resource contracts;
**native MCP-to-REST header forwarding and real tool execution must be accepted
on the consumer's gateway before promotion**. This module is not evidence that
a particular APIM SKU/region/build has passed that runtime acceptance.

## Inputs and outputs

| Input | Type/default | Contract |
| --- | --- | --- |
| `api_management_id` | required `string` | Existing service ARM ID, without a trailing slash |
| `name` | required `string` | Stable MCP API name, 1-75 letters/digits/underscores/hyphens, first character alphanumeric; REST API and backend use `<name>-rest` |
| `path_prefix` | required `string` | Client prefix, e.g. `modules`; surrounding slashes normalized; no final `mcp`, query or dot segments; supporting REST path is `<prefix>-rest` |
| `backend_url` | required `string` | Literal HTTPS base URL with optional base path, no credentials/query/fragment; REST operation paths are appended; overrides imported root `servers` |
| `openapi_document` | required `string` | Inline OpenAPI JSON 3.0.0-3.0.3 or 3.1.0 import compatibility; maximum 4 MiB; internal references only |
| `tools` | required `map(object({ operation_id = string, description = string }))` | Stable keys are MCP tool names, 1-64 letters/digits/underscores/hyphens, no leading/trailing hyphen, unique ignoring case; selects existing canonical operation IDs; descriptions 1-1000 characters; `{}` means no tools |
| `access_policy` | required object below | Same delegated authorization on MCP and direct REST calls |
| `backend_origin_header` | `string`, `null` | Optional literal HTTPS Origin, on REST requests only; never changes Host or Bearer |
| `require_private_gateway` | non-null `bool`, `true` | ARM must report `publicNetworkAccess=Disabled` and an Approved PE before creating children; `false` explicitly permits other gateway profiles |

```hcl
access_policy = {
  tenant_id          = string
  audiences          = set(string)
  required_scopes    = set(string)
  allowed_roles      = set(string)
  token_version      = optional(string, "2.0")
  allowed_client_ids = optional(set(string), [])
}
```

Tenant, audiences, scopes and roles are mandatory. Every required scope must
match a **whole element** of the space-separated `scp` claim, and at least one
allowed role must match the `roles` array. An application-only token without
`scp` is refused. Optional client IDs restrict `azp` for v2 or `appid` for v1;
empty means no additional client restriction, not anonymous access. Profile
v2 pairs the tenant's `/v2.0` issuer with `ver=2.0`; v1 pairs
`https://sts.windows.net/<tenant>/` with `ver=1.0`. Values are nonsecret literals,
XML escaped; policy expressions and named-value substitutions are rejected.

| Output | Meaning |
| --- | --- |
| `mcp_api_id` | ARM ID of native MCP API |
| `rest_api_id` | ARM ID of supporting REST API |
| `tool_ids` | Map of tool ARM IDs keyed by the explicit allowlist |
| `mcp_path` | `/<prefix>/mcp` |
| `mcp_url` | ARM gateway URL plus `mcp_path` |

Outputs depend on independent ARM reads of both subscription-free API paths,
the REST HTTPS protocol and service URL, API types as described below, backend
URL/TLS checks and exact tool collection/references. These checks
do not test DNS, network reachability, JWT execution or the returned catalogue.
IDs may be unknown in the caller's first plan; collection keys remain plan-known.

## Ownership, OpenAPI and lifecycle

Reserve both API names/paths and the dedicated backend name on the shared
service. Do not instantiate two modules with colliding derived names or paths.
Explicit publication names make a Naming/resource-group/AVM composition
unnecessary; all managed resources are service children. Existing catalogue
modules can provide the service and private connectivity separately.

The REST import owns **all** operations in the document, even those not exposed
as MCP tools. They remain directly callable under the same authorization policy.
Use a deliberately limited OpenAPI contract if direct REST access must be
limited further. FastAPI still validates the original token and enforces the
user's permissions for each preview destination; an APIM role alone is not a
destination grant.

Every operation needs a distinct lowercase kebab-case `operationId`, at most 76
characters, e.g. `get-module`. APIM normalizes other names and can rename/deduplicate
them; this module rejects those unstable forms. Tool references use the full
REST operation ARM ID as in Microsoft's example; readback also recognizes the
documented relative `/apis/<api>/operations/<operation>` form. Required query
parameters stay query parameters (`translateRequiredQueryParameters = "query"`).
OpenAPI security definitions do not enforce JWT validation: the managed policies
do. OpenAPI 3.1 is accepted by APIM's importer with feature limitations; prefer
3.0.3. Supply a service-compatible complete contract. No external `$ref`, TRACE,
credential header/query tool parameters, secrets or tokens in examples/defaults.
Path/operation parameters must be inline so this check can inspect their names;
internal schema `$ref` remains supported. Payload schemas and descriptions are
caller-owned and must not request or expose credentials.

The native MCP API has `type=mcp`, with no passthrough `mcpProperties`, `backendId`
or `serviceUrl`. Each selected tool is a distinct `apis/tools` child. The REST
API is written with `type=http`, imports OpenAPI and uses the named HTTPS backend in its
inbound policy. Adding/removing a tool changes only its child while the APIs,
backend and other publications retain their addresses. To remove a REST
operation, **first remove its tool and apply that reviewed change; then remove
the operation from OpenAPI in a second change**. Otherwise import may delete an
operation before APIM releases the referring tool. Renaming API/tool keys is a
replacement; preserve stable keys. No service replacement is managed here.

New APIs initially require a subscription. Only after both policies and safe
diagnostics succeed do narrow `subscriptionRequired=false` PATCHes release REST,
then MCP after its tools exist. This is staged creation, not a transaction:
callers with an existing privileged all-APIs subscription might reach a partially
created API; do not onboard clients until checks finish. Resume failed creation
using the same state and names. Existing publication updates are also not atomic;
coordinate contract/auth changes with the consumer. The action resources are
PATCH trackers, not API owners; their replacement does not delete an API.

Only `subscriptionRequired` is ignored by the API resources because the release
trackers own it. Independent reads fail on drift rather than silently promoting
an API that still requires a key. Policy GETs request `rawxml`; matching comment/
inter-element whitespace changes reuse ARM's rendering, while actual claims and
expressions stay managed. OpenAPI import fields are write-only: an unchanged
plan is not a complete detector of out-of-band operation edits. Keep import
ownership exclusive and compare the selected operations in the real recipe.

### Imported REST API readback

With ARM `2025-09-01-preview`, an imported HTTP API GET can omit
`properties.type` (consumer observation, 2026-12-10). Only the REST readback
accepts this omission or an explicit `http`. Both forms must still return exactly
`protocols = ["https"]`, the configured REST path, `serviceUrl` equal to the
normalized `backend_url` (without its optional trailing slash), and
`subscriptionRequired = false`. Explicit incompatible types, including `null`,
are rejected. The MCP readback still requires explicit `type = "mcp"`; the TLS
backend and tool-to-operation checks remain mandatory.

The readback exports the `properties` object, including `protocols` and
`serviceUrl`. AzAPI 2.14.0 filters null leaves from individually selected paths;
exporting their parent preserves the distinction between an absent `type` key
and an explicit `type = null`. This is based on the versioned provider's
[export implementation](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/services/resource.go)
and [object extraction](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/utils/json.go).

This correction changes a data-source readback and its postcondition only. It
preserves managed resource addresses, names, bodies, actions, JWT policies,
diagnostics, inputs and outputs. For a publication already applied with all ten
managed objects in state, update the module SHA and run a **complete consumer
plan against that existing state**. Expect no managed-resource changes; no
import, state edit, replacement or repeated deployment is needed to repair this
readback. Mock plans test both ARM response forms with ten managed no-ops; they
do not replace that real plan or delegated end-to-end acceptance.

## Policies, tokens and telemetry

Both policies use supported `validate-jwt` attributes: `header-name=Authorization`,
`require-scheme=Bearer`, `require-signed-tokens=true`,
`require-expiration-time=true`, tenant OpenID metadata, exact issuer/audience and
required claims. `openid-config validate-connectivity=false` only skips the
deployment-time metadata probe; APIM must still reach Microsoft Entra metadata
and signing keys at runtime. Missing/invalid claims produce a generic 401.

An **inbound** `set-header` retains the original Authorization request header
after validation on each API. There is no fabricated `forward-token` ARM field,
OBO exchange, managed-identity token replacement, subscription key or
Authorization argument in the tool schema. Backend forwarding disables response
buffering and redirects; Host and MCP headers are not rewritten. Responses and
errors delete Authorization, Proxy-Authorization and subscription-key headers.

Microsoft's MCP security page describes token forwarding but includes an
ambiguous recommendation to set Authorization in *outbound*. The set-header
reference defines outbound as the response direction, so that recommendation
is **not copied here**: reflecting a user token to the client would be unsafe.
Native internal MCP-to-REST header propagation is a service behavior, not proven
by rendering `set-header`. Test it on the selected gateway version. If REST
rejects a missing Bearer, stop promotion and resolve the supported native routing
contract; do not bypass REST validation or expose a token as an MCP argument.

Both API diagnostics use the existing built-in Azure Monitor logger. All four
frontend/backend request/response bodies are zero bytes, captured header lists
are empty, five credential headers use `Mask`, and credential query values use
`Hide`. Error verbosity and no client IP are configured. The policies contain no
trace/body logging or inherited `<base>`. Consumer-owned service/global policies,
other loggers, GatewayMCPLogs payload settings and FastAPI telemetry must also
exclude tokens, authorization bodies and sensitive arguments. MCP global policies
can run before API policies; omitting `<base>` does not disable them. The module
does not configure diagnostic export destinations or rewrite global governance.

## Versions and verification

Terraform `>= 1.12.0` (tested **1.12.2**) and AzAPI `~> 2.14` (tested **2.14.0**).
All publication children pin **2025-09-01-preview**; the existing-service GET uses
2024-05-01. This is a preview ARM capability, with regional/SKU availability and
runtime acceptance left to the existing service owner. AzAPI schema validation
remains enabled on every resource. No existing module/provider constraint changes.

From this module directory:

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate
terraform test -json -verbose > /path/to/synthetic-tests.jsonl
python tests/check_contract.py /path/to/synthetic-tests.jsonl
python tests/check_local_schema.py /path/to/synthetic-tests.jsonl --work-dir /path/to/new-schema-cache
tflint --config=../../.tflint.hcl --format=compact
```

Every infrastructure provider in tests is mocked, including apply and teardown.
The extra checker inspects actual mock plan actions and parsed policy XML; its
synthetic claims model is **not** cryptographic JWT verification or an APIM
execution engine. The schema probe only runs backend-disabled init and validate
with literal synthetic bodies. No Azure plan/apply or data-plane call is run.

## Consumer pilot and promotion

Start with [the Terragrunt example](examples/pilot/terragrunt.hcl) and replace its
synthetic contract/IDs/roles with consumer-owned values, pinning the delivered
full main SHA. The example imports three REST operations but publishes only
`get_module`; the two additional tools are commented out. Supply the attested
client application ID, the portal audience, required delegated scope and actual
allowed roles. Tokens are never Terraform inputs.

1. Verify the private service, approved PE, client/backend DNS and routing, TLS,
   Entra metadata reachability, logger prerequisites and service/global policies.
   Review the publication-only plan: one backend, two APIs, two policies, two
   diagnostics, one tool and two PATCH trackers; no gateway/network/RBAC changes.
2. Apply only from the authorized consumer workflow. Read ARM for API types/paths,
   policies, diagnostics, strict backend TLS, selected tool references and
   subscription-free status. Expect a second full plan with no differences.
3. From the private client, anonymously call both MCP and the direct REST operation:
   both must refuse access. Test missing/partial scope, missing/wrong role, wrong
   audience, tenant, issuer, profile and optional client application with genuine
   signed tokens; expired/unsigned tokens must also be rejected.
4. With the same authorized user, compare direct backend, supporting REST and MCP.
   `tools/list` must contain **only `get_module`**. Call it for
   `StorageAccountStack`; compare name, inputs, outputs, dependencies and catalogue
   revision against the backend. Confirm the same delegated subject/client/tenant
   at FastAPI via sanitized claim observations/correlation IDs, **never raw tokens**.
   Confirm a request actually traverses both API policies and reaches the backend.
5. Add `search_modules` and `preview_terragrunt` only after backend acceptance.
   Test a permitted preview destination and a reader without destination rights
   (backend refusal), ensuring no deployment or write occurs. Verify the full
   plan leaves the gateway, existing tools and other publications unchanged.
6. Promote the candidate connection only after these checks. Keep the existing
   working route as a rollback option until native delegated forwarding is proven.

Actual PUT, private runtime discovery, delegated forwarding, catalogue content,
destination authorization, Azure idempotence and promotion remain consumer tests.
ARM/model validation alone does not establish any of those outcomes.

## References

- [Expose REST APIs as MCP](https://learn.microsoft.com/azure/api-management/export-rest-mcp-server)
- [MCP ARM examples](https://learn.microsoft.com/azure/api-management/manage-mcp-servers-rest-api)
- [Versioned tools schema](https://learn.microsoft.com/azure/templates/microsoft.apimanagement/2025-09-01-preview/service/apis/tools)
- [API GET response contract](https://learn.microsoft.com/rest/api/apimanagement/api/get?view=rest-apimanagement-2025-09-01-preview)
- [OpenAPI import restrictions and operation matching](https://learn.microsoft.com/azure/api-management/api-management-api-import-restrictions)
- [MCP token forwarding](https://learn.microsoft.com/azure/api-management/secure-mcp-servers#forward-tokens-to-backend)
- [set-header direction](https://learn.microsoft.com/azure/api-management/set-header-policy)
- [validate-jwt](https://learn.microsoft.com/azure/api-management/validate-jwt-policy)
