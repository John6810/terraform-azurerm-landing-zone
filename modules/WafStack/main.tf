# Stable foundation addresses across all phases. No resource or data-plane
# certificate is copied into this composition, and no ID controls a resource key.
module "vault" {
  source = "../KeyVaultStack"

  subscription_acronym             = var.subscription_acronym
  environment                      = var.environment
  region_code                      = var.region_code
  workload                         = var.workload
  location                         = var.location
  resource_group_name              = var.resource_group_name
  tenant_id                        = var.tenant_id
  kv_name                          = var.vault.name
  kv_suffix                        = var.vault.kv_suffix
  subnet_id                        = var.vault.subnet_id
  private_dns_zone_ids             = var.vault.private_dns_zone_ids
  pe_private_ip_address            = var.vault.pe_private_ip_address
  pe_custom_network_interface_name = var.vault.pe_custom_network_interface_name
  soft_delete_retention_days       = var.vault.soft_delete_retention_days
  purge_protection_enabled         = var.vault.purge_protection_enabled
  sku_name                         = "standard"
  enable_rbac                      = true
  public_network_access_enabled    = false
  assign_rbac_to_current_user      = false
  kv_admin_group_object_id         = null
  enabled_for_disk_encryption      = false
  enabled_for_deployment           = false
  enabled_for_template_deployment  = false
  network_acls = {
    default_action = "Deny"
    bypass         = "None"
    ip_rules       = []
    subnet_ids     = []
  }
  tags = merge(var.tags, var.vault.tags)
}

module "identity" {
  source = "../ManagedIdentity"

  name                 = var.identity.name
  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  workload             = var.workload
  location             = var.location
  resource_group_name  = var.resource_group_name
  tags                 = merge(var.tags, var.identity.tags)
  role_assignments = {
    certificates = {
      scope                            = module.vault.key_vault_id
      role_definition_id_or_name       = "Key Vault Secrets User"
      description                      = "Application Gateway reads web certificates from this dedicated vault."
      skip_service_principal_aad_check = true
    }
  }
  # ManagedIdentity sets principal_type=ServicePrincipal and uses stable map
  # keys even when both the vault ID and the new UAMI principal are unknown.
  depends_on = [module.vault]
}

module "vault_diagnostics" {
  source = "../DiagnosticSettings"
  diagnostic_settings = var.diagnostics == null ? {} : (var.diagnostics.vault ? {
    vault = {
      name                       = var.diagnostics.vault_name
      target_resource_id         = module.vault.key_vault_id
      log_analytics_workspace_id = var.diagnostics.log_analytics_workspace_id
      logs                       = var.diagnostics.vault_log_category_group == null ? ["AuditEvent"] : []
      log_groups                 = var.diagnostics.vault_log_category_group == null ? [] : [var.diagnostics.vault_log_category_group]
      metrics                    = ["AllMetrics"]
      # Keep Key Vault logs in AzureDiagnostics, including category groups.
      log_analytics_destination_type = null
    }
  } : {})
}

resource "azurerm_public_ip" "this" {
  count = var.public_ip == null ? 0 : 1

  name                = var.public_ip.name
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  ip_version          = "IPv4"
  sku                 = "Standard"
  sku_tier            = "Regional"
  zones               = var.public_ip.availability_zones
  tags                = merge(var.tags, var.public_ip.tags)
}

module "gateway" {
  source = "../ApplicationGatewayManaged"
  count  = var.gateway == null ? 0 : 1

  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  workload             = var.workload
  location             = var.location
  resource_group_name  = var.resource_group_name
  tags                 = var.tags
  identity_id          = module.identity.id
  configuration        = var.gateway
  # Object presence is known even while the reservation's ID is unknown.
  existing_public_ip = var.public_ip == null ? null : {
    id       = azurerm_public_ip.this[0].id
    sku_tier = azurerm_public_ip.this[0].sku_tier
  }
  diagnostics = var.diagnostics == null ? null : (var.diagnostics.gateway ? {
    log_analytics_workspace_id = var.diagnostics.log_analytics_workspace_id
    name                       = var.diagnostics.gateway_name
  } : null)

  # Includes the PE/DNS and the entire identity module, including its grant.
  # Ordering does not replace RBAC propagation or network/DNS reachability.
  depends_on = [module.vault, module.identity]
}
