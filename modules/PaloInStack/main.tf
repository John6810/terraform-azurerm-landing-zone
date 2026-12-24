# This is a composition only. Keep these four foundation module addresses
# unindexed so existing state addresses need only the documented prefix.
data "azurerm_client_config" "current" {}

locals {
  # Derive the ID from the SAME explicit name/RG and inherited provider used by
  # module.vault. It is known before creation, unlike its computed ID output.
  # Existing child modules gate key grants/password storage on ID != null;
  # a known ID keeps their for_each/count planifiable for a fresh private stack.
  # Explicit complete-module dependencies below enforce actual creation order.
  vault_id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${var.resource_group_name}/providers/Microsoft.KeyVault/vaults/${var.vault.name}"
}

module "vault" {
  source = "../KeyVaultStack"

  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  location             = var.location
  resource_group_name  = var.resource_group_name
  tenant_id            = var.tenant_id
  workload             = var.vault.workload
  kv_name              = var.vault.name
  kv_suffix            = var.vault.kv_suffix
  sku_name             = var.vault.sku_name

  enable_rbac                      = true
  assign_rbac_to_current_user      = false
  kv_admin_group_object_id         = null
  public_network_access_enabled    = false
  purge_protection_enabled         = true
  soft_delete_retention_days       = var.vault.soft_delete_retention_days
  enabled_for_disk_encryption      = false
  enabled_for_deployment           = false
  enabled_for_template_deployment  = false
  network_acls                     = var.vault.network_acls
  subnet_id                        = var.vault.subnet_id
  private_dns_zone_ids             = var.vault.private_dns_zone_ids
  pe_private_ip_address            = var.vault.pe_private_ip_address
  pe_custom_network_interface_name = var.vault.pe_custom_network_interface_name
  tags                             = merge(var.tags, var.vault.tags)
}

module "access" {
  source = "../RbacAssignments"
  identity_assignments = {
    in_keys = {
      scope                            = local.vault_id
      principal_id                     = var.deployer_object_id
      principal_type                   = "ServicePrincipal"
      role_definition_id_or_name       = "Key Vault Crypto Officer"
      skip_service_principal_aad_check = true
      description                      = var.access_descriptions.in_keys
    }
    in_secrets = {
      scope                            = local.vault_id
      principal_id                     = var.deployer_object_id
      principal_type                   = "ServicePrincipal"
      role_definition_id_or_name       = "Key Vault Secrets Officer"
      skip_service_principal_aad_check = true
      description                      = var.access_descriptions.in_secrets
    }
  }
  depends_on = [module.vault]
}

module "key" {
  source = "../KeyVault-Key"
  keys = {
    disk = {
      name                        = var.key.name
      key_vault_id                = local.vault_id
      key_type                    = "RSA"
      key_size                    = 2048
      key_opts                    = var.key.key_opts
      expiration_date             = var.key.expiration_date
      not_before_date             = var.key.not_before_date
      rotation_manages_expiration = true
      rotation_policy             = var.key.rotation_policy
      tags                        = var.key.tags
    }
  }
  tags       = var.tags
  depends_on = [module.vault, module.access]
}

module "des" {
  source = "../DiskEncryptionSet"

  name                       = var.des.name
  subscription_acronym       = var.subscription_acronym
  environment                = var.environment
  region_code                = var.region_code
  workload                   = var.des.workload
  location                   = var.location
  resource_group_name        = var.resource_group_name
  key_vault_id               = local.vault_id
  key_vault_key_id           = module.key.versionless_ids["disk"]
  identity_type              = "SystemAssigned"
  user_assigned_identity_ids = []
  encryption_type            = "EncryptionAtRestWithCustomerKey"
  auto_key_rotation_enabled  = true
  tags                       = merge(var.tags, var.des.tags)
  depends_on                 = [module.key]
}

module "appliances" {
  source = "../PaloCluster"
  count  = var.deploy_appliances && var.appliances != null ? 1 : 0

  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  location             = var.location
  resource_group_name  = var.resource_group_name
  workload             = var.appliances.workload

  enable_disk_encryption          = false
  external_disk_encryption_set_id = module.des.id
  admin_password_key_vault_id     = local.vault_id
  create_internal_load_balancer   = false
  ilb_frontend_ip                 = null
  subnet_mgmt_id                  = var.appliances.subnet_mgmt_id
  subnet_untrust_id               = var.appliances.subnet_untrust_id
  subnet_trust_id                 = var.appliances.subnet_trust_id
  firewalls                       = var.appliances.firewalls
  vm_size                         = var.appliances.vm_size
  vm_image                        = var.appliances.vm_image
  panos_version                   = var.appliances.panos_version
  accept_marketplace_agreement    = var.appliances.accept_marketplace_agreement
  admin_username                  = var.appliances.admin_username
  admin_ssh_public_key            = var.appliances.admin_ssh_public_key
  os_disk_storage_account_type    = var.appliances.os_disk_storage_account_type
  os_disk_size_gb                 = var.appliances.os_disk_size_gb
  encryption_at_host_enabled      = var.appliances.encryption_at_host_enabled
  accelerated_networking          = var.appliances.accelerated_networking
  enable_boot_diagnostics         = var.appliances.enable_boot_diagnostics
  boot_diagnostics_storage_uri    = var.appliances.boot_diagnostics_storage_uri
  external_load_balancer          = var.appliances.external_load_balancer
  tags                            = merge(var.tags, var.appliances.tags)

  # Includes the DES's key_access grant, not just its ARM resource. access
  # includes Secrets Officer before the initial password can be stored.
  depends_on = [module.des, module.access]
}
