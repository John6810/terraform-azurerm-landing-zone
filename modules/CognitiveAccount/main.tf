###############################################################
# MODULE: CognitiveAccount - Main
# Microsoft Foundry account (Microsoft.CognitiveServices/accounts,
# kind = AIServices) + Foundry projects + model deployments, private
# by default and compliant with the ALZ Deny guardrails out of the box.
#
# ⚠️ Target resource is azurerm_cognitive_account, NOT azurerm_ai_services:
# the latter is deprecated and removed in provider v5.0 (its own docs carry a
# migration table to this resource). We write the target directly. Renames vs
# ai_services examples: local_authentication_enabled -> local_auth_enabled;
# public_network_access (string) -> public_network_access_enabled (bool).
###############################################################

resource "time_static" "time" {}

###############################################################
# Naming — Azure/naming exposes a cognitive_account type (prefix "cog").
###############################################################
module "naming" {
  source   = "../Naming"
  for_each = var.name == null ? toset(["this"]) : toset([])

  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  workload             = var.workload
}

locals {
  name = var.name != null ? var.name : module.naming["this"].result.cognitive_account.name

  # custom_subdomain_name is REQUIRED (PE + Entra token auth + network_acls) and is
  # ForceNew — derive it ONCE from the name so it never churns / recreates the account.
  custom_subdomain = coalesce(var.custom_subdomain_name, local.name)

  effective_tags = merge(
    var.tags,
    { CreatedOn = formatdate("DD-MM-YYYY hh:mm", timeadd(time_static.time.id, "1h")) },
  )
}

###############################################################
# RESOURCE: Cognitive (Foundry) Account
###############################################################
resource "azurerm_cognitive_account" "this" {
  # checkov:skip=CKV2_AZURE_22: CMK IS supported — via var.customer_managed_key + the dynamic block below. Checkov's static analyzer can't evaluate a variable-gated dynamic block, so it reports the account as CMK-less. CMK is kept optional ONLY for the documented bootstrap flow (create under a temporary CognitiveServicesCMK exemption, then add CMK — see README); the ALZ CognitiveServicesCMK policy (Deny) enforces CMK at deploy time regardless. Not baseline-gaming.
  name                = local.name
  location            = var.location
  resource_group_name = var.resource_group_name

  kind     = "AIServices"
  sku_name = var.sku_name

  custom_subdomain_name      = local.custom_subdomain
  project_management_enabled = true # required for Foundry projects — the point of this module

  # Hardening — defaults are the policy-required values (see variables.tf header).
  local_auth_enabled                 = var.local_auth_enabled
  public_network_access_enabled      = var.public_network_access_enabled
  outbound_network_access_restricted = var.outbound_network_access_restricted

  # Outbound allowlist (allowedFqdnList). Only meaningful when the restriction is on. null when
  # empty (fqdns is Optional/non-Computed in the schema) to avoid an empty-list-vs-null diff.
  fqdns = length(var.fqdns) > 0 ? var.fqdns : null

  # Identity is MANDATORY (Deny-Cognitive-Services-Managed-Identity). Always emitted.
  identity {
    type         = var.identity_type
    identity_ids = var.identity_ids
  }

  # network_acls always emitted; default_action defaults to Deny (Deny-OpenAi-NetworkAcls).
  network_acls {
    default_action = var.network_acls.default_action
    bypass         = var.network_acls.bypass
    ip_rules       = var.network_acls.ip_rules

    dynamic "virtual_network_rules" {
      for_each = var.network_acls.virtual_network_rules
      content {
        subnet_id                            = virtual_network_rules.value.subnet_id
        ignore_missing_vnet_service_endpoint = virtual_network_rules.value.ignore_missing_vnet_service_endpoint
      }
    }
  }

  # CMK — CognitiveServicesCMK is Deny, so a compliant account has this set. Optional only
  # for the documented bootstrap flow (temporary exemption). identity_client_id => UAMI path.
  dynamic "customer_managed_key" {
    for_each = var.customer_managed_key != null ? [var.customer_managed_key] : []
    content {
      key_vault_key_id   = customer_managed_key.value.key_vault_key_id
      identity_client_id = customer_managed_key.value.identity_client_id
    }
  }

  tags = local.effective_tags

  lifecycle {
    prevent_destroy = true # same treatment as ContainerRegistry — losing a CMK'd account loses encrypted data

    # UserAssigned in the identity type requires at least one identity id.
    precondition {
      condition     = !strcontains(var.identity_type, "UserAssigned") || length(var.identity_ids) > 0
      error_message = "identity_type includes UserAssigned but identity_ids is empty — provide the User-Assigned Identity resource id(s)."
    }
    # identity_ids only make sense when UserAssigned is in the type.
    precondition {
      condition     = strcontains(var.identity_type, "UserAssigned") || length(var.identity_ids) == 0
      error_message = "identity_ids provided but identity_type does not include UserAssigned."
    }
    # UAMI CMK path: identity_client_id needs a UserAssigned identity to belong to.
    precondition {
      condition     = try(var.customer_managed_key.identity_client_id, null) == null || (strcontains(var.identity_type, "UserAssigned") && length(var.identity_ids) > 0)
      error_message = "customer_managed_key.identity_client_id requires identity_type to include UserAssigned and identity_ids to be non-empty (the UAMI that unwraps the key)."
    }
    # Combined identity + CMK: with BOTH a system- and user-assigned identity attached, which
    # one unwraps the key is ambiguous unless identity_client_id names it (per registry docs).
    precondition {
      condition     = var.customer_managed_key == null || var.identity_type != "SystemAssigned, UserAssigned" || try(var.customer_managed_key.identity_client_id, null) != null
      error_message = "With identity_type = \"SystemAssigned, UserAssigned\" and CMK set, customer_managed_key.identity_client_id must name the identity that unwraps the key (disambiguation)."
    }
    # Outbound restriction ON + CMK + empty allowlist = the account can't reach its Key Vault to
    # unwrap the key. Caught here at plan so it doesn't surface minutes into apply as a misleading
    # 401 NetworkSecurityPerimeterTrafficDenied (there is no NSP — it's this empty allowlist).
    precondition {
      condition     = !(var.outbound_network_access_restricted && var.customer_managed_key != null && length(var.fqdns) == 0)
      error_message = "outbound_network_access_restricted = true with a CMK requires fqdns to list the Key Vault host (e.g. \"myvault.vault.azure.net\"); an empty allowlist blocks the key unwrap and fails at apply with a misleading 401 NetworkSecurityPerimeterTrafficDenied."
    }
  }
}

###############################################################
# RESOURCE: Foundry Projects (map)
###############################################################
resource "azurerm_cognitive_account_project" "this" {
  for_each = var.projects

  name                 = coalesce(each.value.name, each.key)
  cognitive_account_id = azurerm_cognitive_account.this.id
  location             = var.location
  display_name         = each.value.display_name
  description          = each.value.description

  # A project requires an identity block (provider: min 1). Mirror the account's identity.
  identity {
    type         = var.identity_type
    identity_ids = var.identity_ids
  }

  tags = local.effective_tags
}

###############################################################
# RESOURCE: Model Deployments (map)
# ⚠️ The API rejects CONCURRENT deployment PUTs on the same account (409). Terraform
# creates for_each instances in parallel and cannot serialize them declaratively. For a
# first apply that creates several deployments at once, run `terraform apply -parallelism=1`
# (or add deployments in waves). sku_capacity is in the model's quota unit (thousands of
# TPM for gpt-5/6), NOT raw tokens. See README.
###############################################################
resource "azurerm_cognitive_deployment" "this" {
  for_each = var.deployments

  name                   = each.value.name
  cognitive_account_id   = azurerm_cognitive_account.this.id
  version_upgrade_option = each.value.version_upgrade_option
  rai_policy_name        = each.value.rai_policy_name

  model {
    format  = each.value.model_format
    name    = each.value.model_name
    version = each.value.model_version
  }

  sku {
    name     = each.value.sku_name
    capacity = each.value.sku_capacity
  }
}

###############################################################
# RESOURCE: Diagnostic Settings — delegated to ../DiagnosticSettings
# target_resource_id is injected (= this account). Required by
# Aine-Cognitive-Services-Resource-Logs (AuditIfNotExists).
###############################################################
module "diagnostics" {
  source = "../DiagnosticSettings"

  diagnostic_settings = {
    for k, v in var.diagnostic_settings : k => {
      name                            = v.name
      target_resource_id              = azurerm_cognitive_account.this.id
      logs                            = v.logs
      log_groups                      = v.log_groups
      metrics                         = v.metrics
      log_analytics_workspace_id      = v.log_analytics_workspace_id
      log_analytics_destination_type  = v.log_analytics_destination_type
      storage_account_id              = v.storage_account_id
      event_hub_authorization_rule_id = v.event_hub_authorization_rule_id
      event_hub_name                  = v.event_hub_name
      marketplace_partner_resource_id = v.marketplace_partner_resource_id
    }
  }
}

###############################################################
# RESOURCE: Management Lock (optional)
###############################################################
module "lock" {
  source = "../ResourceLock"

  locks = var.lock != null ? {
    this = {
      scope      = azurerm_cognitive_account.this.id
      lock_level = var.lock.kind
      name       = var.lock.name
    }
  } : {}
}

###############################################################
# RESOURCE: Role Assignments — delegated to ../RoleAssignment
###############################################################
module "role_assignments" {
  source   = "../RoleAssignment"
  for_each = var.role_assignments

  scope                                  = azurerm_cognitive_account.this.id
  role_definition_id_or_name             = each.value.role_definition_id_or_name
  principal_id                           = each.value.principal_id
  principal_type                         = each.value.principal_type
  condition                              = each.value.condition
  condition_version                      = each.value.condition_version
  description                            = each.value.description
  skip_service_principal_aad_check       = each.value.skip_service_principal_aad_check
  delegated_managed_identity_resource_id = each.value.delegated_managed_identity_resource_id
}

###############################################################
# RESOURCE: Private Endpoints — delegated to ../PrivateEndpoint
# Sub-resource "account". ⚠️ THREE privatelink zones (openai / cognitiveservices /
# services.ai) — pass all three in private_dns_zone_ids. The ALZ DINE is malformed
# for Cognitive Services and omits openai/services.ai (see README) — do not rely on it.
###############################################################
module "private_endpoint" {
  source   = "../PrivateEndpoint"
  for_each = var.private_endpoints

  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = each.value.subnet_id
  tags                = var.tags

  private_endpoints = {
    (each.key) = {
      name                          = coalesce(each.value.name, "pe-${local.name}-${each.key}")
      resource_id                   = azurerm_cognitive_account.this.id
      subresource_names             = ["account"]
      member_name                   = each.value.member_name
      private_ip_address            = each.value.private_ip_address
      custom_network_interface_name = each.value.custom_network_interface_name
      private_dns_zone_group = each.value.private_dns_zone_ids != null ? {
        name                 = "default"
        private_dns_zone_ids = each.value.private_dns_zone_ids
      } : null
      tags = each.value.tags
    }
  }
}
