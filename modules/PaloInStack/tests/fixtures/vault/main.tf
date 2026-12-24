terraform {
  required_version = ">= 1.12.0"
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = "~> 5.0" }
    azuread = { source = "hashicorp/azuread", version = "~> 3.8" }
    azapi   = { source = "Azure/azapi", version = "~> 2.0" }
    time    = { source = "hashicorp/time", version = ">= 0.9.0" }
    random  = { source = "hashicorp/random", version = ">= 3.0" }
  }
}

locals { inputs = jsondecode(file("${path.module}/../platform.json")).components.vault }
module "subject" {
  source                           = "../../../../KeyVaultStack"
  subscription_acronym             = local.inputs.subscription_acronym
  environment                      = local.inputs.environment
  region_code                      = local.inputs.region_code
  location                         = local.inputs.location
  resource_group_name              = local.inputs.resource_group_name
  workload                         = local.inputs.workload
  tenant_id                        = local.inputs.tenant_id
  kv_name                          = local.inputs.kv_name
  sku_name                         = local.inputs.sku_name
  enable_rbac                      = local.inputs.enable_rbac
  assign_rbac_to_current_user      = local.inputs.assign_rbac_to_current_user
  purge_protection_enabled         = local.inputs.purge_protection_enabled
  soft_delete_retention_days       = local.inputs.soft_delete_retention_days
  public_network_access_enabled    = local.inputs.public_network_access_enabled
  enabled_for_disk_encryption      = local.inputs.enabled_for_disk_encryption
  enabled_for_deployment           = local.inputs.enabled_for_deployment
  enabled_for_template_deployment  = local.inputs.enabled_for_template_deployment
  network_acls                     = local.inputs.network_acls
  subnet_id                        = local.inputs.subnet_id
  pe_custom_network_interface_name = local.inputs.pe_custom_network_interface_name
  private_dns_zone_ids             = local.inputs.private_dns_zone_ids
  tags                             = local.inputs.tags
}
