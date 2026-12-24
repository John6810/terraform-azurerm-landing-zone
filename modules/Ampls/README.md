# Ampls

Creates an Azure Monitor Private Link Scope (AMPLS), links scoped services (Log Analytics Workspace, Automation Account), and deploys a Private Endpoint with DNS zone group for secure Azure Monitor traffic.

## BREAKING CHANGES

### v0.2.68

1. **Output renames** — two outputs have been renamed to match the canonical single-word pattern used across all modules in this repo:

   | Old name | New name |
   |----------|----------|
   | `ampls_id` | `id` |
   | `ampls_resource` | `resource` |

   A new `scoped_service_ids` output has also been added (map of scoped service key → resource ID).

   **Migration recipe for Terragrunt callers** — find and replace in your Terragrunt inputs:

   ```
   dependency.ampls.outputs.ampls_id       →  dependency.ampls.outputs.id
   dependency.ampls.outputs.ampls_resource →  dependency.ampls.outputs.resource
   ```

   No state migration is needed — output renames only affect the variable contract, not the underlying Azure resources.

### v0.2.63

1. **`var.ampls_name` renamed to `var.name`** — callers must rename the variable in their configuration. The AMPLS resource itself is NOT destroyed or recreated (the resource address `azurerm_monitor_private_link_scope.this` is unchanged); only the variable contract changes. If callers were passing a literal name to `ampls_name`, pass the same value to `name`.

2. **Private Endpoint state migration** — the inline `azurerm_private_endpoint.this` resource has been moved to `module.private_endpoint.azurerm_private_endpoint.this["ampls"]`. A `moved {}` block is included in main.tf so Terraform automatically migrates existing state on the next `terraform plan` — **no manual `terraform state mv` is needed**. Callers should run `terraform plan` and verify the plan shows no destroy/recreate for the PE.

3. **Computed naming** — if `var.name` is `null`, the AMPLS name is now computed as `pls-{acr}-{env}-{region}-{workload}`. Callers previously relying on `ampls_name` to pass a computed value should either continue passing an explicit `name`, or switch to the standard naming variables.

## Usage

### Standalone (explicit name)

```hcl
module "ampls" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/Ampls?ref=v0.2.63"

  name                = "pls-mgm-prod-gwc-management"
  resource_group_name = "rg-mgm-prod-gwc-management"
  location            = "germanywestcentral"

  ingestion_access_mode = "PrivateOnly"
  query_access_mode     = "PrivateOnly"

  scoped_services = {
    law = { resource_id = "/subscriptions/.../workspaces/law-mgm-prod-gwc-01" }
    aa  = { resource_id = "/subscriptions/.../automationAccounts/aa-mgm-prod-gwc-01" }
  }

  subnet_id            = "/subscriptions/.../subnets/snet-mgm-prod-gwc-pe"
  private_dns_zone_ids = [
    "/subscriptions/.../privateDnsZones/privatelink.monitor.azure.com",
    "/subscriptions/.../privateDnsZones/privatelink.oms.opinsights.azure.com",
    "/subscriptions/.../privateDnsZones/privatelink.ods.opinsights.azure.com",
    "/subscriptions/.../privateDnsZones/privatelink.agentsvc.azure-automation.net",
    # Required for Automation Account diagnostics / storage endpoint (DCE blobs).
    "/subscriptions/.../privateDnsZones/privatelink.blob.core.windows.net",
  ]

  lock = { kind = "CanNotDelete" }
  tags = { Environment = "Production" }
}
```

### Standalone (computed naming)

```hcl
module "ampls" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/Ampls?ref=v0.2.63"

  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "management"
  resource_group_name  = "rg-mgm-prod-gwc-management"
  location             = "germanywestcentral"

  scoped_services = {
    law = { resource_id = "/subscriptions/.../workspaces/law-mgm-prod-gwc-01" }
  }

  subnet_id            = "/subscriptions/.../subnets/snet-mgm-prod-gwc-pe"
  private_dns_zone_ids = ["/subscriptions/.../privateDnsZones/privatelink.monitor.azure.com"]

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/Ampls"
}

inputs = {
  name                = "pls-mgm-prod-gwc-management"
  resource_group_name = dependency.rg.outputs.name
  location            = include.root.inputs.location

  scoped_services = {
    law = { resource_id = dependency.alz_management.outputs.law_id }
    aa  = { resource_id = dependency.alz_management.outputs.automation_account_id }
  }

  subnet_id            = dependency.subnet.outputs.subnet_ids["snet-mgm-prod-gwc-pe"]
  private_dns_zone_ids = values(dependency.dns_zones.outputs.private_dns_zone_resource_ids)

  lock = { kind = "CanNotDelete" }
  tags = include.root.inputs.common_tags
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
| name | Explicit AMPLS name. If null, computed from naming components. | `string` | `null` | One of `name` or all naming vars |
| subscription_acronym | Subscription acronym (e.g. mgm). Used when `name` is null. | `string` | `null` | No |
| environment | Environment (e.g. prod). Used when `name` is null. | `string` | `null` | No |
| region_code | Region code (e.g. gwc). Used when `name` is null. | `string` | `null` | No |
| workload | Workload component. Used when `name` is null. | `string` | `null` | No |
| resource_group_name | Name of the resource group | `string` | -- | Yes |
| location | Azure region | `string` | -- | Yes |
| ingestion_access_mode | AMPLS ingestion access mode: Open or PrivateOnly | `string` | `"PrivateOnly"` | No |
| query_access_mode | AMPLS query access mode: Open or PrivateOnly | `string` | `"PrivateOnly"` | No |
| scoped_services | Map of services to link to the AMPLS (e.g. law, aa) | `map(object({ resource_id = string }))` | -- | Yes |
| subnet_id | Subnet ID for the private endpoint | `string` | -- | Yes |
| private_dns_zone_ids | List of private DNS zone IDs for the PE DNS zone group | `list(string)` | -- | Yes |
| lock | Optional resource lock. `kind` = CanNotDelete or ReadOnly. | `object({ kind = string, name = optional(string) })` | `null` | No |
| role_assignments | Map of role assignments at the AMPLS scope. | `map(object({...}))` | `{}` | No |
| tags | Tags to apply to all resources | `map(string)` | `{}` | No |

## Outputs

| Name | Description |
|------|-------------|
| id | The ID of the Azure Monitor Private Link Scope |
| resource | Complete AMPLS resource object |
| scoped_service_ids | Map of scoped service key => scoped service resource ID |
| private_endpoint_id | The ID of the AMPLS private endpoint |
| private_ip_address | The private IP address of the AMPLS private endpoint |
| lock_id | The ID of the management lock, if applied |
| role_assignment_ids | Map of role assignment key => role assignment ID |

## Optional network control of Azure-created DCEs

`dce_network_access` maps existing `scoped_services` keys to `Disabled` or
`Enabled`. Default `{}` performs no discovery or update. Selected services
must be DCE ARM IDs. The module owns only `networkAcls.publicNetworkAccess`
through `azapi_update_resource.dce_network`; Azure retains DCE/DCR lifecycle
ownership. Output `managed_dce_ids` identifies exactly what is patched.

Dependencies are explicit: scoped services and the AMPLS private endpoint must
finish before the patch. DNS reachability and ingestion still require an
operational check; Terraform graph ordering is not a network probe.
Keep this operation here rather than making AMW depend on AMPLS (which would
introduce a cycle). AzAPI `~> 2.10` is a new provider requirement.

Removing the map entry does not revert the Azure setting. To restore public
access, first explicitly set `Enabled`, verify, then relinquish management.
[AzAPI partial updates](https://github.com/Azure/terraform-provider-azapi/blob/v2.13.0/docs/resources/update_resource.md).
