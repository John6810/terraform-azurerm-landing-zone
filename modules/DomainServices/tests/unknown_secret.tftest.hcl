mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}

# The Key Vault ID comes from an uncreated Terraform-only resource. The secret
# read and its value remain unknown; neither may affect source/block cardinality.
run "unknown_secret_value" {
  command = plan
  module { source = "./tests/unknown_secret" }
}
