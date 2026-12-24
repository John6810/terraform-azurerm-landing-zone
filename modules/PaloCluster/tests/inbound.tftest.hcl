mock_provider "azapi" {}

# Plan-only IN fixtures. The JSON contract reader checks the facade's exact
# additions and compares legacy resources/outputs with the consumed revision.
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
mock_provider "random" {
  mock_resource "random_password" {
    override_during = plan
    defaults        = { result = "IN-Only-Mock-Password-42!" }
  }
}

variables {
  create_internal_load_balancer   = false
  external_disk_encryption_set_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Compute/diskEncryptionSets/des-in"
  admin_password_key_vault_id     = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.KeyVault/vaults/kv-in"
  lock                            = { kind = "CanNotDelete" }

  name                 = "lb-palo-test-trust"
  subscription_acronym = "net"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "palo-in"
  location             = "germanywestcentral"
  resource_group_name  = "rg-palo-test"

  subnet_mgmt_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-mgmt"
  subnet_trust_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-trust"
  subnet_untrust_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet-untrust"
  ilb_frontend_ip   = null
  firewalls = {
    in-01 = { mgmt_ip = "10.0.1.10", untrust_ip = "10.0.3.10", trust_ip = "10.0.2.10", zone = "1" }
    in-02 = { mgmt_ip = "10.0.1.11", untrust_ip = "10.0.3.11", trust_ip = "10.0.2.11", zone = "2" }
  }
  enable_disk_encryption = false
  kv_allowed_ips         = ["192.0.2.10/32"]
  kv_admin_principal_ids = ["00000000-0000-0000-0000-000000000004"]
  kv_secrets_readers     = ["00000000-0000-0000-0000-000000000005"]
}

override_resource {
  target          = azurerm_network_interface.mgmt["in-01"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/networkInterfaces/in-01-mgmt" }
}
override_resource {
  target          = azurerm_network_interface.mgmt["in-02"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/networkInterfaces/in-02-mgmt" }
}
override_resource {
  target          = azurerm_network_interface.untrust["in-01"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/networkInterfaces/in-01-untrust" }
}
override_resource {
  target          = azurerm_network_interface.untrust["in-02"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/networkInterfaces/in-02-untrust" }
}
override_resource {
  target          = azurerm_network_interface.trust["in-01"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/networkInterfaces/in-01-trust" }
}
override_resource {
  target          = azurerm_network_interface.trust["in-02"]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/networkInterfaces/in-02-trust" }
}
override_resource {
  target          = azurerm_public_ip.untrust[0]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/publicIPAddresses/pip-in", ip_address = "192.0.2.23" }
}
override_resource {
  target          = azurerm_lb.untrust[0]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/loadBalancers/elb-in" }
}
override_resource {
  target          = azurerm_lb_backend_address_pool.untrust[0]
  override_during = plan
  values          = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-palo-in/providers/Microsoft.Network/loadBalancers/elb-in/backendAddressPools/backend-pool" }
}

run "in_external_generated_password" {
  command = plan
  assert {
    condition     = length(module.kv) == 0 && length(azurerm_key_vault_key.des) == 0 && length(azurerm_disk_encryption_set.this) == 0 && length(azurerm_user_assigned_identity.des) == 0 && length(module.kv_admin) == 0 && length(module.des_crypto) == 0
    error_message = "IN must not create internal encryption resources or grants."
  }
  assert {
    condition     = length(azurerm_lb.trust) == 0 && length(azurerm_lb_backend_address_pool.trust) == 0 && length(azurerm_lb_probe.trust) == 0 && length(azurerm_lb_rule.ha_ports) == 0 && length(azurerm_network_interface_backend_address_pool_association.trust) == 0 && length(module.ilb_lock.ids) == 0
    error_message = "IN must omit the complete ILB composition, including the configured lock."
  }
  assert {
    condition = length(azurerm_linux_virtual_machine.this) == 2 && alltrue([for k, vm in azurerm_linux_virtual_machine.this :
      vm.os_disk[0].disk_encryption_set_id == var.external_disk_encryption_set_id && vm.zone == var.firewalls[k].zone &&
      vm.network_interface_ids == tolist([azurerm_network_interface.mgmt[k].id, azurerm_network_interface.untrust[k].id, azurerm_network_interface.trust[k].id]) &&
      vm.allow_extension_operations == false && vm.provision_vm_agent == true && vm.patch_mode == "ImageDefault" && vm.patch_assessment_mode == "ImageDefault" && vm.encryption_at_host_enabled && vm.identity[0].type == "SystemAssigned"
    ])
    error_message = "Both zonal IN VMs must use the external DES, ordered NICs and retained appliance settings."
  }
  assert {
    condition     = alltrue([for vm in azurerm_linux_virtual_machine.this : vm.admin_password == random_password.admin[0].result]) && azurerm_key_vault_secret.admin_password[0].value == random_password.admin[0].result && azurerm_key_vault_secret.admin_password[0].key_vault_id == var.admin_password_key_vault_id
    error_message = "Generated password must go to the external vault at the existing secret address."
  }
  assert {
    condition     = output.disk_encryption_set_id == var.external_disk_encryption_set_id && output.ilb_id == null && output.ilb_frontend_ip == null && output.ilb_backend_pool_id == null && length(output.ilb_lock_ids) == 0 && output.resources.ilb == null && output.resources.des == null && output.key_vault_id == null
    error_message = "External mode outputs must distinguish referenced DES from absent internal resources."
  }
  assert {
    condition     = alltrue([for k, nic in azurerm_network_interface.mgmt : !nic.ip_forwarding_enabled && nic.ip_configuration[0].public_ip_address_id == null]) && alltrue([for nic in azurerm_network_interface.untrust : nic.ip_forwarding_enabled]) && alltrue([for nic in azurerm_network_interface.trust : nic.ip_forwarding_enabled])
    error_message = "Management stays private and only traffic NICs forward packets."
  }
  assert {
    condition     = output.mgmt_nic_ids["in-01"] == azurerm_network_interface.mgmt["in-01"].id && output.untrust_nic_ids["in-02"] == azurerm_network_interface.untrust["in-02"].id && output.trust_nic_ids["in-01"] == azurerm_network_interface.trust["in-01"].id && output.mgmt_ip_configuration_names["in-01"] == "ipconfig-mgmt" && output.untrust_ip_configuration_names["in-02"] == "ipconfig-untrust" && output.trust_ip_configuration_names["in-01"] == "ipconfig-trust"
    error_message = "NIC outputs must contain only their intended identifiers/names."
  }
  assert {
    condition     = length(azurerm_public_ip.untrust) == 0 && length(azurerm_lb.untrust) == 0 && length(azurerm_lb_rule.untrust) == 0 && output.external_public_ip_id == null && output.external_load_balancer_id == null && length(output.external_load_balancer_rule_ids) == 0
    error_message = "Public composition must be absent by default."
  }
}

run "in_ssh_only" {
  command = plan
  variables {
    admin_password_key_vault_id = null
    admin_ssh_public_key        = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCjWwDIpQ7mLY7lo8SI0BXndb4BpuAl2hHTSORWXWtNZape+KihtXIsHNEttB/bjwJVCNcefHvoOCid9QJjklVGd7wmDM64YIcVRXGtZkCZNfwvYSpW0iwCfQ90qDhhWE/kd0CKGqT5pzN8TpHrN/YKhh4YBG7T7yuPLM/7SYAwUUZrNkVqXh0p7AdLo4Q5GENL43Zuy9igISz39u76VemnQ2ZnnwSPZ8BRD9BWdu0tej7kPlZgbEKEfqGUtBbM3YWmykd2E/6Br1Qt/02k3rjRgjmiqWBWWsp62oiCFvLfaCdA80LzcntbLh/tM48zbHRiSAOOKjr1udexwjAlfvl5"
  }
  assert {
    condition = length(azurerm_linux_virtual_machine.this) == 2 && alltrue([for k, vm in azurerm_linux_virtual_machine.this :
      vm.os_disk[0].disk_encryption_set_id == var.external_disk_encryption_set_id && vm.zone == var.firewalls[k].zone &&
      vm.network_interface_ids == tolist([azurerm_network_interface.mgmt[k].id, azurerm_network_interface.untrust[k].id, azurerm_network_interface.trust[k].id]) &&
      vm.allow_extension_operations == false && vm.provision_vm_agent == true && vm.patch_mode == "ImageDefault" && vm.patch_assessment_mode == "ImageDefault" && vm.encryption_at_host_enabled && vm.identity[0].type == "SystemAssigned"
    ])
    error_message = "SSH mode retains the external DES and NIC ordering."
  }
  assert {
    condition     = length(random_password.admin) == 0 && length(azurerm_key_vault_secret.admin_password) == 0 && alltrue([for vm in azurerm_linux_virtual_machine.this : vm.admin_password == null && vm.disable_password_authentication && one(vm.admin_ssh_key).public_key == var.admin_ssh_public_key])
    error_message = "SSH alone must work without a password, coalesce error or secret."
  }
}

run "in_explicit_password" {
  command = plan
  variables {
    admin_password_key_vault_id = null
    admin_password              = "IN-Explicit-Mock-Password-42!"
    enable_boot_diagnostics     = true
  }
  assert {
    condition     = length(random_password.admin) == 0 && length(azurerm_key_vault_secret.admin_password) == 0 && alltrue([for vm in azurerm_linux_virtual_machine.this : vm.admin_password == var.admin_password && !vm.disable_password_authentication && length(vm.boot_diagnostics) == 1])
    error_message = "Explicit password behavior and opt-in boot diagnostics must be retained."
  }
}

run "legacy_internal" {
  command = plan
  variables {
    external_disk_encryption_set_id = null
    admin_password_key_vault_id     = null
    enable_disk_encryption          = true
    create_internal_load_balancer   = true
    ilb_frontend_ip                 = "10.0.0.10"
  }
  assert {
    condition     = length(module.kv) == 1 && length(azurerm_disk_encryption_set.this) == 1 && length(azurerm_key_vault_key.des) == 1 && length(azurerm_lb.trust) == 1 && length(module.ilb_lock.ids) == 1 && length(azurerm_network_interface_backend_address_pool_association.trust) == 2
    error_message = "Historical composition must remain enabled, including its lock and associations."
  }
  assert {
    condition     = azurerm_lb.trust[0].frontend_ip_configuration[0].private_ip_address == "10.0.0.10" && azurerm_lb_rule.ha_ports[0].protocol == "All" && azurerm_lb_rule.ha_ports[0].frontend_port == 0 && azurerm_lb_rule.ha_ports[0].backend_port == 0
    error_message = "Historical internal HA-port rule and frontend must be preserved."
  }
  assert {
    condition     = length(azurerm_key_vault_secret.admin_password) == 1 && azurerm_key_vault_secret.admin_password[0].name == "palo-in-admin-password"
    error_message = "Keep the existing generated-password secret address and naming."
  }
}

run "legacy_null_switch" {
  command = plan
  variables {
    external_disk_encryption_set_id = null
    admin_password_key_vault_id     = null
    enable_disk_encryption          = true
    create_internal_load_balancer   = null
    ilb_frontend_ip                 = "10.0.0.10"
  }
  assert {
    condition     = length(azurerm_lb.trust) == 1
    error_message = "Explicit null must retain the non-nullable true ILB default."
  }
}

run "public_no_rules" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 8443
      }
    }
  }
  assert {
    condition     = length(module.kv) == 0 && length(azurerm_key_vault_key.des) == 0 && length(azurerm_disk_encryption_set.this) == 0 && length(azurerm_user_assigned_identity.des) == 0 && length(module.kv_admin) == 0 && length(module.des_crypto) == 0 && length(azurerm_lb.trust) == 0 && length(azurerm_lb_backend_address_pool.trust) == 0 && length(azurerm_lb_probe.trust) == 0 && length(azurerm_lb_rule.ha_ports) == 0 && length(azurerm_network_interface_backend_address_pool_association.trust) == 0 && length(module.ilb_lock.ids) == 0
    error_message = "Public facade must not create an internal DES or ILB."
  }
  assert {
    condition     = azurerm_public_ip.untrust[0].sku == "Standard" && azurerm_public_ip.untrust[0].allocation_method == "Static" && toset(azurerm_public_ip.untrust[0].zones) == toset(["1", "2", "3"]) && azurerm_lb.untrust[0].sku == "Standard" && azurerm_lb.untrust[0].name == var.external_load_balancer.name && azurerm_public_ip.untrust[0].name == var.external_load_balancer.public_ip_name
    error_message = "Public facade must preserve exact names and use a Standard static IP over three zones."
  }
  assert {
    condition     = length(azurerm_network_interface_backend_address_pool_association.untrust) == 2 && alltrue([for k, assoc in azurerm_network_interface_backend_address_pool_association.untrust : assoc.network_interface_id == azurerm_network_interface.untrust[k].id && assoc.ip_configuration_name == "ipconfig-untrust" && assoc.backend_address_pool_id == azurerm_lb_backend_address_pool.untrust[0].id])
    error_message = "Only this invocation's untrust NICs may join the external backend pool."
  }
  assert {
    condition     = azurerm_lb_probe.untrust[0].protocol == "Tcp" && azurerm_lb_probe.untrust[0].port == 8443 && azurerm_lb.untrust[0].frontend_ip_configuration[0].public_ip_address_id == azurerm_public_ip.untrust[0].id && output.external_public_ip_address == "192.0.2.23" && output.external_backend_pool_id == azurerm_lb_backend_address_pool.untrust[0].id
    error_message = "Probe and facade output wiring must be exact."
  }
  assert {
    condition     = length(azurerm_lb_rule.untrust) == 0 && length(output.external_load_balancer_rule_ids) == 0
    error_message = "No public port is mapped without an explicit rule."
  }
}

run "public_explicit_rules" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 8443
      }
      rules = {
        tls = {
          protocol      = "Tcp"
          frontend_port = 443
          backend_port  = 8443
        }
        service-udp = {
          protocol      = "Udp"
          frontend_port = 500
          backend_port  = 500
        }
      }
    }
  }
  assert {
    condition     = length(module.kv) == 0 && length(azurerm_key_vault_key.des) == 0 && length(azurerm_disk_encryption_set.this) == 0 && length(azurerm_user_assigned_identity.des) == 0 && length(module.kv_admin) == 0 && length(module.des_crypto) == 0 && length(azurerm_lb.trust) == 0 && length(azurerm_lb_backend_address_pool.trust) == 0 && length(azurerm_lb_probe.trust) == 0 && length(azurerm_lb_rule.ha_ports) == 0 && length(azurerm_network_interface_backend_address_pool_association.trust) == 0 && length(module.ilb_lock.ids) == 0
    error_message = "Public facade must not create an internal DES or ILB."
  }
  assert {
    condition     = azurerm_public_ip.untrust[0].sku == "Standard" && azurerm_public_ip.untrust[0].allocation_method == "Static" && toset(azurerm_public_ip.untrust[0].zones) == toset(["1", "2", "3"]) && azurerm_lb.untrust[0].sku == "Standard" && azurerm_lb.untrust[0].name == var.external_load_balancer.name && azurerm_public_ip.untrust[0].name == var.external_load_balancer.public_ip_name
    error_message = "Public facade must preserve exact names and use a Standard static IP over three zones."
  }
  assert {
    condition     = length(azurerm_network_interface_backend_address_pool_association.untrust) == 2 && alltrue([for k, assoc in azurerm_network_interface_backend_address_pool_association.untrust : assoc.network_interface_id == azurerm_network_interface.untrust[k].id && assoc.ip_configuration_name == "ipconfig-untrust" && assoc.backend_address_pool_id == azurerm_lb_backend_address_pool.untrust[0].id])
    error_message = "Only this invocation's untrust NICs may join the external backend pool."
  }
  assert {
    condition     = azurerm_lb_probe.untrust[0].protocol == "Tcp" && azurerm_lb_probe.untrust[0].port == 8443 && azurerm_lb.untrust[0].frontend_ip_configuration[0].public_ip_address_id == azurerm_public_ip.untrust[0].id && output.external_public_ip_address == "192.0.2.23" && output.external_backend_pool_id == azurerm_lb_backend_address_pool.untrust[0].id
    error_message = "Probe and facade output wiring must be exact."
  }
  assert {
    condition     = length(azurerm_lb_rule.untrust) == 2 && alltrue([for k, rule in azurerm_lb_rule.untrust : rule.protocol == var.external_load_balancer.rules[k].protocol && rule.frontend_port == var.external_load_balancer.rules[k].frontend_port && rule.backend_port == var.external_load_balancer.rules[k].backend_port && rule.disable_outbound_snat && !rule.floating_ip_enabled])
    error_message = "Only explicit TCP/UDP mappings are allowed, with outbound SNAT disabled."
  }
}

run "reject_double_des" {
  command = plan
  variables {
    enable_disk_encryption = true
  }
  expect_failures = [var.external_disk_encryption_set_id]
}

run "reject_ilb_without_ip" {
  command = plan
  variables {
    create_internal_load_balancer = true
  }
  expect_failures = [var.ilb_frontend_ip]
}

run "reject_invalid_des_id" {
  command = plan
  variables {
    external_disk_encryption_set_id = "not-a-des"
  }
  expect_failures = [var.external_disk_encryption_set_id]
}

run "reject_invalid_vault_id" {
  command = plan
  variables {
    admin_password_key_vault_id = "not-a-vault"
  }
  expect_failures = [var.admin_password_key_vault_id]
}

run "reject_password_without_vault" {
  command = plan
  variables {
    admin_password_key_vault_id = null
  }
  expect_failures = [var.admin_password]
}

run "reject_public_ha_ports" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 8443
      }
      rules = {
        all = {
          protocol      = "All"
          frontend_port = 0
          backend_port  = 0
        }
      }
    }
  }
  expect_failures = [var.external_load_balancer]
}

run "reject_public_zero_port" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 8443
      }
      rules = {
        zero = {
          protocol      = "Tcp"
          frontend_port = 0
          backend_port  = 443
        }
      }
    }
  }
  expect_failures = [var.external_load_balancer]
}

run "reject_public_duplicate_port" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 8443
      }
      rules = {
        one = {
          protocol      = "Tcp"
          frontend_port = 443
          backend_port  = 443
        }
        two = {
          protocol      = "Tcp"
          frontend_port = 443
          backend_port  = 8443
        }
      }
    }
  }
  expect_failures = [var.external_load_balancer]
}

run "reject_public_null_probe" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe          = null
    }
  }
  expect_failures = [var.external_load_balancer]
}

run "reject_public_invalid_probe" {
  command = plan
  variables {
    external_load_balancer = {
      name           = "elb-net-prod-gwc-palo-in-untrust"
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 0
      }
    }
  }
  expect_failures = [var.external_load_balancer]
}

run "reject_public_blank_name" {
  command = plan
  variables {
    external_load_balancer = {
      name           = " "
      public_ip_name = "pip-net-prod-gwc-palo-in-elb"
      probe = {
        port = 8443
      }
    }
  }
  expect_failures = [var.external_load_balancer]
}
