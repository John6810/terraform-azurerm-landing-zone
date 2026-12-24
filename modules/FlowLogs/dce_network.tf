variable "traffic_analytics_dce_public_network_access" {
  description = "Opt-in partial NWTA DCE network ownership: Enabled/Disabled; null preserves service ownership. Qualify Traffic Analytics ingestion before enabling. Removing this option does not undo the patch."
  type        = string
  default     = null
  validation {
    condition     = var.traffic_analytics_dce_public_network_access == null ? true : contains(["Enabled", "Disabled"], var.traffic_analytics_dce_public_network_access) && try(var.traffic_analytics.enabled, false)
    error_message = "DCE network management requires enabled Traffic Analytics and access Enabled or Disabled."
  }
  validation {
    condition = var.traffic_analytics_dce_public_network_access == null ? true : (
      can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.OperationalInsights/workspaces/[^/]+$", try(var.traffic_analytics.workspace_resource_id, ""))) &&
      can(regex("^[0-9a-fA-F-]{36}$", try(var.traffic_analytics.workspace_id, "")))
    )
    error_message = "NWTA discovery requires a valid workspace ARM ID and workspace GUID."
  }
}

locals {
  manage_ta_dce           = var.traffic_analytics_dce_public_network_access != null && try(var.traffic_analytics.enabled, false)
  managed_ta_workspace_rg = try(regex("(?i)^(.+)/providers/microsoft.operationalinsights/workspaces/[^/]+$", var.traffic_analytics.workspace_resource_id)[0], null)
}

data "azapi_resource_list" "managed_traffic_analytics_rules" {
  count                  = local.manage_ta_dce ? 1 : 0
  type                   = "Microsoft.Insights/dataCollectionRules@2023-03-11"
  parent_id              = local.managed_ta_workspace_rg
  response_export_values = ["value"]
  depends_on             = [azurerm_network_watcher_flow_log.this]
}

locals {
  managed_ta_dce_ids = local.manage_ta_dce ? distinct([
    for rule in data.azapi_resource_list.managed_traffic_analytics_rules[0].output.value : lower(try(rule.properties.dataCollectionEndpointId, ""))
    if startswith(lower(rule.name), "nwta-${lower(var.traffic_analytics.workspace_id)}") && anytrue([
      for destination in try(rule.properties.destinations.logAnalytics, []) :
      lower(destination.workspaceResourceId) == lower(var.traffic_analytics.workspace_resource_id)
    ])
  ]) : []
}

resource "azapi_update_resource" "traffic_analytics_dce_network" {
  count = local.manage_ta_dce ? 1 : 0
  type  = "Microsoft.Insights/dataCollectionEndpoints@2023-03-11"
  # A syntactically valid fallback lets the precondition give an actionable error.
  resource_id = length(local.managed_ta_dce_ids) == 1 ? local.managed_ta_dce_ids[0] : "${local.managed_ta_workspace_rg}/providers/Microsoft.Insights/dataCollectionEndpoints/unresolved"
  body = {
    properties = { networkAcls = { publicNetworkAccess = var.traffic_analytics_dce_public_network_access } }
  }
  lifecycle {
    precondition {
      condition     = length(local.managed_ta_dce_ids) == 1
      error_message = "Expected exactly one NWTA DCE for this workspace. No match: wait for Traffic Analytics provisioning. Multiple matches: resolve ambiguity before retrying."
    }
    precondition {
      condition     = alltrue([for id in local.managed_ta_dce_ids : startswith(id, "${lower(local.managed_ta_workspace_rg)}/providers/microsoft.insights/datacollectionendpoints/nwta-")])
      error_message = "The selected DCE must be an NWTA resource in the workspace's resource group."
    }
  }
}

output "traffic_analytics_managed_dce_id" {
  description = "Selected NWTA DCE ID, or null when its network property is not managed."
  value       = try(azapi_update_resource.traffic_analytics_dce_network[0].resource_id, null)
}
