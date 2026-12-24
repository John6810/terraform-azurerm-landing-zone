# Only simulated provider reads and plans. No secret value is an output.
mock_provider "azurerm" {
  mock_resource "azurerm_virtual_wan" {
    override_during = plan
    defaults        = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualWans/wan" }
  }
  mock_resource "azurerm_virtual_hub" {
    override_during = plan
    defaults        = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub", default_route_table_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default" }
  }
  mock_resource "azurerm_vpn_site" {
    override_during = plan
    defaults        = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnSites/site", link = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnSites/site/vpnSiteLinks/link" } }
  }
  mock_data "azurerm_key_vault_secret" {
    defaults = { value = "offline-mock-only-do-not-log" }
  }
}
variables {
  name                = "vwan-test"
  location            = "germanywestcentral"
  resource_group_name = "rg-vwan-test"
  virtual_hubs = {
    "hub" : {
      "address_prefix" : "10.20.0.0/23",
      "vpn_gateway" : {
        "scale_unit" : 1
      }
    }
  }
  vpn_sites = {
    "site-a" : {
      "virtual_hub_key" : "hub",
      "address_cidrs" : [
        "10.40.0.0/24"
      ],
      "links" : [
        {
          "name" : "primary",
          "ip_address" : "192.0.2.10",
          "bgp" : {
            "asn" : 65010,
            "peering_address" : "10.40.0.1"
          }
        },
        {
          "name" : "backup",
          "ip_address" : "192.0.2.11",
          "bgp" : {
            "asn" : 65010,
            "peering_address" : "10.40.0.2"
          }
        }
      ]
    },
    "site-b" : {
      "virtual_hub_key" : "hub",
      "address_cidrs" : [
        "10.40.0.0/24"
      ],
      "links" : [
        {
          "name" : "primary",
          "ip_address" : "192.0.2.10",
          "bgp" : {
            "asn" : 65010,
            "peering_address" : "10.40.0.1"
          }
        },
        {
          "name" : "backup",
          "ip_address" : "192.0.2.11",
          "bgp" : {
            "asn" : 65010,
            "peering_address" : "10.40.0.2"
          }
        }
      ]
    }
  }
}
run "empty_maps" {
  command = plan
  variables {
    vpn_connections = {}
    vpn_sites       = {}
    virtual_hubs    = {}
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 0
    error_message = "No Key Vault reads are allowed without a reference."
  }
  assert {
    condition     = length(azurerm_vpn_gateway_connection.connections) == 0
    error_message = "Empty maps must create no VPN connection."
  }
}

run "default_no_connections" {
  command = plan

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 0
    error_message = "No Key Vault reads are allowed without a reference."
  }
}

run "legacy_explicit_key" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key" : sha256("offline-existing-psk")
          },
          {
            "name" : "backup"
          }
        ]
      }
    }
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 0
    error_message = "No Key Vault reads are allowed without a reference."
  }
  assert {
    condition     = nonsensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key == var.vpn_connections["branch-a"].vpn_links[0].shared_key) && issensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key)
    error_message = "Existing explicit PSKs must reach the same link and remain sensitive."
  }
  assert {
    condition     = azurerm_vpn_gateway_connection.connections["branch-a"].name == "vwan-test-conn-branch-a"
    error_message = "Historical connection keys and names must remain unchanged."
  }
}

run "legacy_omitted_key" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            }
          },
          {
            "name" : "backup"
          }
        ]
      }
    }
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 0
    error_message = "No Key Vault reads are allowed without a reference."
  }
  assert {
    condition     = var.vpn_connections["branch-a"].vpn_links[0].shared_key == null && var.vpn_connections["branch-a"].vpn_links[0].shared_key_key_vault_secret == null
    error_message = "Omitting both sources must retain the historical provider-managed key path."
  }
}

run "explicit_null_reference" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key_key_vault_secret" : null
          },
          {
            "name" : "backup"
          }
        ]
      }
    }
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 0
    error_message = "No Key Vault reads are allowed without a reference."
  }
}

run "pinned_reference" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          },
          {
            "name" : "backup"
          }
        ]
      }
    }
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 1
    error_message = "One referenced link must produce exactly one selected-secret read."
  }
  assert {
    condition     = nonsensitive(data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].key_vault_id == var.vpn_connections["branch-a"].vpn_links[0].shared_key_key_vault_secret.key_vault_id && data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].name == "vpn-branch-a-primary" && data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].version == "11111111111111111111111111111111")
    error_message = "The read must retain the requested vault, secret name and exact version."
  }
  assert {
    condition     = nonsensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key == data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].value) && issensitive(data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].value) && issensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key)
    error_message = "The selected sensitive value must reach its intended link without declassification."
  }
  assert {
    condition     = nonsensitive([for l in azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link : l.name] == ["primary", "backup"])
    error_message = "VPN link order must stay unchanged."
  }
  assert {
    condition     = length(azurerm_vpn_gateway_connection.connections["branch-a"].routing) == 1 && nonsensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].ipsec_policy[0].dh_group == "DHGroup14")
    error_message = "Existing routing and IPsec settings must remain present."
  }
}

run "unselected_version_keeps_pin" {
  command = plan
  # Simulate a newer default/latest version. The explicitly configured version
  # must take precedence over mock defaults, so no versionless read is possible.
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"]
    values = {
      version = "22222222222222222222222222222222"
      value   = "offline-mock-only-do-not-log"
    }
  }
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          },
          {
            "name" : "backup"
          }
        ]
      }
    }
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 1
    error_message = "One referenced link must produce exactly one selected-secret read."
  }
  assert {
    condition     = nonsensitive(data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].key_vault_id == var.vpn_connections["branch-a"].vpn_links[0].shared_key_key_vault_secret.key_vault_id && data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].name == "vpn-branch-a-primary" && data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].version == "11111111111111111111111111111111")
    error_message = "The read must retain the requested vault, secret name and exact version."
  }
  assert {
    condition     = nonsensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key == data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].value) && issensitive(data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].value) && issensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key)
    error_message = "The selected sensitive value must reach its intended link without declassification."
  }
  assert {
    condition     = nonsensitive([for l in azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link : l.name] == ["primary", "backup"])
    error_message = "VPN link order must stay unchanged."
  }
  assert {
    condition     = length(azurerm_vpn_gateway_connection.connections["branch-a"].routing) == 1 && nonsensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].ipsec_policy[0].dh_group == "DHGroup14")
    error_message = "Existing routing and IPsec settings must remain present."
  }
}

run "explicit_version_rotation" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "22222222222222222222222222222222"
            }
          },
          {
            "name" : "backup"
          }
        ]
      }
    }
  }
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"]
    values = { value = "offline-rotated-mock-only" }
  }
  assert {
    condition     = nonsensitive(data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].version == "22222222222222222222222222222222")
    error_message = "Rotation must result from explicitly changing the selected version."
  }
  assert {
    condition     = nonsensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key == data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"].value) && issensitive(azurerm_vpn_gateway_connection.connections["branch-a"].vpn_link[0].shared_key)
    error_message = "A selected version change must still use the sensitive data source value."
  }
}

run "multiple_connections_and_links" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          },
          {
            "name" : "backup",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-backup",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      },
      "branch-b" : {
        "vpn_site_key" : "site-b",
        "virtual_hub_key" : "hub",
        "internet_security_enabled" : false,
        "routing" : {
          "associated_route_table" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/custom",
          "propagated_route_tables" : {
            "route_table_ids" : [
              "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/virtualHubs/hub/hubRouteTables/default"
            ],
            "labels" : [
              "default",
              "branch"
            ]
          }
        },
        "vpn_links" : [
          {
            "name" : "primary",
            "bandwidth_mbps" : 150,
            "bgp_enabled" : true,
            "route_weight" : 5,
            "connection_mode" : "InitiatorOnly",
            "protocol" : "IKEv2",
            "ratelimit_enabled" : true,
            "local_azure_ip_address_enabled" : false,
            "policy_based_traffic_selector_enabled" : false,
            "custom_bgp_address" : [
              {
                "ip_address" : "169.254.21.1",
                "ip_configuration_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-vwan-test/providers/Microsoft.Network/vpnGateways/gateway/ipConfigurations/instance0"
              }
            ],
            "ipsec_policy" : {
              "dh_group" : "DHGroup14",
              "ike_encryption_algorithm" : "AES256",
              "ike_integrity_algorithm" : "SHA256",
              "encryption_algorithm" : "AES256",
              "integrity_algorithm" : "SHA256",
              "pfs_group" : "PFS14",
              "sa_data_size_kb" : 102400000,
              "sa_lifetime_sec" : 3600
            },
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-b-primary",
              "version" : "33333333333333333333333333333333"
            }
          },
          {
            "name" : "backup",
            "shared_key" : sha256("offline-existing-psk")
          }
        ]
      }
    }
  }
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"]
    values = { value = "offline-distinct-link-0" }
  }
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",1]"]
    values = { value = "offline-distinct-link-1" }
  }
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-b\",0]"]
    values = { value = "offline-distinct-link-2" }
  }

  assert {
    condition     = length(data.azurerm_key_vault_secret.vpn_shared_keys) == 3 && length(azurerm_vpn_gateway_connection.connections) == 2
    error_message = "Only the three referenced links in two connections may read Key Vault."
  }
  assert {
    condition     = alltrue([for key, ref in local.vpn_secret_references : nonsensitive(data.azurerm_key_vault_secret.vpn_shared_keys[key].name == ref.name && data.azurerm_key_vault_secret.vpn_shared_keys[key].version == ref.version && azurerm_vpn_gateway_connection.connections[jsondecode(key)[0]].vpn_link[jsondecode(key)[1]].shared_key == data.azurerm_key_vault_secret.vpn_shared_keys[key].value)])
    error_message = "Every stable connection/index key must connect its requested secret version to the right VPN link."
  }
  assert {
    condition     = nonsensitive(azurerm_vpn_gateway_connection.connections["branch-b"].vpn_link[1].shared_key == var.vpn_connections["branch-b"].vpn_links[1].shared_key)
    error_message = "An explicit legacy key must remain independent of neighboring Key Vault references."
  }
}

run "reject_invalid_vault_url" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "https://kv-vpn-test.vault.azure.net/",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_invalid_vault_resource" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test/secrets/vpn-psk",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_invalid_subscription_id" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/not-a-guid/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_null_vault" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : null,
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_invalid_secret_name" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "bad/name",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_empty_secret_name" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_null_secret_name" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : null,
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_latest_version" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "latest"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_empty_version" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : ""
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_null_version" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : null
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_nonhex_version" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_versionless_secret_id" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "https://kv-vpn-test.vault.azure.net/secrets/vpn-psk"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_double_source" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            },
            "shared_key" : sha256("offline-existing-psk")
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_empty_reference" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : null,
              "name" : null,
              "version" : null
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_empty_secret_value" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"]
    values = { value = "" }
  }
  expect_failures = [data.azurerm_key_vault_secret.vpn_shared_keys]
}

run "reject_invalid_vault_name" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv--vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }

  expect_failures = [var.vpn_connections]
}

run "reject_short_secret_value" {
  command = plan
  variables {
    vpn_connections = {
      "branch-a" : {
        "vpn_site_key" : "site-a",
        "virtual_hub_key" : "hub",
        "vpn_links" : [
          {
            "name" : "primary",
            "shared_key_key_vault_secret" : {
              "key_vault_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-secrets/providers/Microsoft.KeyVault/vaults/kv-vpn-test",
              "name" : "vpn-branch-a-primary",
              "version" : "11111111111111111111111111111111"
            }
          }
        ]
      }
    }
  }
  override_data {
    target = data.azurerm_key_vault_secret.vpn_shared_keys["[\"branch-a\",0]"]
    values = { value = "short" }
  }
  expect_failures = [data.azurerm_key_vault_secret.vpn_shared_keys]
}
