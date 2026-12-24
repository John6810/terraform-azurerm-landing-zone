# Plan-only fixtures. The JSON contract check also compares complete PE plans
# across phases; no real state or Azure request is involved.
mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}
variables {
  location            = "germanywestcentral"
  resource_group_name = "rg-pe"
  subnet_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet/subnets/pe"
}

run "dns_legacy_default" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "name" : "connectivity",
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        }
      },
      "policy" : {
        "name" : "pe-policy",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data/providers/Microsoft.Storage/storageAccounts/sttest",
        "subresource_names" : [
          "blob"
        ]
      }
    }
  }
  assert {
    condition     = length(azurerm_private_endpoint.this) == 2 && azurerm_private_endpoint.this["kv"].name == "pe-kv-net-prod-gwc-edge" && azurerm_private_endpoint.this["kv"].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "PE keys, names and target service must remain stable across DNS ownership phases."
  }
  assert {
    condition     = length(azapi_resource.private_dns_zone_group) == 0 && length(azurerm_private_endpoint.this["kv"].private_dns_zone_group) == 1
    error_message = "Only the selected DNS owner may declare the group; null must create the PE alone."
  }
  assert {
    condition     = output.private_dns_zone_group_ids == {}
    error_message = "No managed child IDs may be reported outside Terraform ownership with a configured group."
  }
}

run "dns_legacy_false" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "name" : "connectivity",
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        },
        "manage_private_dns_zone_group" : false
      },
      "policy" : {
        "name" : "pe-policy",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data/providers/Microsoft.Storage/storageAccounts/sttest",
        "subresource_names" : [
          "blob"
        ]
      }
    }
  }
  assert {
    condition     = length(azurerm_private_endpoint.this) == 2 && azurerm_private_endpoint.this["kv"].name == "pe-kv-net-prod-gwc-edge" && azurerm_private_endpoint.this["kv"].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "PE keys, names and target service must remain stable across DNS ownership phases."
  }
  assert {
    condition     = length(azapi_resource.private_dns_zone_group) == 0 && length(azurerm_private_endpoint.this["kv"].private_dns_zone_group) == 1
    error_message = "Only the selected DNS owner may declare the group; null must create the PE alone."
  }
  assert {
    condition     = output.private_dns_zone_group_ids == {}
    error_message = "No managed child IDs may be reported outside Terraform ownership with a configured group."
  }
}

run "dns_legacy_null_flag" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "name" : "connectivity",
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        },
        "manage_private_dns_zone_group" : null
      },
      "policy" : {
        "name" : "pe-policy",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data/providers/Microsoft.Storage/storageAccounts/sttest",
        "subresource_names" : [
          "blob"
        ]
      }
    }
  }
  assert {
    condition     = length(azurerm_private_endpoint.this) == 2 && azurerm_private_endpoint.this["kv"].name == "pe-kv-net-prod-gwc-edge" && azurerm_private_endpoint.this["kv"].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "PE keys, names and target service must remain stable across DNS ownership phases."
  }
  assert {
    condition     = length(azapi_resource.private_dns_zone_group) == 0 && length(azurerm_private_endpoint.this["kv"].private_dns_zone_group) == 1
    error_message = "Only the selected DNS owner may declare the group; null must create the PE alone."
  }
  assert {
    condition     = output.private_dns_zone_group_ids == {}
    error_message = "No managed child IDs may be reported outside Terraform ownership with a configured group."
  }
}

run "dns_terraform_null" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : null,
        "manage_private_dns_zone_group" : true
      },
      "policy" : {
        "name" : "pe-policy",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data/providers/Microsoft.Storage/storageAccounts/sttest",
        "subresource_names" : [
          "blob"
        ]
      }
    }
  }
  assert {
    condition     = length(azurerm_private_endpoint.this) == 2 && azurerm_private_endpoint.this["kv"].name == "pe-kv-net-prod-gwc-edge" && azurerm_private_endpoint.this["kv"].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "PE keys, names and target service must remain stable across DNS ownership phases."
  }
  assert {
    condition     = length(azapi_resource.private_dns_zone_group) == 0 && length(azurerm_private_endpoint.this["kv"].private_dns_zone_group) == 0
    error_message = "Only the selected DNS owner may declare the group; null must create the PE alone."
  }
  assert {
    condition     = output.private_dns_zone_group_ids == {}
    error_message = "No managed child IDs may be reported outside Terraform ownership with a configured group."
  }
}

run "dns_terraform_group" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "name" : "connectivity",
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        },
        "manage_private_dns_zone_group" : true
      },
      "policy" : {
        "name" : "pe-policy",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data/providers/Microsoft.Storage/storageAccounts/sttest",
        "subresource_names" : [
          "blob"
        ]
      }
    }
  }
  assert {
    condition     = length(azurerm_private_endpoint.this) == 2 && azurerm_private_endpoint.this["kv"].name == "pe-kv-net-prod-gwc-edge" && azurerm_private_endpoint.this["kv"].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "PE keys, names and target service must remain stable across DNS ownership phases."
  }
  assert {
    condition     = length(azapi_resource.private_dns_zone_group) == 1 && length(azurerm_private_endpoint.this["kv"].private_dns_zone_group) == 0
    error_message = "Only the selected DNS owner may declare the group; null must create the PE alone."
  }
  assert {
    condition     = azapi_resource.private_dns_zone_group["kv"].type == "Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01" && azapi_resource.private_dns_zone_group["kv"].name == "connectivity" && azapi_resource.private_dns_zone_group["kv"].body.properties.privateDnsZoneConfigs[0].name == "privatelink.vaultcore.azure.net" && azapi_resource.private_dns_zone_group["kv"].body.properties.privateDnsZoneConfigs[0].properties.privateDnsZoneId == var.private_endpoints.kv.private_dns_zone_group.private_dns_zone_ids[0] && keys(output.private_dns_zone_group_ids) == ["kv"]
    error_message = "The keyed child must retain the group name, zone-name config and caller zone ID."
  }
}

run "dns_terraform_updated_zones" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "name" : "connectivity",
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns-new/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        },
        "manage_private_dns_zone_group" : true
      },
      "policy" : {
        "name" : "pe-policy",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-data/providers/Microsoft.Storage/storageAccounts/sttest",
        "subresource_names" : [
          "blob"
        ]
      }
    }
  }
  assert {
    condition     = length(azurerm_private_endpoint.this) == 2 && azurerm_private_endpoint.this["kv"].name == "pe-kv-net-prod-gwc-edge" && azurerm_private_endpoint.this["kv"].private_service_connection[0].subresource_names == tolist(["vault"])
    error_message = "PE keys, names and target service must remain stable across DNS ownership phases."
  }
  assert {
    condition     = length(azapi_resource.private_dns_zone_group) == 1 && length(azurerm_private_endpoint.this["kv"].private_dns_zone_group) == 0
    error_message = "Only the selected DNS owner may declare the group; null must create the PE alone."
  }
  assert {
    condition     = azapi_resource.private_dns_zone_group["kv"].type == "Microsoft.Network/privateEndpoints/privateDnsZoneGroups@2024-05-01" && azapi_resource.private_dns_zone_group["kv"].name == "connectivity" && azapi_resource.private_dns_zone_group["kv"].body.properties.privateDnsZoneConfigs[0].name == "privatelink.vaultcore.azure.net" && azapi_resource.private_dns_zone_group["kv"].body.properties.privateDnsZoneConfigs[0].properties.privateDnsZoneId == var.private_endpoints.kv.private_dns_zone_group.private_dns_zone_ids[0] && keys(output.private_dns_zone_group_ids) == ["kv"]
    error_message = "The keyed child must retain the group name, zone-name config and caller zone ID."
  }
}

run "dns_reject_empty_zones" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "private_dns_zone_ids" : []
        },
        "manage_private_dns_zone_group" : true
      }
    }
  }
  expect_failures = [var.private_endpoints]
}

run "dns_reject_invalid_zone" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "private_dns_zone_ids" : [
            "invalid"
          ]
        },
        "manage_private_dns_zone_group" : true
      }
    }
  }
  expect_failures = [var.private_endpoints]
}

run "dns_reject_duplicate_zone_name" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net",
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns-new/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        },
        "manage_private_dns_zone_group" : true
      }
    }
  }
  expect_failures = [var.private_endpoints]
}

run "dns_reject_blank_group_name" {
  command = plan
  variables {
    private_endpoints = {
      "kv" : {
        "name" : "pe-kv-net-prod-gwc-edge",
        "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo/providers/Microsoft.KeyVault/vaults/kv-net-prod-gwc-edge",
        "subresource_names" : [
          "vault"
        ],
        "private_ip_address" : "10.0.0.12",
        "custom_network_interface_name" : "nic-pe-kv-net",
        "private_dns_zone_group" : {
          "name" : " ",
          "private_dns_zone_ids" : [
            "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
          ]
        },
        "manage_private_dns_zone_group" : true
      }
    }
  }
  expect_failures = [var.private_endpoints]
}
