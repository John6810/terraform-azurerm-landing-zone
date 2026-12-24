# AlzManagement

Deploys the Azure Landing Zone management stack using the official `Azure/avm-ptn-alz-management/azurerm` module. It provisions a Log Analytics workspace, three data collection rules (Change Tracking, VM Insights and Defender SQL), Microsoft Sentinel onboarding and the AMA user-assigned managed identity.

## Upgrading the management AVM from 0.9.0 to 0.10.0

The AVM requires AzureRM `~> 4.35`. Use a 4.x lockfile for a root that includes
this module. Recheck the upstream range when upgrading the AVM.
[Published AVM requirements](https://registry.terraform.io/modules/Azure/avm-ptn-alz-management/azurerm/0.10.0?tab=dependencies)

AVM telemetry stays enabled by default. Version 0.10.0 records it with an empty incremental ARM deployment at subscription scope. The deployment identity needs permission to manage `Microsoft.Resources/deployments` at that scope. Set `enable_telemetry = false` before upgrading if the identity only manages the resource group or if you wish to opt out.

The AVM forgets the former telemetry UUID and ModTM record. With telemetry enabled, expect a new `terraform_data` instance and an `azapi_resource` deployment for telemetry. Review the consumer plan for any replacement of the workspace, data collection rules, Sentinel onboarding or managed identity. If the root lock file selects AzAPI below 2.12, run `terraform init -upgrade` in the consumer and review all provider lock changes. [Upstream release notes](https://github.com/Azure/terraform-azurerm-avm-ptn-alz-management/releases/tag/v0.10.0)

## Breaking changes (v0.2.37)

**`log_retention_days` default changed: 30 → 90**

The default retention period has been raised to align with the [Microsoft ALZ Management & Monitoring design area](https://learn.microsoft.com/en-us/azure/cloud-adoption-framework/ready/landing-zone/design-area/management) recommendation of at least 90 days for operational logs.

**Cost impact**: Azure Log Analytics (PerGB2018 SKU) includes 31 days of free retention. Retention beyond 31 days is billed per GB per day. Callers currently relying on the 30-day default paid no retention fees; after upgrade, the workspace will retain logs for 90 days, incurring daily ingestion × 59 days of paid retention pricing.

**Migration**: Callers who want to keep 30-day retention must explicitly pin the value before upgrading:

```hcl
log_retention_days = 30
```

Otherwise, the next `terraform apply` will update the workspace retention from 30 to 90 days.

## Usage

### Standalone

```hcl
module "alz_management" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/AlzManagement?ref=v0.2.37"

  subscription_acronym = "mgm"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "01"
  location             = "germanywestcentral"

  create_resource_group  = true
  resource_group_workload = "management"

  log_ingestion_gb_per_day = 5
  log_daily_quota_gb       = 10
  log_retention_days       = 30

  tags = { Environment = "Production" }
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/AlzManagement"
}

inputs = {
  subscription_acronym   = include.sub.locals.subscription_acronym
  environment            = include.root.inputs.environment
  region_code            = include.root.inputs.region_code
  workload               = "01"
  location               = include.root.inputs.location
  create_resource_group  = true
  log_ingestion_gb_per_day = 5
  log_daily_quota_gb       = 10
  log_retention_days       = 30
  tags                   = include.root.inputs.common_tags
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azapi | ~> 2.12 |
| azurerm | `~> 4.35` (required by the management AVM 0.10.0) |
| time | >= 0.9.0 |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| subscription_acronym | Subscription acronym (e.g. mgm, con) | `string` | -- | Yes |
| environment | Environment (e.g. prod, nprd) | `string` | -- | Yes |
| region_code | Region code (e.g. gwc, weu) | `string` | -- | Yes |
| workload | Workload suffix for naming | `string` | `"01"` | No |
| location | Azure region | `string` | -- | Yes |
| enable_telemetry | Allow the AVM telemetry deployment at subscription scope. | `bool` | `true` | No |
| resource_group_name | Resource group name. Required when create_resource_group = false. | `string` | `null` | No |
| create_resource_group | If true, creates the resource group inline. | `bool` | `false` | No |
| resource_group_workload | Workload name for RG naming when create_resource_group = true. | `string` | `"management"` | No |
| log_ingestion_gb_per_day | Expected log ingestion per day in GB. >100 = CapacityReservation SKU. | `number` | `5` | No |
| log_daily_quota_gb | Daily quota for log ingestion in GB | `number` | `10` | No |
| log_retention_days | Log Analytics retention in days (30–730). ALZ baseline >= 90 days. | `number` | `90` | No |
| law_internet_ingestion_enabled | Enable internet ingestion on LAW. Set to false after Private Endpoints are deployed. | `bool` | `true` | No |
| law_internet_query_enabled | Enable internet query on LAW. Set to false after Private Endpoints are deployed. | `bool` | `true` | No |
| law_local_authentication_enabled | Allow local (shared key) authentication on LAW. Best practice: false to force Azure AD only. | `bool` | `false` | No |
| aa_public_network_access_enabled | Allow public network access on Automation Account. Set to false for AMPLS. | `bool` | `false` | No |
| enable_cmk | Enable Customer Managed Keys for encryption | `bool` | `false` | No |
| tags | Tags to apply to all resources | `map(string)` | `{}` | No |
| lock | Optional resource lock (CanNotDelete / ReadOnly) on the LAW and RG. Set to null to skip. | `object({ kind = string, name = optional(string) })` | `null` | No |

## Outputs

| Name | Description |
|------|-------------|
| law_id | The ID of the Log Analytics Workspace |
| law_name | The name of the Log Analytics Workspace |
| law_workspace_id | The Workspace ID (GUID) of the Log Analytics Workspace |
| automation_account_id | The ID of the Automation Account — **null** (no AA is created, see `linked_automation_account_creation_enabled = false`) |
| automation_account_name | The name of the Automation Account — **null** (no AA is created) |
| dcr_vm_insights_id | Resource ID of the VM Insights Data Collection Rule |
| dcr_change_tracking_id | Resource ID of the Change Tracking & Inventory Data Collection Rule |
| dcr_defender_sql_id | Resource ID of the Defender for SQL Data Collection Rule |
| ama_identity_id | The ID of the AMA User Assigned Identity |
| resource_group_name | The name of the resource group |
| resource_group_id | Resource Group ID (inline-created or caller-provided, always populated) |
| lock_ids | Map of lock key => lock resource ID (keys: law, rg). Empty map when lock = null. |

## Test composition contract

The [fixture](tests/basic.tftest.hcl) overrides the existing resource-group data
lookup when that path is enabled. Keep the override target aligned with its
actual count/index and provide synthetic values required by consumers.

The plan tests mock `azurerm`, `azapi` and `time`. The AzAPI mock supplies a
synthetic subscription ID for the default telemetry deployment. The opt-out
test verifies that the stack can plan without a valid telemetry parent ID.
Inspect the resolved provider graph and helpers before adding an apply phase.
See the [test reference](../../docs/agent-knowledge/terraform-tests.md).
