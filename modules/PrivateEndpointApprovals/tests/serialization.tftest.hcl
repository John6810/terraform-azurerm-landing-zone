mock_provider "azapi" {}

variables {
  connections = {
    storage = {
      selector                     = "physical"
      target_type                  = "storage"
      target_resource_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/storage"
      physical_private_endpoint_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/blob"
    }
    grafana = {
      selector           = "grafana"
      target_type        = "kusto"
      target_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Kusto/clusters/adx"
      grafana = {
        resource_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Dashboard/grafana/grafana"
        physical_endpoint_name = "grafana-pe"
        group_id               = "cluster"
        request_message        = "grafana-correlation"
        refresh_after_approval = true
      }
    }
  }
}

# Existing connections are already Approved. These mocks test plan attributes,
# not whether Azure accepts replaying the approval or the Grafana action.
override_data {
  target = data.azapi_resource_list.target_connections["storage"]
  values = {
    output = { value = [{
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/storage/privateEndpointConnections/storage"
      properties = {
        privateEndpoint                   = { id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/blob" }
        privateLinkServiceConnectionState = { status = "Approved", description = "Approved by Terraform" }
      }
    }] }
  }
}

override_data {
  target = data.azapi_resource_list.target_connections["grafana"]
  values = {
    output = { value = [{
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/grafana"
      properties = {
        privateEndpoint                   = { id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/grafana-pe" }
        groupId                           = "cluster"
        privateLinkServiceConnectionState = { status = "Approved", description = "grafana-correlation" }
      }
    }] }
  }
}

run "default_preserves_target_locks" {
  command = plan
  assert {
    condition = (
      alltrue([for key, approval in azapi_update_resource.approval : approval.locks == tolist([var.connections[key].target_resource_id])]) &&
      azapi_resource_action.grafana_network_sync["grafana"].locks == tolist([var.connections.grafana.grafana.resource_id])
    )
    error_message = "Omitting serialize_operations must preserve target locks for both approvals and Grafana refresh."
  }
}

run "explicit_serialization_preserves_target_locks" {
  command = plan
  variables { serialize_operations = true }
  assert {
    condition = (
      alltrue([for key, approval in azapi_update_resource.approval : approval.locks == tolist([var.connections[key].target_resource_id])]) &&
      azapi_resource_action.grafana_network_sync["grafana"].locks == tolist([var.connections.grafana.grafana.resource_id])
    )
    error_message = "Explicit serialization must retain each approval target and the Grafana resource as locks."
  }
}

run "adopt_existing_unset_locks" {
  command = plan
  variables { serialize_operations = false }
  assert {
    condition = (
      length(azapi_update_resource.approval) == 2 &&
      alltrue([for approval in azapi_update_resource.approval : approval.locks == null]) &&
      length(azapi_resource_action.grafana_network_sync) == 1 &&
      azapi_resource_action.grafana_network_sync["grafana"].locks == null
    )
    error_message = "Adoption mode must keep the same tracked approvals and Grafana action with locks omitted (null), not an empty list."
  }
  assert {
    condition = (
      azapi_update_resource.approval["storage"].resource_id == "${var.connections.storage.target_resource_id}/privateEndpointConnections/storage" &&
      azapi_update_resource.approval["grafana"].resource_id == "${var.connections.grafana.target_resource_id}/privateEndpointConnections/grafana" &&
      alltrue([for approval in azapi_update_resource.approval : approval.body.properties.privateLinkServiceConnectionState.status == "Approved"]) &&
      azapi_update_resource.approval["storage"].body.properties.privateLinkServiceConnectionState.description == "Approved by Terraform" &&
      azapi_update_resource.approval["grafana"].body.properties.privateLinkServiceConnectionState.description == "grafana-correlation"
    )
    error_message = "Disabling serialization must preserve exact connection selectors and approval bodies for already-Approved connections."
  }
  assert {
    condition = (
      azapi_resource_action.grafana_network_sync["grafana"].resource_id == var.connections.grafana.grafana.resource_id &&
      azapi_resource_action.grafana_network_sync["grafana"].action == "refreshManagedPrivateEndpoints" &&
      azapi_resource_action.grafana_network_sync["grafana"].method == "POST" &&
      azapi_resource_action.grafana_network_sync["grafana"].when == "apply"
    )
    error_message = "Disabling locks must preserve the existing Grafana refresh action configuration."
  }
}

run "null_uses_serialized_default" {
  command = plan
  variables { serialize_operations = null }
  assert {
    condition = (
      alltrue([for key, approval in azapi_update_resource.approval : approval.locks == tolist([var.connections[key].target_resource_id])]) &&
      azapi_resource_action.grafana_network_sync["grafana"].locks == tolist([var.connections.grafana.grafana.resource_id])
    )
    error_message = "The non-nullable input must fall back to the serialized default when explicitly null."
  }
}
