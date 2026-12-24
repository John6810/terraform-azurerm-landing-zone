mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}

run "unknown_ids" {
  command = plan
  module {
    source = "./tests/fixtures/unknown_network"
  }
  assert {
    condition     = keys(output.additional_ids) == tolist(["static"]) && output.additional_ips == tomap({ static = "10.64.204.132" }) && output.outbound_id == null
    error_message = "Unknown VNet, primary subnet and additional subnet IDs must remain plannable with stable map keys and nullable existing options."
  }
}
