mock_provider "azurerm" {
  mock_data "azurerm_key_vault_secret" {
    defaults = { value = "MockedP@ssw0rd!1234" }
  }
}
mock_provider "time" {}
mock_provider "random" {}

variables {
  subscription_acronym = "app"
  environment          = "prod"
  region_code          = "weu"
  workload             = "accounting"

  location                   = "westeurope"
  resource_group_name        = "rg-example"
  subnet_id                  = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.Network/virtualNetworks/vnet-example/subnets/snet-app"
  admin_password_kv_id       = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.KeyVault/vaults/kv-example"
  admin_password_secret_name = "vm-local-admin-password"
}

run "long_workload" {
  command = plan

  assert {
    condition     = azurerm_windows_virtual_machine.this["01"].computer_name == "acc9afdc3prod01"
    error_message = "The shortened hostname must fit 15 characters and retain the environment and index."
  }
}

run "similar_long_workload" {
  command = plan

  variables {
    workload = "accountings"
  }

  assert {
    condition     = azurerm_windows_virtual_machine.this["01"].computer_name != run.long_workload.computer_names["01"]
    error_message = "Workloads sharing the shortened prefix must use the full source name in the digest."
  }
}

run "hundredth_vm" {
  command = plan

  variables {
    workload = "inventory"
    vm_count = 100
  }

  assert {
    condition = (
      azurerm_windows_virtual_machine.this["99"].computer_name == "inventoryprod99" &&
      azurerm_windows_virtual_machine.this["100"].computer_name == "inf95a12prod100" &&
      length(distinct(values(output.computer_names))) == 100
    )
    error_message = "Adding VM 100 must retain existing 15-character hostnames and keep the new three-digit index."
  }
}

run "explicit_prefix" {
  command = plan

  variables {
    computer_name_prefix = "abcdefghijklm"
  }

  assert {
    condition     = azurerm_windows_virtual_machine.this["01"].computer_name == "abcdefghijklm01"
    error_message = "An explicit prefix that fits must be used verbatim."
  }
}

run "explicit_prefix_too_long_for_vm_100" {
  command = plan

  variables {
    computer_name_prefix = "abcdefghijklm"
    vm_count             = 100
  }

  expect_failures = [var.computer_name_prefix]
}
