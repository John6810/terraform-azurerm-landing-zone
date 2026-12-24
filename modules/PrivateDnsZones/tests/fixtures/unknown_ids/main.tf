resource "terraform_data" "vnet" {
  input = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-network/providers/Microsoft.Network/virtualNetworks/vnet-nva"
}

module "test" {
  source = "../../.."

  location            = "westeurope"
  resource_group_name = "rg-test-dns"
  resource_group_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-dns"
  additional_virtual_network_links = {
    azure_key_vault = {
      nva = {
        virtual_network_resource_id = terraform_data.vnet.output
        resolution_policy           = "NxDomainRedirect"
      }
    }
  }
}
