# AzureMonitorWorkspace

Creates an Azure Monitor Workspace (managed Prometheus metrics store) with an optional Private Endpoint for the `prometheusMetrics` subresource.

## Usage

### Standalone

```hcl
module "azure_monitor_workspace" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/AzureMonitorWorkspace?ref=v0.2.41"

  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "01"
  location             = "germanywestcentral"
  resource_group_name  = "rg-mgm-prod-gwc-monitor"

  public_network_access_enabled = false
  subnet_id                     = "/subscriptions/.../subnets/snet-mgm-prod-gwc-pe"

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/AzureMonitorWorkspace"
}

inputs = {
  subscription_acronym          = include.sub.locals.subscription_acronym
  environment                   = include.root.inputs.environment
  region_code                   = include.root.inputs.region_code
  workload                      = "01"
  location                      = include.root.inputs.location
  resource_group_name           = dependency.rg.outputs.name
  public_network_access_enabled = false
  subnet_id                     = dependency.subnet.outputs.subnet_ids["snet-mgm-prod-gwc-pe"]
  tags                          = include.root.inputs.common_tags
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
| name | Optional. Explicit name. If null, computed from naming components. | `string` | `null` | No |
| subscription_acronym | Subscription acronym (e.g. mgm, con) | `string` | `null` | No |
| environment | Environment (e.g. prod, nprd) | `string` | `null` | No |
| region_code | Region code (e.g. gwc, weu) | `string` | `null` | No |
| workload | Workload suffix | `string` | `"01"` | No |
| location | Azure region | `string` | -- | Yes |
| resource_group_name | Resource group name | `string` | -- | Yes |
| public_network_access_enabled | Whether public network access is enabled | `bool` | `false` | No |
| subnet_id | Subnet ID for the Private Endpoint. If null, no PE is created. | `string` | `null` | No |
| private_dns_zone_ids | Optional. Private DNS zone IDs to bind to the PE via a `private_dns_zone_group`. For Managed Prometheus the zone is regional: `privatelink.<region>.prometheus.monitor.azure.com`. Empty (default) = zone group left to the ALZ DINE policy. | `list(string)` | `[]` | No |
| tags | Tags to apply | `map(string)` | `{}` | No |

## Private DNS zone group (DINE vs explicit)

By default (`private_dns_zone_ids = []`) the PE's `private_dns_zone_group` is left to the ALZ **DINE** initiative *Deploy-Private-DNS-Zones*, and TF ignores changes to it (`lifecycle.ignore_changes`).

However, the DINE initiative does **not** currently cover the Managed Prometheus regional zone `privatelink.<region>.prometheus.monitor.azure.com`. On subs where that zone is not auto-linked, the PE's zone group stays empty and private resolution of the AMW endpoint fails (`no such host`). For creation-time configuration, set `private_dns_zone_ids`:

```hcl
private_dns_zone_ids = [
  "/subscriptions/.../resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.germanywestcentral.prometheus.monitor.azure.com"
]
```

In legacy/initial mode, the zone group is written on a new PE but later
changes are ignored. For an existing PE, use the explicit Terraform child
ownership mode below and its move/import procedure. Do not replace the PE to
change DNS configuration.

## Outputs

| Name | Description |
|------|-------------|
| id | The ID of the Azure Monitor Workspace |
| name | The name of the Azure Monitor Workspace |
| query_endpoint | The query endpoint for the Azure Monitor Workspace |
| default_data_collection_endpoint_id | The default Data Collection Endpoint ID |
| default_data_collection_rule_id | The default Data Collection Rule ID |
| resource | Complete Azure Monitor Workspace resource object |
| private_endpoint_id | The ID of the Private Endpoint (null if no PE) |
| private_endpoint_ip | The private IP address of the Private Endpoint |

## Private DNS ownership

`private_dns_zone_group_mode` defaults to `legacy`, preserving the old behavior.

| Mode | Creation | Subsequent changes |
|---|---|---|
| `legacy` | Inline group if `private_dns_zone_ids` is nonempty | Ignored, as before |
| `external` | No DNS group from this module | Policy/external owner |
| `initial` | Inline group from `private_dns_zone_ids` | Ignored; initial configuration only |
| `terraform` | AzAPI child group from `private_dns_zone_group_configs` | Child fully managed by Terraform |

`private_dns_zone_group_configs` maps configuration names to private-zone IDs.
It defaults to `{}` and is allowed only in Terraform mode, which requires a PE
and an empty `private_dns_zone_ids` list. `private_dns_zone_group_name` defaults
to `default`. Output `private_dns_zone_group_id` is null outside Terraform mode.

The PE retains its resource address and `ignore_changes` protection. Never
recreate a PE just to attach DNS. Move/import the existing DNS child before
adoption, preserving both group and configuration names. For an existing inline
group, import the child after selecting Terraform mode; the parent no longer
emits an inline DNS block. Ensure Policy/external automation stops writing this
specific group. Switching back to external ownership requires relinquishing
the child from state without destroying it; simply switching modes would
schedule child deletion. See the adoption document.

AzAPI `~> 2.10` is now required even when the new mode is disabled; consumers
without an AzAPI lock entry must initialize their dependency lock deliberately.
[Terraform lifecycle](https://developer.hashicorp.com/terraform/language/meta-arguments/lifecycle#ignore_changes).
