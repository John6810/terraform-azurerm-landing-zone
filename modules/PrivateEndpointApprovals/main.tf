locals {
  connection_types = {
    storage = "Microsoft.Storage/storageAccounts/privateEndpointConnections@2024-01-01"
    kusto   = "Microsoft.Kusto/clusters/privateEndpointConnections@2024-04-13"
  }
}

data "azapi_resource" "adf_endpoint" {
  for_each               = { for key, request in var.connections : key => request if request.selector == "adf" }
  type                   = "Microsoft.DataFactory/factories/managedVirtualNetworks/managedPrivateEndpoints@2018-06-01"
  resource_id            = each.value.adf_managed_private_endpoint_id
  response_export_values = ["properties"]
}

data "azapi_resource_list" "target_connections" {
  for_each               = var.connections
  type                   = lookup(local.connection_types, each.value.target_type, local.connection_types.kusto)
  parent_id              = each.value.target_resource_id
  response_export_values = ["value"]
  # ADF must finish publishing its physical PE before listing target requests.
  depends_on = [data.azapi_resource.adf_endpoint]
}

locals {
  physical_endpoint_ids = {
    for key, request in var.connections : key => request.selector == "adf" ?
    try(data.azapi_resource.adf_endpoint[key].output.properties.resourceId, "") : coalesce(request.physical_private_endpoint_id, "unresolved")
  }
  matches = {
    for key, request in var.connections : key => [
      for connection in data.azapi_resource_list.target_connections[key].output.value : connection.id
      if startswith(lower(connection.id), "${lower(request.target_resource_id)}/privateendpointconnections/") && (
        request.grafana == null ?
        lower(try(connection.properties.privateEndpoint.id, "")) == lower(local.physical_endpoint_ids[key]) :
        try(connection.properties.groupId, "") == request.grafana.group_id &&
        basename(try(connection.properties.privateEndpoint.id, "unresolved")) == request.grafana.physical_endpoint_name &&
        try(connection.properties.privateLinkServiceConnectionState.description, "") == request.grafana.request_message
      )
    ]
  }
}

resource "azapi_update_resource" "approval" {
  for_each    = var.connections
  type        = lookup(local.connection_types, each.value.target_type, local.connection_types.kusto)
  resource_id = length(local.matches[each.key]) == 1 ? local.matches[each.key][0] : "${each.value.target_resource_id}/privateEndpointConnections/unresolved"
  locks       = var.serialize_operations ? [each.value.target_resource_id] : null
  body = {
    properties = {
      privateLinkServiceConnectionState = {
        status      = "Approved"
        description = each.value.grafana == null ? each.value.description : each.value.grafana.request_message
      }
    }
  }
  lifecycle {
    precondition {
      condition     = each.value.grafana != null || can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Network/privateEndpoints/[^/]+$", local.physical_endpoint_ids[each.key]))
      error_message = "ADF did not return a physical PE resourceId. Supply its verified physical_private_endpoint_id explicitly; a guessed name is never accepted."
    }
    precondition {
      condition     = length(local.matches[each.key]) == 1
      error_message = "Expected exactly one connection for this explicit endpoint selector. Wait for provisioning or resolve ambiguity before this request can be approved."
    }
  }
}

# Once at creation, then only when the associated approval changes. Existing
# connections can leave this disabled unless network synchronization is needed.
resource "azapi_resource_action" "grafana_network_sync" {
  for_each    = { for key, request in var.connections : key => request.grafana if try(request.grafana.refresh_after_approval, false) }
  type        = "Microsoft.Dashboard/grafana@2025-08-01"
  resource_id = each.value.resource_id
  action      = "refreshManagedPrivateEndpoints"
  method      = "POST"
  when        = "apply"
  locks       = var.serialize_operations ? [each.value.resource_id] : null
  depends_on  = [azapi_update_resource.approval]
  lifecycle {
    replace_triggered_by = [azapi_update_resource.approval[each.key]]
  }
}
