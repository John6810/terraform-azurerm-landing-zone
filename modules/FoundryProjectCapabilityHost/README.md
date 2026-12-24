# FoundryProjectCapabilityHost

Creates one **Basic Agents capability host** under an existing Microsoft Foundry
project. The only managed address is `azapi_resource.this`, with the exact body:

```json
{"properties":{"capabilityHostKind":"Agents"}}
```

Basic retains Microsoft-managed data services: no customer-owned storage, thread
store, vector store or connection arrays are supplied. The account, project,
account-level capability host, account-level subnet, identities, RBAC, private
DNS/networking, model deployments, agents and tool connections remain outside
this module. It makes no data-plane calls. Existing `CognitiveAccount` project
outputs can provide the parent ID without changing that module or its state.

An explicit child name is required, so a Naming/ResourceGroup/AVM composition
would add ownership and inputs unrelated to this resource. This leaf uses AzAPI
to pin the requested ARM contract; it does not provision a second Foundry account.

## Inputs and output

| Name | Type | Default | Contract |
| --- | --- | --- | --- |
| `project_id` | `string` | required, non-null | Existing ARM ID ending in `Microsoft.CognitiveServices/accounts/<account>/projects/<project>`; no trailing slash, whitespace, query or fragment |
| `name` | `string` | required, non-null | 4-200 letters/digits/underscores/hyphens, first character alphanumeric; preserve the exact existing name when importing |
| Output `id` | `string` | provider result | ARM ID of this project child; not evidence of working agent-to-tool connectivity |

The 4-200 length is this module's requested contract. The published ARM schema
has a broader 1-255 pattern; the module deliberately does not expose that range.
Unknown parent IDs are accepted until Terraform can evaluate their validation.
No naming defaults, region, tags, subnet or data-service settings are introduced.

## Versioned schema and evidence

| Dependency | Contract | Local test version |
| --- | --- | --- |
| Terraform | `>= 1.12.0` | `1.12.2`, matching CI |
| AzAPI | `~> 2.14` | `2.14.0` |
| ARM resource | `Microsoft.CognitiveServices/accounts/projects/capabilityHosts@2026-09-01` | Exact requested version, never silently downgraded |

AzAPI 2.14.0 embeds this API version, but its `ProjectCapabilityHostProperties`
omits `capabilityHostKind`. The [published exact-version ARM reference](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2026-09-01/accounts/projects/capabilityhosts)
has the same omission. Strict local validation therefore rejects that field;
`schema_validation_enabled = false` is confined to this single resource. Tests
assert the exact body and reproduce the native schema mismatch, with an empty
properties object as a positive schema control (not a deployment alternative).

Microsoft's [private Basic project example](https://github.com/microsoft-foundry/foundry-samples/tree/main/infrastructure/infrastructure-setup-bicep/11-private-network-basic-vnet)
uses `capabilityHostKind = 'Agents'` on **2025-04-01-preview**. It establishes the
Basic pattern, not a successful PUT with this module's 2026-09-01 version. A
consumer ARM What-If reporting one creation also does not prove service creation
or runtime behavior. The target consumer must verify the actual PUT, final
`provisioningState = Succeeded`, import behavior and a second unchanged plan.
No Azure readiness or deployment is claimed by the offline tests.

## Before creation: establish ownership

Microsoft documents **one active capability host per account and one per
project**. An account-level host is a prerequisite and remains caller-owned.
Read the project collection immediately before the first plan and again before
the authorized apply; handle all response pages and stop on read/authorization
errors. An error is not an empty collection. Coordinate concurrent provisioning:
the module does not list the collection or automatically adopt/delete a host.

| Observed project collection | Consumer action |
| --- | --- |
| Empty, account prerequisite confirmed | Plan this module; expect only one child creation |
| A service-created host exists and should remain Microsoft-managed | Do not instantiate this module for that project; keep the host outside Terraform ownership |
| An existing compatible Basic host is explicitly selected for Terraform ownership | Use its exact name and ID; import, then review the complete adoption plan |
| Existing host has different settings, ownership is unclear, or inspection fails | Stop adoption and resolve the discrepancy; do not create a second name or force replacement |

Same-name/same-configuration creation is documented as idempotent by Microsoft.
A second name can return HTTP 409. Configuration updates are not supported:
changing settings requires service-level deletion and recreation, which can make
agent data inaccessible. This module intentionally offers no configuration switch
and no `create_before_destroy` or broad `ignore_changes` to bypass that behavior.

`prevent_destroy = true` blocks destruction/replacement while this resource
declaration is present. It is **not an Azure lock**, does not stop portal/API
deletion, and does not protect a resource after its declaration/module is removed
from configuration. Do not remove the module, taint, replace or delete a host as
an MCP troubleshooting shortcut. Any retirement or ownership transfer needs a
separate consumer-approved procedure and data-impact review.

The deployment identity needs ARM read on the account/project and capability host
collections, project capability-host write, and applicable asynchronous-operation
read access. Microsoft describes Contributor on the account as one sufficient
setup; use the consumer's approved least-privilege scope. Delete access is only
relevant to separately authorized retirement. This module grants no permissions
and does not require or supply a user's data-plane token or OAuth consent.

## Minimal example and explicit import

Run in the consumer's root, which configures AzAPI authentication and its backend:

```hcl
module "agents_host" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/FoundryProjectCapabilityHost?ref=<FULL_PUBLISHED_SHA>"

  project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example"
  name       = "example-agents"
}
```

See the [Terragrunt example](examples/basic/terragrunt.hcl). Do not apply either
example without the inventory/ownership checks above.

For an explicitly approved adoption, add an import block to that consumer root:

```hcl
import {
  to = module.agents_host.azapi_resource.this
  id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example/capabilityHosts/example-agents?api-version=2026-09-01"
}
```

When Terragrunt uses this module directly as its root, the import address is
`azapi_resource.this` instead. The AzAPI import identifier includes the pinned
`?api-version=2026-09-01`; output `id` is the normal ARM ID without that query.
Import requires a provider GET and is performed only in the consumer. It does
not itself authorize changing the host. Require an adoption plan with no delete
or replacement; investigate any configuration update before applying because
the service does not support it. Do not assume an existing Standard/BYO-data host
is compatible with this Basic-only contract.

**AzAPI 2.14.0 import limitation:** its `ImportState` path uses `flattenBody` and
the embedded schema's `GetWriteOnly` filter. Because that schema omits
`capabilityHostKind`, the imported body can lose this field even if ARM returns
it. `schema_validation_enabled = false` does not disable this import filter.
The first adoption plan can therefore propose setting `Agents` again and sending
a PUT; a no-op import is **not guaranteed**. Compare the actual ARM configuration
and the full planned request before authorizing any such write. Same-name/same-
configuration idempotence is documented by the service but must be verified for
this exact version and host. Do not edit state, suppress drift or recreate the
host to conceal this difference. Leave it Microsoft-managed if explicit adoption
is not needed.

## Read-only verification commands

These PowerShell commands are examples for an authorized consumer session; they
are **not executed by the module or its tests**. Replace the synthetic IDs/names
and verify the expected tenant/subscription. They request only nonsecret ARM
metadata, never user tokens, application data or connection secrets.

```powershell
$subscriptionId = '00000000-0000-0000-0000-000000000001'
$accountId = "/subscriptions/$subscriptionId/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example"
$projectId = "$accountId/projects/example"
$hostName = 'example-agents'
$apiVersion = '2026-09-01'

az account show --subscription $subscriptionId --query '{subscription:id,tenant:tenantId}' --output json

# Prerequisite account host and the existing project.
az rest --method get --url "https://management.azure.com$accountId/capabilityHosts?api-version=$apiVersion" --query '{hosts:value[].{id:id,name:name,state:properties.provisioningState},nextLink:nextLink}'
az rest --method get --url "https://management.azure.com${projectId}?api-version=$apiVersion" --query '{id:id,name:name,state:properties.provisioningState}'

# Inventory before creation/adoption; repeat immediately before authorized apply.
az rest --method get --url "https://management.azure.com$projectId/capabilityHosts?api-version=$apiVersion" --query '{hosts:value[].{id:id,name:name,kind:properties.capabilityHostKind,state:properties.provisioningState},nextLink:nextLink}'

# After authorized creation: inspect until Succeeded; retain/report a failed state.
az rest --method get --url "https://management.azure.com$projectId/capabilityHosts/${hostName}?api-version=$apiVersion" --query '{id:id,name:name,kind:properties.capabilityHostKind,state:properties.provisioningState}'
```

If a collection returns `nextLink`, GET the full ARM URL it supplies (verify the
management.azure.com host) and inspect each page before concluding it is empty.
Do not append nextLink as another query parameter. Record errors and stop rather
than interpreting them as an absent host. No CLI create/update/delete is needed.

## Consumer acceptance

The proposed capability host tests a configuration difference; it is not an
established diagnosis or a guaranteed fix for MCP `tool_user_error`. Before any
change, record access through the working direct agent version, the Toolbox and
the approved read-only pilot query. Preserve that direct route as the fallback.

Re-read the collection, verify the complete Terragrunt plan contains exactly one
project capability-host creation and no other changes, then follow the consumer's
approval/apply workflow. Wait for ARM `Succeeded`. With the **same pilot user**,
repeat the direct read and candidate discovery/call, respecting OAuth consent and
tool approvals. Compare the four expected tools and the filtered Dataverse count
on current data; an earlier count is not a fixed expected value. Confirm candidate
requests actually reach the private APIM gateway logs before promoting anything.
Inspect a second complete plan for no changes. On failure, preserve evidence and
use the direct route; do not delete/recreate the host as an automatic rollback.

## Offline validation

All AzAPI operations in `tests/basic.tftest.hcl` are mocked. Tests cover the exact
Basic body/ID, parent validation, name bounds/characters, unknown IDs, one-child
creation and unchanged plans. The test-only `forget` fixture discards only the
mocked object before teardown; it is not a consumer state-migration instruction.

```text
terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate
terraform test -json -verbose > <outside-source-test-log.jsonl>
python tests/check_contract.py <outside-source-test-log.jsonl> --work-dir <new-external-cache-directory>
```

Pass `--terraform <path>` to select the CI executable. The checker verifies actual
synthetic plan actions, runs three native **validate-only** schema probes, and
expects failures in isolated provider-mocked tests for required null inputs and
an explicit replacement blocked by `prevent_destroy`. It reads no real state and
performs no unmocked plan/apply, ARM import or deployment. Scratch evidence is
retained. The ordinary CI runs the passing Terraform suite; the checker adds
separate local evidence. Live singleton behavior, import, service acceptance and
agent/Toolbox/APIM routing remain consumer tests.

## References and changelog

- [Microsoft capability hosts and constraints](https://learn.microsoft.com/azure/foundry/agents/concepts/capability-hosts)
- [Exact-version ARM schema](https://learn.microsoft.com/azure/templates/microsoft.cognitiveservices/2026-09-01/accounts/projects/capabilityhosts)
- [Basic private-network sample child](https://github.com/microsoft-foundry/foundry-samples/blob/main/infrastructure/infrastructure-setup-bicep/11-private-network-basic-vnet/modules-network-secured/add-project-capability-host.bicep)
- [AzAPI 2.14.0 schema source](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/azure/generated/cognitiveservices/microsoft.cognitiveservices/2026-09-01/types.json)
- [AzAPI resource import](https://registry.terraform.io/providers/Azure/azapi/2.14.0/docs/resources/resource#import)
- [AzAPI 2.14.0 import implementation](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/services/azapi_resource.go) and [body filtering](https://github.com/Azure/terraform-provider-azapi/blob/v2.14.0/internal/services/resource.go)
- [Cognitive Services ARM permission actions](https://learn.microsoft.com/azure/role-based-access-control/permissions/ai-machine-learning)

Next global release: add this opt-in project-scoped Basic Agents host, exact ARM
version, two required inputs, child ID output, destruction protection, mocked
tests, schema evidence, minimal example and explicit ownership/import guidance.
Existing module interfaces and resources are unchanged.
