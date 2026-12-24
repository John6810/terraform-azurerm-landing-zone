# All resource IDs remain unknown at plan time. Only local identity metadata
# and the time anchor are mocked to deterministic values.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      client_id       = "00000000-0000-0000-0000-000000000003"
    }
  }
}
mock_provider "time" {
  mock_resource "time_static" {
    override_during = plan
    defaults        = { id = "2026-10-23T00:00:00Z", rfc3339 = "2026-10-23T00:00:00Z" }
  }
}
mock_provider "random" {}
mock_provider "azuread" {}
mock_provider "azapi" {}
variables {
  subscription_acronym = jsondecode(file("tests/fixtures/foundation.json")).subscription_acronym
  environment          = jsondecode(file("tests/fixtures/foundation.json")).environment
  region_code          = jsondecode(file("tests/fixtures/foundation.json")).region_code
  workload             = jsondecode(file("tests/fixtures/foundation.json")).workload
  location             = jsondecode(file("tests/fixtures/foundation.json")).location
  resource_group_name  = jsondecode(file("tests/fixtures/foundation.json")).resource_group_name
  tags                 = jsondecode(file("tests/fixtures/foundation.json")).tags
  tenant_id            = jsondecode(file("tests/fixtures/foundation.json")).tenant_id
  vault                = jsondecode(file("tests/fixtures/foundation.json")).vault
  identity             = jsondecode(file("tests/fixtures/foundation.json")).identity
  diagnostics          = jsondecode(file("tests/fixtures/foundation.json")).diagnostics
}
run "bootstrap_reserved_unknown" {
  command = plan
  variables {
    public_ip = { name = "pip-example-waf", availability_zones = ["1", "2", "3"], tags = { Purpose = "Reservation", Component = "frontend" } }
    gateway   = jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/bootstrap.json")).configuration
  }
  assert {
    condition     = length(module.gateway) == 1 && length(azurerm_public_ip.this) == 1
    error_message = "Bootstrap creates the definitive gateway using the single independently owned IP."
  }
}
run "bootstrap_reserved_known" {
  command = plan
  variables {
    public_ip = { name = "pip-example-waf", availability_zones = ["1", "2", "3"], tags = { Purpose = "Reservation", Component = "frontend" } }
    gateway   = jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/bootstrap.json")).configuration
  }
  override_resource {
    target          = azurerm_public_ip.this[0]
    override_during = plan
    values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example-waf/providers/Microsoft.Network/publicIPAddresses/pip-example-waf", ip_address = "203.0.113.10" }
  }
  assert {
    condition     = output.public_ip_id == azurerm_public_ip.this[0].id && output.public_ip_address == azurerm_public_ip.this[0].ip_address
    error_message = "The original public IP outputs must continue to describe the reservation."
  }
}
run "bootstrap_internal_ip" {
  command = plan
  variables {
    gateway = jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/bootstrap.json")).configuration
  }
}
