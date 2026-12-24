# Offline contract tests. Every provider is mocked, including the simulated
# apply that seeds an ephemeral test state. No Azure deployment or real state.

mock_provider "azurerm" {}
mock_provider "time" {
  mock_resource "time_static" {
    defaults = { id = "2026-10-23T00:00:00Z", rfc3339 = "2026-10-23T00:00:00Z" }
  }
}

# The AVM ptn module pulls in the `regions` submodule, which reads
# data.azapi_client_config + azapi_resource_action.locations. Mock azapi
# with a concrete subscription_id so the regions data source builds a
# valid "/subscriptions/<id>" resource_id (a real azapi provider returns
# an empty subscription_id in CI, breaking the plan).
mock_provider "azapi" {
  # Opaque mock IDs allow simulated state creation. The Key Vault parent
  # relationship is checked against the AVM output, never a reconstructed ID.
  mock_resource "azapi_resource" {
    defaults = {
      id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-dns/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
      output = { name = "mock-zone-name" }
    }
  }
  mock_data "azapi_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000000"
    }
  }
}

# The regions submodule transforms the live ARM "locations" API response
# (data.azapi_resource_action.locations). A mocked azapi returns a null
# output, so supply a concrete minimal locations payload (West Europe) for
# every run. Shape matches what regions/locals.live_data.tf consumes.
override_data {
  target = module.private_dns_zones.module.regions.data.azapi_resource_action.locations[0]
  values = {
    output = {
      value = [
        {
          name        = "westeurope"
          displayName = "West Europe"
          availabilityZoneMappings = [
            { logicalZone = "1", physicalZone = "westeurope-az1" },
            { logicalZone = "2", physicalZone = "westeurope-az2" },
            { logicalZone = "3", physicalZone = "westeurope-az3" },
          ]
          metadata = {
            geography      = "Europe"
            geographyGroup = "Europe"
            regionCategory = "Recommended"
            regionType     = "Physical"
            pairedRegion   = [{ name = "northeurope" }]
          }
        }
      ]
    }
  }
}

variables {
  location            = "westeurope"
  resource_group_name = "rg-con-prod-weu-dns"
  resource_group_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-dns"
  virtual_network_links = {
    shared = {
      virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-hub"
      resolution_policy           = "NxDomainRedirect"
    }
  }
}

# The frozen wrapper uses AVM 0.23.3 for the pre-upgrade catalogue.
run "legacy_plan" {
  command = plan
  module { source = "./tests/fixtures/legacy" }
}

run "seed_legacy_catalogue" {
  command   = apply
  state_key = "avm_upgrade"
  module { source = "./tests/fixtures/legacy" }
}

run "upgrade_catalogue" {
  command   = plan
  state_key = "avm_upgrade"
}

run "default_plan" {
  command = plan
  assert {
    condition     = length(azapi_resource.additional_virtual_network_link) == 0
    error_message = "The default must not create any additional link."
  }
}

run "explicit_empty_plan" {
  command = plan
  variables { additional_virtual_network_links = {} }
}

run "explicit_null_plan" {
  command = plan
  variables { additional_virtual_network_links = null }
}

run "seed_existing_shared" {
  command = apply
}

run "existing_noop" {
  command = plan
}

run "add_key_vault_nva_only" {
  command = plan
  variables {
    additional_virtual_network_links = {
      azure_key_vault = {
        nva = {
          virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-nva"
          resolution_policy           = "NxDomainRedirect"
        }
      }
    }
  }
  assert {
    condition = (
      length(azapi_resource.additional_virtual_network_link) == 1 &&
      azapi_resource.additional_virtual_network_link["azure_key_vault/nva"].name == "vnet_link-azure_key_vault-nva" &&
      azapi_resource.additional_virtual_network_link["azure_key_vault/nva"].parent_id == output.private_dns_zone_resource_ids["azure_key_vault"] &&
      azapi_resource.additional_virtual_network_link["azure_key_vault/nva"].type == "Microsoft.Network/privateDnsZones/virtualNetworkLinks@2024-06-01" &&
      azapi_resource.additional_virtual_network_link["azure_key_vault/nva"].body.properties.registrationEnabled == false &&
      azapi_resource.additional_virtual_network_link["azure_key_vault/nva"].body.properties.resolutionPolicy == "NxDomainRedirect" &&
      azapi_resource.additional_virtual_network_link["azure_key_vault/nva"].body.properties.virtualNetwork.id == var.additional_virtual_network_links.azure_key_vault.nva.virtual_network_resource_id
    )
    error_message = "Only the Key Vault/NVA child with its real AVM parent, explicit fallback and no registration may be added."
  }
}

# AVM's per-zone input does not address this final, expanded output key.
run "expanded_zone_output_key" {
  command = plan
  variables {
    additional_virtual_network_links = {
      azure_static_web_apps_partitioned_1 = {
        nva = {
          virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-nva"
        }
      }
    }
  }
  assert {
    condition = (
      length(azapi_resource.additional_virtual_network_link) == 1 &&
      azapi_resource.additional_virtual_network_link["azure_static_web_apps_partitioned_1/nva"].parent_id == output.private_dns_zone_resource_ids["azure_static_web_apps_partitioned_1"] &&
      azapi_resource.additional_virtual_network_link["azure_static_web_apps_partitioned_1/nva"].body.properties.resolutionPolicy == "Default"
    )
    error_message = "Final AVM zone keys must be accepted with Default policy when omitted."
  }
}

run "reject_unknown_zone" {
  command = plan
  variables { additional_virtual_network_links = { unknown_zone = { nva = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-nva", resolution_policy = "Default" } } } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_default_link_key" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = { shared = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-nva", resolution_policy = "Default" } } } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_default_vnet" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = { nva = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/VNET-HUB", resolution_policy = "Default" } } } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_duplicate_vnet" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = { nva = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-nva", resolution_policy = "Default" }, second = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/VNET-NVA", resolution_policy = "Default" } } } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_invalid_policy" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = { nva = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-con-prod-weu-net/providers/Microsoft.Network/virtualNetworks/vnet-nva", resolution_policy = "Bogus" } } } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_null_link" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = { nva = null } } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_null_zone_map" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = null } }
  expect_failures = [var.additional_virtual_network_links]
}

run "reject_invalid_vnet_id" {
  command = plan
  variables { additional_virtual_network_links = { azure_key_vault = { nva = { virtual_network_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/MicrosoftxNetwork/virtualNetworks/vnet-test", resolution_policy = "Default" } } } }
  expect_failures = [var.additional_virtual_network_links]
}
