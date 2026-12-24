# CognitiveAccount

A Microsoft Foundry account using `azurerm_cognitive_account` with
`kind = "AIServices"` and `project_management_enabled = true`, plus optional
projects, model deployments, private endpoints, customer-managed encryption,
RBAC and diagnostics.

## Security and composition

The module disables local authentication and public network access by default,
uses a deny network ACL and restricts outbound access. The default identity type
is `UserAssigned`, which requires at least one identity ID. These settings are
module defaults, not evidence of any consumer's Azure Policy enforcement mode.
Check the target's policies and service prerequisites before adoption.

When setting `customer_managed_key` with outbound restrictions enabled, supply
a nonempty `fqdns` allowlist for the required destinations, including the Key
Vault host. A precondition rejects an empty list in this combination. Set
`identity_client_id` to select the user-assigned identity used for encryption;
the module requires it with combined system- and user-assigned identity plus
CMK. Verify the identity's key access and the vault's network path separately.
The account has `prevent_destroy = true`; review replacement behavior when
changing encryption or the custom subdomain.

Provide the required private DNS zone IDs explicitly for the endpoints used by
the consumer, including `privatelink.openai.azure.com`,
`privatelink.cognitiveservices.azure.com` and `privatelink.services.ai.azure.com`
for this account pattern. Confirm zone-group ownership, DNS resolution and the
deployment principal's access to each zone, including cross-subscription zones.
Do not assume a policy creates the same zone group as the module.

Model names, versions, regional availability and capacity units must be checked
for the target deployment. `version_upgrade_option` defaults to `NoAutoUpgrade`.
Keep target-specific model selections and deployment findings in the consumer
repository.

## Usage (Terragrunt)

This example uses fictional names. Supply dependencies and model deployments
from the consuming configuration.

```hcl
inputs = {
  subscription_acronym = "app"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "ai" # → cog-app-prod-gwc-ai
  location             = "germanywestcentral"
  resource_group_name  = dependency.rg.outputs.names["ai"] # ResourceGroup module → map

  # Create the UAMI and grant key access before composing the account.
  identity_type = "UserAssigned"
  identity_ids  = [dependency.foundry_identity.outputs.id]
  customer_managed_key = {
    key_vault_key_id   = dependency.cmk_keys.outputs.versionless_ids["ai"]
    identity_client_id = dependency.foundry_identity.outputs.client_id
  }

  # Outbound is default-deny (hardened); the CMK unwrap needs the vault host allow-listed.
  outbound_network_access_restricted = true
  fqdns                              = ["kv-app-prod-gwc-ai.vault.azure.net"]

  projects    = { review = { display_name = "Code Review" } }
  deployments = {} # Choose supported models, versions and capacity in the consumer.

  private_endpoints = {
    pe = {
      subnet_id = dependency.network.outputs.subnet_ids["pe"]
      # Resolve the required zone IDs in the consumer and choose one zone-group owner.
      private_dns_zone_ids = local.cognitive_privatelink_zone_ids
    }
  }

  diagnostic_settings = {
    law = { log_analytics_workspace_id = dependency.law.outputs.id } # log_groups/metrics default to allLogs/AllMetrics
  }
}
```

## Requirements

| Name | Version |
|------|---------|
| terraform | >= 1.12.0 |
| azurerm | ~> 5.0 |
| time | >= 0.9 |

## Inputs (summary)

Naming (`name` / `subscription_acronym` / `environment` / `region_code` / `workload`),
`location`, `resource_group_name`, `custom_subdomain_name`, `sku_name`; hardening
(`local_auth_enabled`, `public_network_access_enabled`, `outbound_network_access_restricted`,
`network_acls`); `identity_type` / `identity_ids`; `customer_managed_key`; content (`projects`,
`deployments`); `private_endpoints`, `role_assignments`, `diagnostic_settings`, `lock`, `tags`.
See `variables.tf` for the full shapes and the per-field rationale.

## Outputs

`id`, `name`, `endpoint`, `custom_subdomain_name`, `identity` (`{ principal_id, tenant_id }`),
`project_ids`, `deployment_ids`, `private_endpoint_ids`.

**Access keys are not exposed** — with `local_auth_enabled = false` they don't exist; an output
that is `""` half the time is a trap. If ever needed, that's an explicit decision.
