# Owns the API Management service only. APIs, policies, private endpoints,
# DNS, diagnostics and network foundations are composed separately by callers.
module "naming" {
  source   = "../Naming"
  for_each = var.name == null ? toset(["this"]) : toset([])

  subscription_acronym = var.subscription_acronym
  environment          = var.environment
  region_code          = var.region_code
  workload             = var.workload
}

locals {
  name        = var.name != null ? var.name : module.naming["this"].result.api_management.name
  classic_sku = can(regex("^(Developer|Basic|Standard|Premium)_", var.sku_name))
}

resource "azurerm_api_management" "this" {
  # checkov:skip=CKV_AZURE_174: Azure requires public access at service creation. The caller closes it after a separately owned approved PE; false is exposed and update-only behavior is tested. See README staged private adoption.
  name                = local.name
  resource_group_name = var.resource_group_name
  location            = var.location
  publisher_name      = var.publisher_name
  publisher_email     = var.publisher_email
  sku_name            = var.sku_name
  tags                = var.tags

  public_network_access_enabled = var.public_network_access_enabled
  virtual_network_type          = var.virtual_network_type
  public_ip_address_id          = var.public_ip_address_id
  zones                         = var.zones
  notification_sender_email     = var.notification_sender_email
  client_certificate_enabled    = var.client_certificate_enabled
  min_api_version               = var.min_api_version

  dynamic "virtual_network_configuration" {
    for_each = var.virtual_network_configuration == null ? [] : [var.virtual_network_configuration]
    content {
      subnet_id = virtual_network_configuration.value.subnet_id
    }
  }

  dynamic "identity" {
    for_each = var.identity == null ? [] : [var.identity]
    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  # The provider rejects tenant_access on V2/Consumption even when disabled.
  # Disable legacy direct management access only on the supporting classic tiers.
  # ARM management does not require it. Never export its shared access keys.
  dynamic "tenant_access" {
    for_each = local.classic_sku ? [true] : []
    content {
      enabled = false
    }
  }

}
