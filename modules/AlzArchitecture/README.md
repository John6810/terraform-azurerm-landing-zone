# AlzArchitecture

Deploys the Azure Landing Zone management group hierarchy, subscription placement, and policy assignments (AMBA monitoring, DDoS, Defender, Backup) using the official `Azure/avm-ptn-alz/azurerm` pattern module.

## Usage

### Standalone

```hcl
module "alz_architecture" {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/AlzArchitecture?ref=main"

  architecture_name   = "prod"
  management_root_id  = "/providers/Microsoft.Management/managementGroups/00000000-0000-0000-0000-000000000001"
  location            = "germanywestcentral"

  subscription_placement = {
    management = {
      subscription_id       = "00000000-0000-0000-0000-000000000001"
      management_group_name = "mg-mgmt-prod"
    }
    connectivity = {
      subscription_id       = "00000000-0000-0000-0000-000000000002"
      management_group_name = "mg-conn-prod"
    }
  }

  management_subscription_id   = "00000000-0000-0000-0000-000000000001"
  connectivity_subscription_id = "00000000-0000-0000-0000-000000000002"
  ddos_protection_plan_id      = "/subscriptions/.../providers/Microsoft.Network/ddosProtectionPlans/ddos-prod"
  ama_identity_id              = "/subscriptions/.../userAssignedIdentities/id-mgm-prod-gwc-ama"
  action_group_ids             = ["/subscriptions/.../actionGroups/ag-mgm-prod-gwc-ama"]
  log_analytics_workspace_id   = "/subscriptions/.../workspaces/law-mgm-prod-gwc-01"
  email_security_contact       = "security@example.com"
}
```

### Terragrunt

```hcl
terraform {
  source = "${get_repo_root()}/modules/AlzArchitecture"
}

inputs = {
  architecture_name              = include.root.inputs.environment
  management_root_id             = include.sub.locals.tenant_root_id
  location                       = include.root.inputs.location
  subscription_placement         = include.sub.locals.subscription_placement
  management_subscription_id     = include.sub.locals.management_subscription_id
  connectivity_subscription_id   = include.sub.locals.connectivity_subscription_id
  ddos_protection_plan_id        = dependency.ddos.outputs.id
  ama_identity_id                = dependency.id_ama.outputs.id
  action_group_ids               = [dependency.action_group.outputs.id]
  log_analytics_workspace_id     = dependency.law.outputs.id
  email_security_contact         = "security@example.com"
}
```

## AVM module version note

[main.tf](./main.tf) pins the version of `Azure/avm-ptn-alz/azurerm` used by this wrapper.

When upgrading from `0.24.0` to `0.24.1`, check the planned role assignments if your architecture uses VM scale set policy definition `516187d4-ef64-4a1b-ad6b-a7348502976c`. The AVM now applies its permission override to `userAssignedIdentityResourceId`. Management group resource provider registration is optional and this wrapper uses the empty default. [Upstream patch](https://github.com/Azure/terraform-azurerm-avm-ptn-alz/compare/v0.24.0...v0.24.1)

When upgrading from `0.21.0`, review the consumer plan for management group hierarchy, subscription placement, policy assignments and RBAC. With telemetry enabled (the existing default), the AVM forgets the previous telemetry records and creates an empty ARM deployment at subscription scope. The deployment identity needs permission to manage `Microsoft.Resources/deployments` there. Set `enable_telemetry = false` to opt out.

The AVM requires AzAPI `>= 2.12.0, < 3.0.0`. If the consumer locks an older version, run `terraform init -upgrade` and review the root lockfile. The upstream Interfaces module now retains a previously generated role assignment UUID when switching away from random naming and back. OpenTofu users now resolve the same constraints as Terraform. [Upstream changes from 0.21.0 to 0.24.0](https://github.com/Azure/terraform-azurerm-avm-ptn-alz/compare/v0.21.0...v0.24.0)

This module wraps `Azure/avm-ptn-alz/azurerm`. The pin was bumped from `0.13.0` to `0.21.0` in v0.2.36. Version 0.21.0 brings the ALZ v2025 library (reference `platform/alz@2026.01.3` + `platform/amba@2025.05.0`) and adds four new optional inputs (`schema_validation_enabled`, `subscription_placement_destroy_behavior`, `management_groups_dependencies`, `resource_types`). All existing inputs and `policy_default_values` keys are unchanged between 0.13.0 and 0.21.0.

## Platform Key Vault expiry warnings

Opt in to a shared expiry warning window for keys and secrets on the existing
`mg-plat/Enforce-GR-KeyVault` assignment:

```hcl
platform_key_vault_expiry_warning_days = 30
```

The input is a nullable number and accepts only strictly positive integers.
Omitting it or setting it to `null` preserves the complete existing assignment
modification contract: no Key Vault override is added at mg-plat. A value of 30
adds only `minimumKeysLifeDaysBeforeExpiry` and
`minimumSecretsLifeDaysBeforeExpiry`, each encoded as `jsonencode({ value = 30 })`
for AVM. This is a warning window before expiration, not a new expiration date
or a maximum validity period. The existing maximum secret validity of 90 days,
policy effects, enforcementMode, certificate and Managed HSM settings stay unchanged.

All other mg-plat entries/parameters remain intact. In particular,
`mg-lz/Enforce-GR-KeyVault` retains **only** its existing secrets warning override
of 30 days; its keys warning is not overridden. This option changes only the
mg-plat assignment parameters.

The named assignment must already belong to mg-plat in the consumer's selected
ALZ architecture/library. This input modifies its parameters; it does not define
an initiative or add an assignment to that library. After pinning the published
Modules SHA, review the complete ALZ-Architecture consumer plan. The expected
change is one in-place mg-plat assignment update affecting these two thresholds
only, with no create/delete or unrelated change. Module tests use simulated
providers and establish the input contract, not the live hierarchy or Azure plan.

## Subscription placement

The Identity subscription (and any other platform subscription) is wired via the generic `subscription_placement` map input. There is no dedicated `identity_subscription_id` variable — use the map key of your choice:

```hcl
subscription_placement = {
  identity = { subscription_id = "...", management_group_name = "mg-idt-prod" }
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| alz | ~> 0.22 |
| azapi | ~> 2.12 |
| azurerm | ~> 5.0 |

`Azure/alz` must be at least `0.22.0` and below `1.0.0`. If the root
lockfile still selects `0.21.x`, update any constraints that require `0.21.x`
and run `terraform init -upgrade` in that root. Review the provider selections in
`.terraform.lock.hcl` and the management group and policy changes in the plan.

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| architecture_name | ALZ architecture name | `string` | `"prod"` | No |
| management_root_id | Parent management group ID (tenant root) | `string` | -- | Yes |
| enable_telemetry | Allow the AVM telemetry deployment at subscription scope. | `bool` | `true` | No |
| location | Azure region | `string` | -- | Yes |
| management_group_hierarchy_settings | Tenant-level hierarchy settings. Sets default MG for new subs and restricts MG creation. | `object({ default_management_group_name = string, require_authorization_for_group_creation = optional(bool, true), update_existing = optional(bool, false) })` | `null` | No |
| subscription_placement | Map of subscription placements in management groups | `map(object({ subscription_id = string, management_group_name = string }))` | -- | Yes |
| management_subscription_id | Management subscription ID | `string` | -- | Yes |
| connectivity_subscription_id | Connectivity subscription ID | `string` | -- | Yes |
| alert_severity | Severity levels for alert notifications | `list(string)` | `["Sev0", "Sev1", "Sev2", "Sev3", "Sev4"]` | No |
| platform_key_vault_expiry_warning_days | Expiry warning window for Key Vault keys and secrets at mg-plat only; no actual expiry or maximum-validity change. Positive integer or null. | `number` | `null` | No |
| email_security_contact | Email for Defender for Cloud security contact | `string` | `""` | No |
| amba_resource_group_name | Resource group name for AMBA monitoring | `string` | `"rg-amba-monitoring-001"` | No |
| mdfc_export_resource_group_name | RG name for the MDFC continuous-export (Deploy-MDFC-Config DINE) | `string` | `"rg-alz-mdfc-export"` | No |
| service_health_resource_group_name | RG name for the Service Health alerts (Deploy-SvcHealth-BuiltIn DINE) | `string` | `"rg-alz-service-health"` | No |
| amba_resource_group_tags | Tags for the AMBA resource group | `map(string)` | `{}` | No |
| amba_disable_tag_name | Tag name to disable monitoring at resource level | `string` | `"MonitorDisable"` | No |
| amba_disable_tag_values | Tag values to disable monitoring | `list(string)` | `["true", "Test", "Dev", "Sandbox"]` | No |
| action_group_email | Action group email addresses | `list(string)` | `[]` | No |
| ddos_protection_plan_id | DDoS Protection Plan resource ID | `string` | -- | Yes |
| ama_identity_id | AMA User Assigned Identity ID | `string` | -- | Yes |
| action_group_ids | List of Action Group IDs | `list(string)` | -- | Yes |
| log_analytics_workspace_id | Full resource ID of the Log Analytics Workspace | `string` | -- | Yes |
| dcr_vm_insights_id | Full resource ID of the VM Insights DCR (AlzManagement output `dcr_vm_insights_id`) | `string` | -- | Yes |
| dcr_change_tracking_id | Full resource ID of the Change Tracking & Inventory DCR (AlzManagement output `dcr_change_tracking_id`) | `string` | -- | Yes |
| dcr_defender_sql_id | Full resource ID of the Defender for SQL DCR (AlzManagement output `dcr_defender_sql_id`) | `string` | -- | Yes |
| backup_exclusion_tags | Tags to exclude from VM Backup policy | `list(string)` | `["NoBackup"]` | No |
| vmss_policy_not_scopes | Resource IDs excluded (notScopes) from Deploy-VMSS-Monitoring / Deploy-VMSS-ChangeTrack at mg-lz (e.g. AKS node RGs). Default `[]` = no exclusion (non-breaking). | `list(string)` | `[]` | No |
| aks_allowed_container_images_regex | Regex for the MCSB `ensureAllowedContainerImagesInKubernetesCluster` rule (Deploy-ASC-Monitoring @ mg-lzr). Overrides the inert ALZ default `^(.+){0}$`. Default = MCR + any `*.azurecr.io`. Effect stays **Audit** (not set here). See note below. | `string` | `^(mcr\.microsoft\.com\|[a-z0-9]+\.azurecr\.io)/.*$` | No |
| private_dns_zone_resource_group_name | Shared private DNS zone resource group in the connectivity subscription | `string` | `null` | No |

## Outputs

| Name | Description |
|------|-------------|
| resource | Full ALZ architecture module output object |
| management_group_ids | Map of management group IDs |
| policy_assignment_identity_ids | Map of policy assignment identity principal IDs |
| policy_assignment_resource_ids | Map of policy assignment name => resource ID (consumed by downstream PolicyExemption / PolicyRemediation modules at the LZ scope). |
| policy_definition_resource_ids | Map of policy definition name => resource ID. |

## Library and test contract

Read the current `policy_assignments_to_modify` keys in [policy_assignments.tf](policy_assignments.tf)
against the architecture loaded by the selected ALZ library. Matching keys and
policy parameter names are part of the integration contract; a successful
mocked plan alone does not establish that a real hierarchy receives those changes.
Do not restore retired parameter names from an old review.

The [fixture](tests/basic.tftest.hcl) uses a bare management-group identifier for
`management_root_id`, forwarded as `parent_resource_id`, and explicitly mocks
`alz`, `azapi` and `azurerm`. Recheck child providers/aliases when dependencies change.

For `Deploy-Private-DNS-Zones`, set `private_dns_zone_resource_group_name` to the existing
group that hosts the zones in `connectivity_subscription_id`. If the name is omitted,
`null` or `""`, the wrapper leaves both DNS scope parameters to the selected ALZ
assignment. With the initiative defaults, each policy then uses its individual zone ID.
The standard assignment contains example IDs. Before enabling remediation, supply a
shared DNS group or configure valid individual zone IDs in the selected library.
[Upstream DNS policy assignment](https://github.com/Azure/Azure-Landing-Zones-Library/blob/ce9abc99856ff46a535e503f3c116c922a11d6ae/platform/alz/policy_assignments/Deploy-Private-DNS-Zones.alz_policy_assignment.json)

## Verification and changelog

Run the existing module CI workflow:

```sh
terraform init -backend=false -input=false
terraform fmt -check -recursive
terraform validate
terraform test
```

The DNS mock plans cover omitted, null, empty and configured resource groups.
Seven Key Vault mock-plan tests cover
omitted/null compatibility, 30 and another positive integer, rejected zero,
negative and fractional inputs, and exact preservation of all other scopes and
mg-plat parameters. `tests/fixtures/policy-assignments-baseline.json` captures the
pre-change expression at Modules `a44d5dfaf068c174a22e6e92840b72eeabbb64b5`, evaluated
without providers using the paired synthetic input fixture. Assertions compare
the complete map, not just a count or the new parameter names. The same local is
passed directly to the pinned AVM, whose input schema is exercised by mock plans.
There is no new public output or Terraform resource for the contract.

Next global release: add opt-in mg-plat Key Vault key/secret warning thresholds,
leaving the existing mg-lz override, validity limits and all other policies intact.
