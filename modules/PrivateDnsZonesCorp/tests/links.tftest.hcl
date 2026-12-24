mock_provider "azurerm" {}
mock_provider "time" {}

variables {
  resource_group_name = "rg-dns-example"
  zones               = ["corp.example.com", "apps.example.com"]
  virtual_network_links = {
    hub   = { virtual_network_resource_id = "/subscriptions/00000000-0000-4000-8000-000000000001/resourceGroups/rg-net-example/providers/Microsoft.Network/virtualNetworks/hub" }
    spoke = { virtual_network_resource_id = "/subscriptions/00000000-0000-4000-8000-000000000001/resourceGroups/rg-net-example/providers/Microsoft.Network/virtualNetworks/spoke" }
  }
}

override_resource {
  target          = azurerm_private_dns_zone.this["corp.example.com"]
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-4000-8000-000000000001/resourceGroups/rg-dns-example/providers/Microsoft.Network/privateDnsZones/corp.example.com"
  }
}

override_resource {
  target          = azurerm_private_dns_zone.this["apps.example.com"]
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-4000-8000-000000000001/resourceGroups/rg-dns-example/providers/Microsoft.Network/privateDnsZones/apps.example.com"
  }
}

run "links_keep_their_addresses_and_parent_zones" {
  command = plan

  assert {
    condition = toset(keys(azurerm_private_dns_zone_virtual_network_link.this)) == toset([
      "corp.example.com-hub", "corp.example.com-spoke", "apps.example.com-hub", "apps.example.com-spoke"
    ])
    error_message = "Expected one instance at the existing address for each zone and VNet."
  }

  assert {
    condition = alltrue(flatten([
      for zone in var.zones : [
        for name, vnet in var.virtual_network_links : (
          azurerm_private_dns_zone_virtual_network_link.this["${zone}-${name}"].private_dns_zone_id == output.zone_ids[zone] &&
          azurerm_private_dns_zone_virtual_network_link.this["${zone}-${name}"].name == "link-${name}" &&
          azurerm_private_dns_zone_virtual_network_link.this["${zone}-${name}"].virtual_network_id == vnet.virtual_network_resource_id &&
          !azurerm_private_dns_zone_virtual_network_link.this["${zone}-${name}"].registration_enabled
        )
      ]
    ]))
    error_message = "Each link must retain its zone, Azure name, VNet and default registration setting."
  }
}

run "explicit_registration" {
  command = plan
  variables {
    zones = ["corp.example.com"]
    virtual_network_links = {
      spoke = {
        virtual_network_resource_id = "/subscriptions/00000000-0000-4000-8000-000000000001/resourceGroups/rg-net-example/providers/Microsoft.Network/virtualNetworks/spoke"
        registration_enabled        = true
      }
    }
  }

  assert {
    condition     = azurerm_private_dns_zone_virtual_network_link.this["corp.example.com-spoke"].registration_enabled
    error_message = "An explicit request for VM auto-registration must reach the VNet link."
  }
}
