# All runs are fresh, mocked plans. The JSON contract check compares complete
# resource configurations across DNS phases; it does not migrate or apply state.
mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}

variables {
  subscription_acronym = "con"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "flowlogs"
  name                 = "stconnectivitytest001"
  location             = "germanywestcentral"
  resource_group_name  = "rg-test-storage"
  subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-network/providers/Microsoft.Network/virtualNetworks/test/subnets/pe"

  # Preserve these explicit consumer settings independently of PE/DNS presence.
  public_network_access_enabled = true
  shared_access_key_enabled     = false
  allowed_copy_scope            = "AAD"
  queue_logging_enabled         = false
  storage_account_tags          = { Purpose = "FlowLogs" }
  lock                          = { kind = "CanNotDelete", name = "existing-storage-lock" }
  role_assignments = {
    reader = {
      role_definition_id_or_name = "Storage Blob Data Reader"
      principal_id               = "22222222-2222-2222-2222-222222222222"
    }
  }
  network_rules = {
    default_action = "Deny"
    bypass         = ["AzureServices"]
    private_link_access = [{
      endpoint_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Security/datascanners/storageDataScanner"
      endpoint_tenant_id   = "11111111-1111-1111-1111-111111111111"
    }]
  }
}

run "stack_default" {
  command = plan
  assert {
    condition     = keys(module.pe) == ["blob"] && length(module.pe["blob"].resources["this"].ip_configuration) == 0 && length(module.pe["blob"].resources["this"].private_dns_zone_group) == 0 && module.pe["blob"].private_dns_zone_group_ids == {}
    error_message = "The default must remain one dynamic Blob PE without an inline or AzAPI DNS group."
  }
  assert {
    condition     = issensitive(output.resource) && output.resource.name == module.storage.resource.name && output.resource.public_network_access_enabled && !output.resource.shared_access_key_enabled
    error_message = "The new resource output must relay StorageAccount and remain sensitive without coupling public access to a PE."
  }
  assert {
    condition     = output.resource.allowed_copy_scope == "AAD" && output.queue_logging == null && output.resource.tags["Purpose"] == "FlowLogs" && output.resource.network_rules[0].default_action == "Deny" && output.resource.network_rules[0].bypass == toset(["AzureServices"]) && output.resource.network_rules[0].private_link_access[0].endpoint_resource_id == var.network_rules.private_link_access[0].endpoint_resource_id && output.resource.network_rules[0].private_link_access[0].endpoint_tenant_id == var.network_rules.private_link_access[0].endpoint_tenant_id
    error_message = "The Flow Logs profile must preserve copy scope, disabled Queue logging, account tags, trusted-service firewall and the existing scanner exception."
  }
}

run "stack_explicit_defaults" {
  command = plan
  variables {
    private_endpoints = { blob = { manage_private_dns_zone_group = false, private_dns_zone_group_name = "default" } }
  }
}

run "stack_null_defaults" {
  command = plan
  variables {
    private_endpoints = { blob = { manage_private_dns_zone_group = null, private_dns_zone_group_name = null } }
  }
}

run "stack_static_blob_file" {
  command = plan
  variables {
    private_endpoints = {
      blob = { name = "pep-test-blob", custom_network_interface_name = "nic-test-blob", private_ip_address = "10.0.0.101" }
      file = { name = "pep-test-file", custom_network_interface_name = "nic-test-file", private_ip_address = "10.0.0.102" }
    }
  }
  assert {
    condition = alltrue([for service, pe in module.pe :
      pe.resources["this"].private_service_connection[0].subresource_names == tolist([service]) &&
      pe.resources["this"].ip_configuration[0].subresource_name == service &&
      pe.resources["this"].ip_configuration[0].member_name == service &&
      pe.resources["this"].ip_configuration[0].private_ip_address == var.private_endpoints[service].private_ip_address &&
      pe.resources["this"].name == var.private_endpoints[service].name &&
      pe.resources["this"].custom_network_interface_name == var.private_endpoints[service].custom_network_interface_name
    ])
    error_message = "Each static Storage PE must retain its name/NIC/IP and use its service as both subresource and member."
  }
}

run "stack_legacy_dns" {
  command = plan
  variables {
    private_endpoints = {
      blob = { private_dns_zone_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"] }
    }
  }
  assert {
    condition     = module.pe["blob"].private_dns_zone_group_ids == {} && module.pe["blob"].resources["this"].private_dns_zone_group[0].name == "default" && module.pe["blob"].resources["this"].private_dns_zone_group[0].private_dns_zone_ids == var.private_endpoints["blob"].private_dns_zone_ids
    error_message = "Supplying zones without opting in must retain the historical inline group and name."
  }
}

run "stack_legacy_named_dns" {
  command = plan
  variables {
    private_endpoints = {
      blob = {
        private_dns_zone_group_name = "existing-group"
        private_dns_zone_ids        = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"]
      }
    }
  }
  assert {
    condition     = module.pe["blob"].private_dns_zone_group_ids == {} && module.pe["blob"].resources["this"].private_dns_zone_group[0].name == "existing-group"
    error_message = "The requested group name must also reach the historical inline path without enabling AzAPI ownership."
  }
}

run "stack_dns_null" {
  command = plan
  variables {
    private_endpoints = {
      blob = { manage_private_dns_zone_group = true, private_dns_zone_group_name = "connectivity", private_dns_zone_ids = null }
    }
  }
  assert {
    condition     = keys(module.pe) == ["blob"] && length(module.pe["blob"].resources["this"].private_dns_zone_group) == 0 && module.pe["blob"].private_dns_zone_group_ids == {}
    error_message = "Terraform ownership with null zones must create only the PE, without any DNS group."
  }
}

run "stack_dns_attached" {
  command = plan
  variables {
    private_endpoints = {
      blob = {
        manage_private_dns_zone_group = true
        private_dns_zone_group_name   = "connectivity"
        private_dns_zone_ids          = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"]
      }
    }
  }
  assert {
    condition     = length(module.pe["blob"].resources["this"].private_dns_zone_group) == 0 && keys(module.pe["blob"].private_dns_zone_group_ids) == ["this"]
    error_message = "Managed DNS must use exactly the existing child's AzAPI group, with no inline double management."
  }
}

run "stack_dns_parent" {
  command = plan
  variables {
    private_endpoints = {
      blob = {
        manage_private_dns_zone_group = true
        private_dns_zone_group_name   = "connectivity"
        private_dns_zone_ids          = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-dns/providers/Microsoft.Network/privateDnsZones/privatelink.blob.core.windows.net"]
      }
    }
  }
  # Only this run supplies a known computed ID so the JSON check can verify the
  # child's actual parent_id. Phase comparisons retain normal unknown IDs.
  override_resource {
    target          = module.pe["blob"].azurerm_private_endpoint.this["this"]
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test-storage/providers/Microsoft.Network/privateEndpoints/pep-con-prod-gwc-st-flowlogs-blob"
    }
  }
}

run "stack_dns_removed" {
  command = plan
  variables {
    private_endpoints = { blob = { manage_private_dns_zone_group = true, private_dns_zone_group_name = "connectivity", private_dns_zone_ids = null } }
  }
  assert {
    condition     = module.pe["blob"].private_dns_zone_group_ids == {} && length(module.pe["blob"].resources["this"].private_dns_zone_group) == 0
    error_message = "Removing zones must remove the managed child's desired configuration without reintroducing inline DNS."
  }
}

run "stack_bootstrap" {
  command = plan
  variables {
    private_endpoints = {}
    subnet_id         = null
  }
  assert {
    condition     = length(module.pe) == 0 && output.resource.public_network_access_enabled && output.queue_logging == null
    error_message = "Bootstrap must allow null subnet and no PEs without changing account public access or Queue settings."
  }
}
