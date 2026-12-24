# AzureRM 4.81 has resolver/endpoints/rulesets, but no DNS Resolver Policy
# resources. Use the stable ARM API without adding traffic rules/domain lists.
resource "azapi_resource" "query_logging_policy" {
  count = var.query_logging == null ? 0 : 1

  type      = "Microsoft.Network/dnsResolverPolicies@2025-05-01"
  name      = var.query_logging.policy_name
  parent_id = split("/providers/", azurerm_private_dns_resolver.this.id)[0]
  location  = var.location
  tags      = local.common_tags
  body = {
    properties = {}
  }
}

resource "azapi_resource" "query_logging_vnet_link" {
  count = var.query_logging == null ? 0 : 1

  type      = "Microsoft.Network/dnsResolverPolicies/virtualNetworkLinks@2025-05-01"
  name      = var.query_logging.virtual_network_link_name
  parent_id = azapi_resource.query_logging_policy[0].id
  location  = var.location
  tags      = local.common_tags
  body = {
    properties = {
      virtualNetwork = {
        id = var.virtual_network_id
      }
    }
  }
}

module "query_logging_diagnostics" {
  source = "../DiagnosticSettings"

  # The service returns null even after accepting Dedicated; DNSQueryLogs is
  # its native table. Leave the optional/computed destination type unmanaged.
  diagnostic_settings = var.query_logging == null ? {} : {
    this = {
      name                           = var.query_logging.diagnostic_setting_name
      target_resource_id             = azapi_resource.query_logging_policy[0].id
      log_analytics_workspace_id     = var.query_logging.log_analytics_workspace_id
      log_analytics_destination_type = null
      log_groups                     = ["allLogs"]
      logs                           = []
      metrics                        = []
    }
  }
}
