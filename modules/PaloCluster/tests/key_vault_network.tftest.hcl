mock_provider "azapi" {}

# Plan-only fixtures. The JSON contract check inspects the actual nested vault
# and compares every resource across modes, including keys, DES, VMs and RBAC.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      client_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      tenant_id       = "00000000-0000-0000-0000-000000000003"
      subscription_id = "00000000-0000-0000-0000-000000000000"
    }
  }
  mock_data "azurerm_subscription" {
    defaults = {
      id              = "/subscriptions/00000000-0000-0000-0000-000000000000"
      subscription_id = "00000000-0000-0000-0000-000000000000"
      tenant_id       = "00000000-0000-0000-0000-000000000003"
      display_name    = "Mock subscription"
    }
  }
}
mock_provider "time" {}
mock_provider "random" {}

variables {
  name                 = "lb-palo-test-trust"
  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "palo-edge"
  location             = "germanywestcentral"
  resource_group_name  = "rg-palo-test"

  subnet_mgmt_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-mgmt"
  subnet_trust_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-trust"
  subnet_untrust_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-untrust"
  ilb_frontend_ip   = "10.0.0.10"
  firewalls = {
    fw-01 = { mgmt_ip = "10.0.1.10", untrust_ip = "10.0.3.10", trust_ip = "10.0.2.10", zone = "1" }
    fw-02 = { mgmt_ip = "10.0.1.11", untrust_ip = "10.0.3.11", trust_ip = "10.0.2.11", zone = "2" }
  }
  enable_disk_encryption = true
  kv_allowed_ips         = ["192.0.2.10/32"]
  kv_admin_principal_ids = ["00000000-0000-0000-0000-000000000004"]
  kv_secrets_readers     = ["00000000-0000-0000-0000-000000000005"]
}

run "kv_public_default" {
  command = plan
  assert {
    condition     = var.kv_public_network_access_enabled == true && module.kv[0].name == "kv-net-prod-gwc-edge"
    error_message = "Existing callers must retain public network access and the unchanged vault name."
  }
}

run "kv_public_true" {
  command = plan
  variables {
    kv_public_network_access_enabled = true
  }
  assert {
    condition     = var.kv_public_network_access_enabled == true
    error_message = "Explicit true must retain the default."
  }
}

run "kv_public_null" {
  command = plan
  variables {
    kv_public_network_access_enabled = null
  }
  assert {
    condition     = var.kv_public_network_access_enabled == true
    error_message = "Explicit null must use the non-nullable true default."
  }
}

run "kv_public_false" {
  command = plan
  variables {
    kv_public_network_access_enabled = false
  }
  assert {
    condition = (
      var.kv_public_network_access_enabled == false && module.kv[0].name == "kv-net-prod-gwc-edge" &&
      length(azurerm_key_vault_key.des) == 1 && length(azurerm_disk_encryption_set.this) == 1 &&
      length(azurerm_user_assigned_identity.des) == 1 && length(azurerm_linux_virtual_machine.this) == 2 &&
      length(module.kv_admin) == 1 && length(module.des_crypto) == 1
    )
    error_message = "The public access option must preserve the vault name, key, DES, UAMI, VMs and RBAC instances."
  }
}
