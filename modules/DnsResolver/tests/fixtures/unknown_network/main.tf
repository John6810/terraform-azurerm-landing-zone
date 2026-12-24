# terraform_data.output remains unknown in a fresh plan. This exercises deferred
# validation of caller-created network IDs without any Azure network resource.
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm" }
    azapi   = { source = "Azure/azapi" }
    time    = { source = "hashicorp/time" }
  }
}

resource "terraform_data" "network" {
  input = {
    vnet    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared"
    primary = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound"
    extra   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static"
  }
}

module "resolver" {
  # checkov:skip=CKV_TF_1: Plan-only local fixture adds no external dependency; the nested Naming registry pin is already baselined. Scan the production module independently.
  source = "../../.."

  name                = "dnspr-net-prod-gwc"
  location            = "germanywestcentral"
  resource_group_name = "rg-dns"
  virtual_network_id  = terraform_data.network.output.vnet
  inbound_subnet_id   = terraform_data.network.output.primary
  outbound_subnet_id  = null
  inbound_private_ip  = null
  query_logging       = null

  additional_inbound_endpoints = {
    static = {
      name               = "in-dnspr-net-prod-gwc-static"
      subnet_id          = terraform_data.network.output.extra
      private_ip_address = "10.64.204.132"
    }
  }
}

output "additional_ids" {
  value = module.resolver.additional_inbound_endpoint_ids
}

output "additional_ips" {
  value = module.resolver.additional_inbound_endpoint_ips
}

output "outbound_id" {
  value = module.resolver.outbound_endpoint_id
}
