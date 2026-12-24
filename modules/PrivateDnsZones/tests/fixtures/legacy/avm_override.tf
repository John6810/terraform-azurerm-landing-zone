# Keep the upgrade baseline reproducible even though the historical range allows 0.24.
module "private_dns_zones" {
  source  = "Azure/avm-ptn-network-private-link-private-dns-zones/azurerm"
  version = "0.23.3"
}
