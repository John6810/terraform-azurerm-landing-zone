# FinOpsHub

Deploys the Microsoft FinOps Toolkit Hub infrastructure: ADLS Gen2 storage account with msexports/ingestion/config containers, Azure Data Explorer cluster, Data Factory with ETL pipeline, Event Grid for blob notifications, and RBAC assignments. The caller provides the resource group — compose with `../ResourceGroup` at root.

## Upgrading FinOpsHub to AzureRM 5

This revision requires AzureRM 5.x. Deployments staying on AzureRM 4.x must
keep their previous FinOpsHub revision. Terraform selects one AzureRM version
for the entire root, including sibling modules.

For an older hub whose blob state lacks the container ARM ID, first use the
previous module revision with AzureRM 4.81.0. In the deployment root, review
and apply a refresh-only plan to record that ID. Without it, an unrefreshed
5.x plan can propose replacing `settings.json`.

Then upgrade the module and root provider constraint together, update the root
lockfile and review a plan with normal refresh enabled. Check these objects:

- `azurerm_storage_blob.settings` should still be `settings.json` in the same
  `config` container. AzureRM 5 identifies the container by its ARM resource ID.
- `azurerm_eventgrid_event_subscription.ingestion_to_eventhub[0]` and, when
  enabled, `azurerm_eventgrid_event_subscription.manifests[0]` should retain
  their names, storage-account scope, Event Hub destination, filters and delivery
  identity. With identity-based delivery, verify the Data Sender grant on that hub.
  AzureRM 5 reads the destination into `eventhub_id` during refresh. A plan
  with `-refresh=false` can show an in-place update to the existing destination.

These objects keep their Terraform addresses. Investigate any proposed deletion,
replacement or destination change before applying the plan.

AzureRM 5 defaults `resource_provider_registrations` to `none`. Verify that
the target subscription has the resource providers used by the chosen hub
profile registered, including Microsoft.EventHub and Microsoft.Kusto when ADX
is enabled. The deployment runner needs network access and Microsoft Entra
data-plane permissions for the blob because the storage account disables
shared keys. Configure the root AzureRM provider for Entra storage access
(`storage_use_azuread = true`).

Callers reading the sensitive `resource` output receive the AzureRM 5 storage
account object, which omits `queue_properties` and `static_website`. Callers
needing the storage account ID or name can use `storage_account_id` and
`storage_account_name`.
[AzureRM 5 upgrade guide](https://registry.terraform.io/providers/hashicorp/azurerm/5.16.0/docs/guides/5.0-upgrade-guide)

## Breaking changes (v0.2.49)

### F-1 — Inline ResourceGroup removed

The module no longer creates the resource group internally. You must create it at the caller root and pass the name via the new required input `resource_group_name`.

**Migration recipe**

1. Move RG creation to caller root using `../ResourceGroup`.
2. Run the state move before the next apply:
   ```
   terraform state mv module.finops_hub.azurerm_resource_group.this \
     module.resource_group.azurerm_resource_group.this["finops"]
   ```
3. Add the new required input to your module call:
   ```hcl
   resource_group_name = module.resource_group.names["finops"]
   ```
4. Remove any downstream references to the old outputs `resource_group_name` and `resource_group_id` (no longer emitted by this module).

If the state mv is skipped, the `removed { lifecycle.destroy = false }` tombstone block in `main.tf` prevents Terraform from trying to destroy the Azure RG.

Canonical RG-drop precedents: Grafana v0.2.46, NetworkStack v0.2.8, PaloCluster v0.2.25, PrivateDnsZones v0.2.9.

## Usage

### Standalone

The following example assumes a root at `examples/finops/` in a checkout of this revision.

```hcl
module "finops_hub" {
  source = "../../modules/FinOpsHub"

  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "gwc"
  location             = "germanywestcentral"
  resource_group_name  = module.resource_group.names["finops"]

  storage_replication_type   = "LRS"
  export_retention_days      = 30
  ingestion_retention_months = 13

  enable_data_explorer = true
  adx_sku_name         = "Dev(No SLA)_Standard_D11_v2"
  adx_sku_capacity     = 1

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/FinOpsHub"
}

inputs = {
  subscription_acronym = include.sub.locals.subscription_acronym
  environment          = include.root.inputs.environment
  region_code          = include.root.inputs.region_code
  location             = include.root.inputs.location
  resource_group_name  = dependency.resource_group.outputs.names["finops"]
  tags                 = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| resource_group_name | Name of the resource group (caller-provided) | `string` | -- | Yes |
| subscription_acronym | Subscription acronym (e.g. mgm, con) | `string` | `null` | No* |
| environment | Environment (e.g. prod, nprd) | `string` | `null` | No* |
| region_code | Region code (e.g. gwc, weu) | `string` | `null` | No* |
| workload | Workload identifier | `string` | `"finops"` | No |
| name | Explicit name override (escape hatch) | `string` | `null` | No* |
| location | Azure region | `string` | -- | Yes |
| tags | Tags to apply to all resources | `map(string)` | `{}` | No |
| storage_replication_type | Replication type for the storage account (LRS, ZRS) | `string` | `"LRS"` | No |
| export_retention_days | Days to retain raw exports in msexports container (0 = delete after processing) | `number` | `0` | No |
| ingestion_retention_months | Months to retain ingested data in ingestion container | `number` | `13` | No |
| enable_data_explorer | Deploy Azure Data Explorer cluster and databases | `bool` | `true` | No |
| adx_sku_name | ADX cluster SKU name | `string` | `"Dev(No SLA)_Standard_D11_v2"` | No |
| adx_sku_capacity | ADX cluster node count (1 for dev, 2+ for prod) | `number` | `1` | No |
| adx_hot_cache_days | Days for ADX hot cache | `number` | `31` | No |
| adx_soft_delete_days | Days for ADX soft delete retention | `number` | `365` | No |
| adx_zones | Availability zones for ADX cluster (null = env-driven default) | `list(string)` | `null` | No |
| cost_management_exports_principal_id | Principal ID of the Azure Cost Management Exports Service Principal (null = no role assignment) | `string` | `null` | No |
| enable_public_access | Enable public network access on storage and ADF | `bool` | `false` | No |

\* Either `var.name` OR all four naming components (`subscription_acronym`, `environment`, `region_code`, `workload`) must be provided. See XOR validator on `var.name`.

## Outputs

| Name | Description |
|------|-------------|
| resource | The FinOps Hub storage account object (primary resource) |
| storage_account_id | The ID of the FinOps Hub storage account |
| storage_account_name | The name of the FinOps Hub storage account |
| adx_cluster_id | The ID of the ADX cluster |
| adx_cluster_uri | The URI of the ADX cluster |
| adx_cluster_name | The name of the ADX cluster |
| data_factory_id | The ID of the Data Factory |
| data_factory_name | The name of the Data Factory |
| data_factory_principal_id | The principal ID of the Data Factory managed identity |
| eventhub_namespace_id | The ID of the Event Hub Namespace |
| adx_ingestion_uri | The data ingestion URI of the ADX cluster |

## Known Limitations / Deferrals

- **ADF Managed Virtual Network** remains disabled by default; explicit inputs below enable a private runtime and managed endpoints. Endpoint approval and private runner connectivity remain deployment prerequisites.
- **Palo Alto Networks integration** is NOT included in this module — must be wired externally if required.

## Explicit Management integration contracts

All additions are opt-in. Legacy KQL files and the original pipeline file are
retained unchanged for consumers still generating overrides. New resource
labels avoid collisions with existing Platform-generated declarations.

| Inputs | Default | Contract |
|---|---|---|
| `storage_public_network_access_enabled`, `adx_public_network_access_enabled`, `adf_public_network_access_enabled` | null | Inherit `enable_public_access` independently |
| `storage_network_rules` | null | Explicit firewall and trusted-service bypass |
| `blob_delete_retention_days`, `container_delete_retention_days` | null | Optional soft-delete policies, independent of cleanup/ADX retention |
| `adf_managed_virtual_network_enabled` | false | ADF Managed VNet |
| `adf_private_runtime_name` | null | Create a named private Azure IR; requires Managed VNet |
| `adf_existing_integration_runtime_name` | null | Use an existing IR instead of creating one |
| `adf_managed_private_endpoints` | `{}` | Explicit `{name, target}` entries; targets adx/storage_blob/storage_dfs |
| `eventgrid_delivery_identity_enabled` | false | System topic identity plus Data Sender grant, before subscription changes |
| `eventgrid_delivery_role_description` | `Event Grid sends ingestion notifications using its managed identity.` | Optional non-nullable string; supply the exact existing description when adopting a Data Sender grant |
| `eventhub_local_authentication_enabled`, `eventhub_public_network_access_enabled` | null | Preserve provider defaults unless explicitly configured |
| `eventhub_network_rules` | null | Rules and trusted services; public setting mirrors the namespace |
| `collection_mode` | legacy | Select manifest mode explicitly |
| `manifest_collection` | null | Required billing account/profile and exact cost/price export IDs |
| `manifest_resource_names` | generic names | Preserve deployed extension names during adoption |
| `automatic_triggers_enabled` | true | Allows staged network/approval installation with triggers off |

`manifest_collection` supports one cost/price export pair per hub, FOCUS 1.0r2
cost manifests and 2023-05-01 price sheets (manifest version 2024-04-01). Provide
full `billing_account_id`, `billing_profile_id`, `costs_export_id` and
`prices_export_id`. Prefixes default to `dailyexport/` and `pricesexport/` and
must be non-overlapping. Billing/export provisioning remains caller-owned.

When adopting an existing Event Grid `Azure Event Hubs Data Sender` assignment, preserve its exact
description with `eventgrid_delivery_role_description`. A description change
can replace the assignment. For example, if the existing assignment has this
description, pass it explicitly:

```hcl
eventgrid_delivery_role_description = "FinOps Event Grid sends ingestion notifications using its managed identity."
```

Matching the existing description avoids a description-only replacement. The generic
default remains unchanged, and explicit null uses that default. The address
`module.eventgrid_sender[0].azurerm_role_assignment.this`, role, scope and principal
are unchanged. Recheck the consumer's real plan after supplying the historical
description; the module's mock tests do not establish that the deployed plan has
no other replacement causes.

Manifest mode validates all partitions, preserves native export/run/copy/part
lineage, waits for the exact price export for the month and queries ADX status
before ADF success. Historical data and deployed Platform* table/function names
remain available; only complete new exports supersede history. `Costs()`,
`Prices()` and `Savings()` retain their dashboard-facing contract. Ambiguous
or missing price references do not produce claimed savings. Equivalent duplicate
prices are collapsed; divergent prices are treated as ambiguous.

Canonical schemas/mappings/transforms live in `kql/manifest`. No regex-based
source surgery occurs at Terraform runtime. The historical ingestion script
uses stable CRLF in manifest mode to match existing Management bytes; new
manifest/hub scripts normalize to LF. Fingerprints still change for real content
changes. Never edit the baseline hashes just to silence a failed regression.

Outputs include `adf_private_endpoint_approval_requests`,
`adf_integration_runtime_name`, `eventgrid_delivery_principal_id` and
`collection_contract`. Pass the approval requests to PrivateEndpointApprovals.
Approvals and the runner's private DNS/network access are prerequisites before
activating ingestion. Public access off does not remove trusted-service
exceptions needed by Cost Management, Event Grid and ADX.

Tests use Terraform mock providers and canonical asset regression checks. The
KQL fixtures can also be executed against a local Kusto test engine; static
checks are not proof of Azure service behavior or real billing totals.
See [Management adoption](../../docs/management-module-adoption.md) for names,
state moves, expected settings and deployment sequencing.

[Storage exceptions](https://learn.microsoft.com/azure/storage/common/storage-network-security-limitations)
and [Event Grid identity delivery](https://learn.microsoft.com/azure/event-grid/deliver-events-using-managed-identity).

## Network security scan coverage

Source-only Checkov rules `CKV_AZURE_35` and `CKV_AZURE_36` cannot establish the
values inside the optional dynamic `network_rules` block. The source baseline
exception is limited to these two checks on `/FinOpsHub/main.tf` resource
`azurerm_storage_account.this`; it does not skip those rules repository-wide.
Legacy mode still omits the block and disables public access by default.
Caller-selected `Allow`/`None` configurations remain possible, so this exception
does not assert that every supported input combination is a secure profile.

The security pipeline also runs `scripts/check-finops-network.py`. It evaluates
four plan-only Terraform mock profiles and projects the actual Storage
`resource_changes[].change.after` values into Checkov's Terraform plan format.
No desired network values are substituted in the exported plans. The script
uses an empty Checkov configuration, without the source baseline, and requires:

* Management: public access false, default action Deny, AzureServices bypass;
  both checks pass.
* Allow-action control: `CKV_AZURE_35` fails.
* Missing-trusted-services control: `CKV_AZURE_36` fails.
* Legacy compatibility: the omitted firewall block and public-access default
  remain unchanged; this profile is not presented as passing both network rules.

Missing checks, skipped checks, parsing errors or unexpected failures fail the
script. The fixtures live in `tests/network_security.tftest.hcl`. This validates
the module's evaluated contract, not a deployed account or a live Platform plan.
