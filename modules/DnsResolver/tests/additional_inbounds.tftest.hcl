# Fresh mock plans only. The primary mock supplies computed ID/IP values;
# its configured name, subnet and Dynamic allocation remain under test.
mock_provider "azurerm" {
  mock_resource "azurerm_private_dns_resolver" {
    override_during = plan
    defaults        = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc" }
  }
}
mock_provider "azapi" {}
mock_provider "time" {}
override_resource {
  target          = azurerm_private_dns_resolver_inbound_endpoint.this
  override_during = plan
  values = {
    id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc"
    ip_configurations = { private_ip_address = "10.64.204.68" }
  }
}
variables {
  name                = "dnspr-net-prod-gwc"
  location            = "germanywestcentral"
  resource_group_name = "rg-dns"
  virtual_network_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared"
  inbound_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound"
  outbound_subnet_id  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-outbound"
  forwarding_rules    = { onprem = { domain_name = "corp.example.com.", target_dns_servers = [{ ip_address = "10.0.0.4" }] } }
  ruleset_vnet_links  = { shared = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared" }
  query_logging = {
    policy_name                = "dnsp-net-prod-gwc-shared"
    virtual_network_link_name  = "link-shared"
    log_analytics_workspace_id = "/subscriptions/33333333-3333-3333-3333-333333333333/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/log-test"
  }
  lock             = { kind = "CanNotDelete", name = "existing-resolver-lock" }
  role_assignments = { reader = { principal_id = "22222222-2222-2222-2222-222222222222", role_definition_id_or_name = "Reader" } }
  tags             = { Purpose = "DNS", Environment = "prod" }
}

run "additional_default" {
  command = plan

  assert {
    condition     = output.inbound_endpoint_ip == "10.64.204.68" && output.inbound_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Historical outputs must still reference the dynamic primary inbound, never an additional static IP."
  }
  assert {
    condition     = keys(output.additional_inbound_endpoint_ids) == keys(var.additional_inbound_endpoints) && output.additional_inbound_endpoint_ips == tomap({ for key, ep in var.additional_inbound_endpoints : key => ep.private_ip_address })
    error_message = "Additional output maps must use exactly the caller's stable keys and static IPs."
  }
  assert {
    condition = alltrue([for key, endpoint in azurerm_private_dns_resolver_inbound_endpoint.additional :
      endpoint.name == var.additional_inbound_endpoints[key].name &&
      endpoint.private_dns_resolver_id == azurerm_private_dns_resolver.this.id &&
      endpoint.location == var.location && endpoint.tags["Purpose"] == var.tags["Purpose"] &&
      length(endpoint.ip_configurations) == 1 &&
      endpoint.ip_configurations[0].private_ip_allocation_method == "Static" &&
      endpoint.ip_configurations[0].private_ip_address == var.additional_inbound_endpoints[key].private_ip_address &&
      endpoint.ip_configurations[0].subnet_id == var.additional_inbound_endpoints[key].subnet_id
    ])
    error_message = "Every additional inbound must use its explicit name/subnet/IP, the existing Resolver, common tags and a single Static configuration."
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_forwarding_rule.this) == 1 && length(azurerm_private_dns_resolver_virtual_network_link.this) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Forwarding and query logging must remain in place while additional inbounds coexist."
  }
}

run "additional_null_map" {
  command = plan
  variables {
    additional_inbound_endpoints = null
  }

  assert {
    condition     = output.inbound_endpoint_ip == "10.64.204.68" && output.inbound_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Historical outputs must still reference the dynamic primary inbound, never an additional static IP."
  }
  assert {
    condition     = keys(output.additional_inbound_endpoint_ids) == keys(var.additional_inbound_endpoints) && output.additional_inbound_endpoint_ips == tomap({ for key, ep in var.additional_inbound_endpoints : key => ep.private_ip_address })
    error_message = "Additional output maps must use exactly the caller's stable keys and static IPs."
  }
  assert {
    condition = alltrue([for key, endpoint in azurerm_private_dns_resolver_inbound_endpoint.additional :
      endpoint.name == var.additional_inbound_endpoints[key].name &&
      endpoint.private_dns_resolver_id == azurerm_private_dns_resolver.this.id &&
      endpoint.location == var.location && endpoint.tags["Purpose"] == var.tags["Purpose"] &&
      length(endpoint.ip_configurations) == 1 &&
      endpoint.ip_configurations[0].private_ip_allocation_method == "Static" &&
      endpoint.ip_configurations[0].private_ip_address == var.additional_inbound_endpoints[key].private_ip_address &&
      endpoint.ip_configurations[0].subnet_id == var.additional_inbound_endpoints[key].subnet_id
    ])
    error_message = "Every additional inbound must use its explicit name/subnet/IP, the existing Resolver, common tags and a single Static configuration."
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_forwarding_rule.this) == 1 && length(azurerm_private_dns_resolver_virtual_network_link.this) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Forwarding and query logging must remain in place while additional inbounds coexist."
  }
}

run "additional_one" {
  command = plan
  override_resource {
    target          = azurerm_private_dns_resolver_inbound_endpoint.additional["static"]
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc-static"
    }
  }
  assert {
    condition     = output.additional_inbound_endpoint_ids["static"] == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc-static" && output.additional_inbound_endpoint_ids["static"] != output.inbound_endpoint_id
    error_message = "The new ID map must expose the additional endpoint, not the primary ID."
  }
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }

  assert {
    condition     = output.inbound_endpoint_ip == "10.64.204.68" && output.inbound_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Historical outputs must still reference the dynamic primary inbound, never an additional static IP."
  }
  assert {
    condition     = keys(output.additional_inbound_endpoint_ids) == keys(var.additional_inbound_endpoints) && output.additional_inbound_endpoint_ips == tomap({ for key, ep in var.additional_inbound_endpoints : key => ep.private_ip_address })
    error_message = "Additional output maps must use exactly the caller's stable keys and static IPs."
  }
  assert {
    condition = alltrue([for key, endpoint in azurerm_private_dns_resolver_inbound_endpoint.additional :
      endpoint.name == var.additional_inbound_endpoints[key].name &&
      endpoint.private_dns_resolver_id == azurerm_private_dns_resolver.this.id &&
      endpoint.location == var.location && endpoint.tags["Purpose"] == var.tags["Purpose"] &&
      length(endpoint.ip_configurations) == 1 &&
      endpoint.ip_configurations[0].private_ip_allocation_method == "Static" &&
      endpoint.ip_configurations[0].private_ip_address == var.additional_inbound_endpoints[key].private_ip_address &&
      endpoint.ip_configurations[0].subnet_id == var.additional_inbound_endpoints[key].subnet_id
    ])
    error_message = "Every additional inbound must use its explicit name/subnet/IP, the existing Resolver, common tags and a single Static configuration."
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_forwarding_rule.this) == 1 && length(azurerm_private_dns_resolver_virtual_network_link.this) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Forwarding and query logging must remain in place while additional inbounds coexist."
  }
}

run "additional_two" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      },
      "secondary" : {
        "name" : "in-dnspr-net-prod-gwc-secondary",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-secondary",
        "private_ip_address" : "10.64.204.148"
      }
    }
  }

  assert {
    condition     = output.inbound_endpoint_ip == "10.64.204.68" && output.inbound_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Historical outputs must still reference the dynamic primary inbound, never an additional static IP."
  }
  assert {
    condition     = keys(output.additional_inbound_endpoint_ids) == keys(var.additional_inbound_endpoints) && output.additional_inbound_endpoint_ips == tomap({ for key, ep in var.additional_inbound_endpoints : key => ep.private_ip_address })
    error_message = "Additional output maps must use exactly the caller's stable keys and static IPs."
  }
  assert {
    condition = alltrue([for key, endpoint in azurerm_private_dns_resolver_inbound_endpoint.additional :
      endpoint.name == var.additional_inbound_endpoints[key].name &&
      endpoint.private_dns_resolver_id == azurerm_private_dns_resolver.this.id &&
      endpoint.location == var.location && endpoint.tags["Purpose"] == var.tags["Purpose"] &&
      length(endpoint.ip_configurations) == 1 &&
      endpoint.ip_configurations[0].private_ip_allocation_method == "Static" &&
      endpoint.ip_configurations[0].private_ip_address == var.additional_inbound_endpoints[key].private_ip_address &&
      endpoint.ip_configurations[0].subnet_id == var.additional_inbound_endpoints[key].subnet_id
    ])
    error_message = "Every additional inbound must use its explicit name/subnet/IP, the existing Resolver, common tags and a single Static configuration."
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_forwarding_rule.this) == 1 && length(azurerm_private_dns_resolver_virtual_network_link.this) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Forwarding and query logging must remain in place while additional inbounds coexist."
  }
}

run "additional_four" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      },
      "secondary" : {
        "name" : "in-dnspr-net-prod-gwc-secondary",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-secondary",
        "private_ip_address" : "10.64.204.148"
      },
      "third" : {
        "name" : "in-third",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/third",
        "private_ip_address" : "10.64.204.164"
      },
      "fourth" : {
        "name" : "in-fourth",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/fourth",
        "private_ip_address" : "10.64.204.180"
      }
    }
  }

  assert {
    condition     = output.inbound_endpoint_ip == "10.64.204.68" && output.inbound_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Historical outputs must still reference the dynamic primary inbound, never an additional static IP."
  }
  assert {
    condition     = keys(output.additional_inbound_endpoint_ids) == keys(var.additional_inbound_endpoints) && output.additional_inbound_endpoint_ips == tomap({ for key, ep in var.additional_inbound_endpoints : key => ep.private_ip_address })
    error_message = "Additional output maps must use exactly the caller's stable keys and static IPs."
  }
  assert {
    condition = alltrue([for key, endpoint in azurerm_private_dns_resolver_inbound_endpoint.additional :
      endpoint.name == var.additional_inbound_endpoints[key].name &&
      endpoint.private_dns_resolver_id == azurerm_private_dns_resolver.this.id &&
      endpoint.location == var.location && endpoint.tags["Purpose"] == var.tags["Purpose"] &&
      length(endpoint.ip_configurations) == 1 &&
      endpoint.ip_configurations[0].private_ip_allocation_method == "Static" &&
      endpoint.ip_configurations[0].private_ip_address == var.additional_inbound_endpoints[key].private_ip_address &&
      endpoint.ip_configurations[0].subnet_id == var.additional_inbound_endpoints[key].subnet_id
    ])
    error_message = "Every additional inbound must use its explicit name/subnet/IP, the existing Resolver, common tags and a single Static configuration."
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_forwarding_rule.this) == 1 && length(azurerm_private_dns_resolver_virtual_network_link.this) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Forwarding and query logging must remain in place while additional inbounds coexist."
  }
}

run "additional_without_outbound" {
  command = plan
  variables {
    outbound_subnet_id = null
    forwarding_rules   = {}
    ruleset_vnet_links = {}
    query_logging      = null
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }

  assert {
    condition     = output.outbound_endpoint_id == null && output.forwarding_ruleset_id == null && output.query_logging_policy_id == null && output.additional_inbound_endpoint_ips["static"] == "10.64.204.132" && output.inbound_endpoint_ip == "10.64.204.68"
    error_message = "Existing nullable outbound/query options must remain valid with an additional inbound."
  }
}

run "additional_case_insensitive_vnet" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/RG-NETWORK/providers/Microsoft.Network/virtualNetworks/SHARED/subnets/STATIC",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }

  assert {
    condition     = output.inbound_endpoint_ip == "10.64.204.68" && output.inbound_endpoint_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/dnsResolvers/dnspr-net-prod-gwc/inboundEndpoints/in-dnspr-net-prod-gwc" && azurerm_private_dns_resolver_inbound_endpoint.this.ip_configurations[0].private_ip_allocation_method == "Dynamic" && var.inbound_private_ip == null
    error_message = "Historical outputs must still reference the dynamic primary inbound, never an additional static IP."
  }
  assert {
    condition     = keys(output.additional_inbound_endpoint_ids) == keys(var.additional_inbound_endpoints) && output.additional_inbound_endpoint_ips == tomap({ for key, ep in var.additional_inbound_endpoints : key => ep.private_ip_address })
    error_message = "Additional output maps must use exactly the caller's stable keys and static IPs."
  }
  assert {
    condition = alltrue([for key, endpoint in azurerm_private_dns_resolver_inbound_endpoint.additional :
      endpoint.name == var.additional_inbound_endpoints[key].name &&
      endpoint.private_dns_resolver_id == azurerm_private_dns_resolver.this.id &&
      endpoint.location == var.location && endpoint.tags["Purpose"] == var.tags["Purpose"] &&
      length(endpoint.ip_configurations) == 1 &&
      endpoint.ip_configurations[0].private_ip_allocation_method == "Static" &&
      endpoint.ip_configurations[0].private_ip_address == var.additional_inbound_endpoints[key].private_ip_address &&
      endpoint.ip_configurations[0].subnet_id == var.additional_inbound_endpoints[key].subnet_id
    ])
    error_message = "Every additional inbound must use its explicit name/subnet/IP, the existing Resolver, common tags and a single Static configuration."
  }
  assert {
    condition     = length(azurerm_private_dns_resolver_forwarding_rule.this) == 1 && length(azurerm_private_dns_resolver_virtual_network_link.this) == 1 && one(module.query_logging_diagnostics.resources["this"].enabled_log).category_group == "allLogs" && length(module.query_logging_diagnostics.resources["this"].enabled_metric) == 0
    error_message = "Forwarding and query logging must remain in place while additional inbounds coexist."
  }
}

run "reject_blank_name" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : " ",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_null_name" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : null,
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_duplicate_names" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      },
      "other" : {
        "name" : "IN-DNSPR-NET-PROD-GWC-STATIC",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/other",
        "private_ip_address" : "10.64.204.148"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_primary_name" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "IN-DNSPR-NET-PROD-GWC",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_computed_primary_name" {
  command = plan
  variables {
    name                 = null
    subscription_acronym = "net"
    environment          = "prod"
    region_code          = "gwc"
    workload             = "hub"
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-hub",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_invalid_ipv4" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "999.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_ipv6" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "2001:db8::1"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_null_ip" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : null
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_invalid_subnet_id" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "not-an-arm-id",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_null_subnet_id" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : null,
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_other_vnet" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared-other/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_duplicate_subnets" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/dns-inbound-static",
        "private_ip_address" : "10.64.204.132"
      },
      "other" : {
        "name" : "in-other",
        "subnet_id" : "/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000000/RESOURCEGROUPS/RG-NETWORK/PROVIDERS/MICROSOFT.NETWORK/VIRTUALNETWORKS/SHARED/SUBNETS/DNS-INBOUND-STATIC",
        "private_ip_address" : "10.64.204.148"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_primary_subnet" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000000/RESOURCEGROUPS/RG-NETWORK/PROVIDERS/MICROSOFT.NETWORK/VIRTUALNETWORKS/SHARED/SUBNETS/DNS-INBOUND",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_outbound_subnet" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : {
        "name" : "in-dnspr-net-prod-gwc-static",
        "subnet_id" : "/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000000/RESOURCEGROUPS/RG-NETWORK/PROVIDERS/MICROSOFT.NETWORK/VIRTUALNETWORKS/SHARED/SUBNETS/DNS-OUTBOUND",
        "private_ip_address" : "10.64.204.132"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_more_than_five_total" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "extra0" : {
        "name" : "in-extra-0",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/extra-0",
        "private_ip_address" : "10.64.205.4"
      },
      "extra1" : {
        "name" : "in-extra-1",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/extra-1",
        "private_ip_address" : "10.64.205.20"
      },
      "extra2" : {
        "name" : "in-extra-2",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/extra-2",
        "private_ip_address" : "10.64.205.36"
      },
      "extra3" : {
        "name" : "in-extra-3",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/extra-3",
        "private_ip_address" : "10.64.205.52"
      },
      "extra4" : {
        "name" : "in-extra-4",
        "subnet_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network/providers/Microsoft.Network/virtualNetworks/shared/subnets/extra-4",
        "private_ip_address" : "10.64.205.68"
      }
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}

run "reject_null_entry" {
  command = plan
  variables {
    additional_inbound_endpoints = {
      "static" : null
    }
  }
  expect_failures = [var.additional_inbound_endpoints]
}
