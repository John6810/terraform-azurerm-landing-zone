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
  target = module.test.module.private_dns_zones.module.regions.data.azapi_resource_action.locations[0]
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

run "unknown_zone_and_vnet_ids" {
  command = plan
  module { source = "./tests/fixtures/unknown_ids" }
}
