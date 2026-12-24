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

run "foundation_unknown_ids" {
  command = plan
  assert {
    condition = (
      length(module.gateway) == 0 && output.application_gateway_id == null &&
      output.waf_policy_id == null && output.public_ip_address == null && output.public_ip_id == null
    )
    error_message = "The initial foundation must not require or create a gateway/certificate/public IP/policy."
  }
}
run "foundation_without_diagnostics" {
  command = plan
  variables { diagnostics = null }
}
run "gateway_enabled" {
  command = plan
  variables { gateway = jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration }
  assert {
    condition     = length(module.gateway) == 1
    error_message = "A complete configuration enables exactly module.gateway[0]."
  }
}
run "gateway_configuration_changed" {
  command = plan
  variables {
    gateway = merge(jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration, {
      certificates     = { web = "https://kv-example-waf.vault.azure.net/secrets/web-renewed" }
      backend_settings = { web = { probe_key = "web", sni_name = "web.example.invalid", port = 8443 } }
    })
  }
}
run "reject_foreign_vault" {
  command = plan
  variables {
    gateway = merge(jsondecode(file("../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration, {
      certificates = { web = "https://kv-other-waf.vault.azure.net/secrets/web" }
    })
  }
  expect_failures = [var.gateway]
}
