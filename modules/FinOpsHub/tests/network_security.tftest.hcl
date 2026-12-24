# The security pipeline scans these actual mock plans with Checkov, without
# the source baseline. Negative profiles prove the two rules remain enforced.
mock_provider "azurerm" {}
mock_provider "time" {}

variables {
  name                = "testhub"
  resource_group_name = "rg-hub"
  location            = "germanywestcentral"
}

run "legacy_network" {
  command = plan
  assert {
    condition     = length(azurerm_storage_account.this.network_rules) == 0 && !azurerm_storage_account.this.public_network_access_enabled
    error_message = "Legacy defaults must retain the omitted firewall block and disabled public access."
  }
}

run "management_network" {
  command = plan
  variables {
    storage_public_network_access_enabled = false
    storage_network_rules = {
      default_action = "Deny"
      bypass         = ["AzureServices"]
    }
  }
  assert {
    condition = (
      !azurerm_storage_account.this.public_network_access_enabled &&
      length(azurerm_storage_account.this.network_rules) == 1 &&
      azurerm_storage_account.this.network_rules[0].default_action == "Deny" &&
      contains(azurerm_storage_account.this.network_rules[0].bypass, "AzureServices")
    )
    error_message = "Management must disable public access, deny unmatched traffic and retain the trusted Azure service exception."
  }
}

# These are supported custom module inputs, but MUST fail the Management
# security profile. Checkov's exact failures are asserted by the Python runner.
run "allow_action" {
  command = plan
  variables {
    storage_network_rules = {
      default_action = "Allow"
      bypass         = ["AzureServices"]
    }
  }
}

run "missing_trusted_services" {
  command = plan
  variables {
    storage_network_rules = {
      default_action = "Deny"
      bypass         = ["None"]
    }
  }
}
