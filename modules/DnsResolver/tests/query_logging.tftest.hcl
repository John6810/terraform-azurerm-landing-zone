# Fresh mocked plans only. Actual collection and existing-state adoption are
# acceptance checks in Platform; these tests make no DNS/Azure requests.
mock_provider "azurerm" {
  mock_resource "azurerm_private_dns_resolver" {
    override_during = plan
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-existing"
    }
  }
}
mock_provider "azapi" {}
mock_provider "time" {}

variables {
  name                = "dnspr-existing"
  location            = "germanywestcentral"
  resource_group_name = "rg-dns"
  virtual_network_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared"
  inbound_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/inbound"
  outbound_subnet_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/outbound"
  forwarding_rules = {
    onprem = { domain_name = "corp.example.com.", target_dns_servers = [{ ip_address = "10.0.0.4" }] }
  }
  ruleset_vnet_links = {
    existing = "/subscriptions/11111111-1111-1111-1111-111111111111/resourceGroups/rg-spoke/providers/Microsoft.Network/virtualNetworks/spoke"
  }
  lock = { kind = "CanNotDelete", name = "existing-resolver-lock" }
  role_assignments = {
    reader = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_id_or_name = "Reader" }
  }
  tags = { Environment = "prod", Purpose = "DNS" }
}

run "logging_default" {
  command = plan
  assert {
    condition     = length(azapi_resource.query_logging_policy) == 0 && length(azapi_resource.query_logging_vnet_link) == 0 && module.query_logging_diagnostics.resources == {}
    error_message = "Default query_logging must add no policy, link or diagnostic."
  }
  assert {
    condition     = output.query_logging_policy_id == null && output.query_logging_vnet_link_id == null && output.query_logging_diagnostic_id == null
    error_message = "Disabled logging IDs must be null."
  }
  assert {
    condition     = azurerm_private_dns_resolver.this.name == "dnspr-existing" && azurerm_private_dns_resolver_inbound_endpoint.this.name == "in-dnspr-existing" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Resolver/inbound names and dynamic IP allocation must be unchanged."
  }
}

run "logging_null" {
  command = plan
  variables { query_logging = null }
}

run "logging_enabled" {
  command = plan
  variables {
    query_logging = {
      policy_name                = "dnsp-shared-queries"
      virtual_network_link_name  = "shared-queries"
      log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test"
    }
  }
  # Supply only computed IDs, so configured names/bodies remain under test.
  override_resource {
    target          = azapi_resource.query_logging_policy[0]
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolverPolicies/dnsp-shared-queries"
    }
  }
  override_resource {
    target          = azapi_resource.query_logging_vnet_link[0]
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolverPolicies/dnsp-shared-queries/virtualNetworkLinks/shared-queries"
    }
  }
  override_resource {
    target          = module.query_logging_diagnostics.azurerm_monitor_diagnostic_setting.this["this"]
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolverPolicies/dnsp-shared-queries|setByPolicy-LogAnalytics"
    }
  }
  assert {
    condition     = length(azapi_resource.query_logging_policy) == 1 && length(azapi_resource.query_logging_vnet_link) == 1 && keys(module.query_logging_diagnostics.resources) == ["this"]
    error_message = "Logging must compose one policy, one VNet link and one diagnostic setting."
  }
  assert {
    condition     = azapi_resource.query_logging_policy[0].type == "Microsoft.Network/dnsResolverPolicies@2025-05-01" && azapi_resource.query_logging_policy[0].name == "dnsp-shared-queries" && azapi_resource.query_logging_policy[0].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns" && azapi_resource.query_logging_policy[0].body == { properties = {} }
    error_message = "Use the stable policy API in the Resolver RG with no traffic rules or domain lists."
  }
  assert {
    condition     = azapi_resource.query_logging_vnet_link[0].type == "Microsoft.Network/dnsResolverPolicies/virtualNetworkLinks@2025-05-01" && azapi_resource.query_logging_vnet_link[0].name == "shared-queries" && azapi_resource.query_logging_vnet_link[0].parent_id == azapi_resource.query_logging_policy[0].id && azapi_resource.query_logging_vnet_link[0].body == { properties = { virtualNetwork = { id = var.virtual_network_id } } }
    error_message = "Link the policy only to the Resolver's supplied VNet, not existing ruleset links or other subscriptions."
  }
  assert {
    condition     = azapi_resource.query_logging_policy[0].location == var.location && azapi_resource.query_logging_vnet_link[0].location == var.location && azapi_resource.query_logging_policy[0].tags["Purpose"] == var.tags["Purpose"] && azapi_resource.query_logging_vnet_link[0].tags["Environment"] == var.tags["Environment"]
    error_message = "Policy and link must inherit the Resolver's region and tags."
  }
  assert {
    condition     = module.query_logging_diagnostics.resources["this"].target_resource_id == azapi_resource.query_logging_policy[0].id && module.query_logging_diagnostics.resources["this"].target_resource_id != azurerm_private_dns_resolver.this.id && module.query_logging_diagnostics.resources["this"].log_analytics_workspace_id == var.query_logging.log_analytics_workspace_id && module.query_logging_diagnostics.resources["this"].name == "setByPolicy-LogAnalytics"
    error_message = "Diagnostic settings must target the policy, retain the explicit name and forward the exact LAW ID."
  }
  assert {
    condition     = length(module.query_logging_diagnostics.resources["this"].enabled_log) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && one(module.query_logging_diagnostics.resources["this"].enabled_log).category == null && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Enable allLogs, not DnsResponse alone or audit, without any metrics."
  }
  # Destination type is Optional+Computed. The JSON runner checks that it stays
  # unconfigured in the runs without diagnostic ID overrides below; a fresh
  # mock plan cannot prove the service's persisted null response.
  assert {
    condition     = output.query_logging_policy_id == azapi_resource.query_logging_policy[0].id && output.query_logging_vnet_link_id == azapi_resource.query_logging_vnet_link[0].id && output.query_logging_diagnostic_id == module.query_logging_diagnostics.resources["this"].id && output.query_logging_policy_id != output.query_logging_vnet_link_id
    error_message = "Each output must expose its own managed resource ID."
  }
}

run "logging_custom_diagnostic_name" {
  command = plan
  variables {
    query_logging = {
      policy_name                = "dnsp-shared-queries"
      virtual_network_link_name  = "shared-queries"
      diagnostic_setting_name    = "existing-diagnostic"
      log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test"
    }
  }
  assert {
    condition     = module.query_logging_diagnostics.resources["this"].name == "existing-diagnostic"
    error_message = "Preserve an explicit existing diagnostic setting name."
  }
}

run "logging_null_diagnostic_name" {
  command = plan
  variables {
    query_logging = {
      policy_name                = "dnsp-shared-queries"
      virtual_network_link_name  = "shared-queries"
      diagnostic_setting_name    = null
      log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test"
    }
  }
  assert {
    condition     = module.query_logging_diagnostics.resources["this"].name == "setByPolicy-LogAnalytics"
    error_message = "Explicit null must retain the optional diagnostic name default."
  }
}

run "logging_removed" {
  command = plan
  variables { query_logging = null }
}

# Synthetic resolver composition contract with fictional forwarding domains,
# network addresses and mock dependency IDs; no consumer state is read.
run "logging_platform_inputs" {
  command = plan
  variables {
    name                 = "dnspr-net-prod-gwc"
    subscription_acronym = "net"
    environment          = "prod"
    region_code          = "gwc"
    resource_group_name  = "rg-net-prod-gwc-dns-resolver"
    virtual_network_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-net-prod-gwc-shared"
    inbound_subnet_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-net-prod-gwc-shared/subnets/dns-inbound"
    outbound_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-net-prod-gwc-shared/subnets/dns-outbound"
    forwarding_rules = {
      fwd-corp      = { domain_name = "example.com.", target_dns_servers = [{ ip_address = "10.65.0.3" }, { ip_address = "10.66.0.3" }] }
      fwd-directory = { domain_name = "directory.example.com.", target_dns_servers = [{ ip_address = "10.64.212.4" }, { ip_address = "10.64.212.5" }] }
    }
    ruleset_vnet_links = {
      link-shared = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/vnet-net-prod-gwc-shared"
    }
    role_assignments = {}
    lock             = null
    tags             = { Environment = "prod", Workload = "dns-resolver" }
    query_logging = {
      policy_name                = "dnsp-net-prod-gwc-shared"
      virtual_network_link_name  = "link-shared"
      diagnostic_setting_name    = "setByPolicy-LogAnalytics"
      log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-example-monitoring"
    }
  }
  override_resource {
    target          = azurerm_private_dns_resolver.this
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net-prod-gwc-dns-resolver/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc"
    }
  }
  assert {
    condition     = azurerm_private_dns_resolver.this.name == "dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.name == "in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null && length(azurerm_private_dns_resolver_forwarding_rule.this) == 2 && keys(azurerm_private_dns_resolver_virtual_network_link.this) == ["link-shared"]
    error_message = "Preserve the sample Resolver/endpoints, dynamic IP allocation, two forwarding rules and Shared ruleset link."
  }
  assert {
    condition     = azapi_resource.query_logging_policy[0].name == "dnsp-net-prod-gwc-shared" && azapi_resource.query_logging_vnet_link[0].name == "link-shared" && azapi_resource.query_logging_vnet_link[0].body.properties.virtualNetwork.id == var.virtual_network_id && module.query_logging_diagnostics.resources["this"].name == "setByPolicy-LogAnalytics" && module.query_logging_diagnostics.resources["this"].log_analytics_workspace_id == var.query_logging.log_analytics_workspace_id && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0 && output.role_assignment_ids == {} && output.lock_id == null
    error_message = "Retain sample policy/link/diagnostic names, LAW destination and allLogs without new metrics or RBAC."
  }
}

run "inbound_only_default" {
  command = plan
  variables {
    outbound_subnet_id = null
    forwarding_rules   = {}
    ruleset_vnet_links = {}
    role_assignments   = {}
    lock               = null
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_outbound_endpoint.this) == 0 && length(azurerm_private_dns_resolver_dns_forwarding_ruleset.this) == 0 && output.outbound_endpoint_id == null && output.forwarding_ruleset_id == null && output.lock_id == null && output.role_assignment_ids == {} && output.query_logging_policy_id == null
    error_message = "The minimal Resolver must retain its existing optional-resource defaults."
  }
}

run "invalid_policy_name" {
  command = plan
  variables {
    query_logging = { policy_name = "bad/name", virtual_network_link_name = "shared", log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test" }
  }
  expect_failures = [var.query_logging]
}

run "invalid_link_name" {
  command = plan
  variables {
    query_logging = { policy_name = "valid", virtual_network_link_name = " ", log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test" }
  }
  expect_failures = [var.query_logging]
}

run "invalid_null_policy_name" {
  command = plan
  variables {
    query_logging = { policy_name = null, virtual_network_link_name = "shared", log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test" }
  }
  expect_failures = [var.query_logging]
}

run "invalid_diagnostic_name" {
  command = plan
  variables {
    query_logging = { policy_name = "valid", virtual_network_link_name = "shared", diagnostic_setting_name = " ", log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test" }
  }
  expect_failures = [var.query_logging]
}

run "invalid_workspace_id" {
  command = plan
  variables {
    query_logging = { policy_name = "valid", virtual_network_link_name = "shared", log_analytics_workspace_id = "33333333-3333-3333-3333-333333333333" }
  }
  expect_failures = [var.query_logging]
}

run "invalid_null_workspace" {
  command = plan
  variables {
    query_logging = { policy_name = "valid", virtual_network_link_name = "shared", log_analytics_workspace_id = null }
  }
  expect_failures = [var.query_logging]
}
