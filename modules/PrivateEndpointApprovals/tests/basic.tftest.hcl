mock_provider "azapi" {}
run "empty_by_default" {
  command = plan
  assert {
    condition     = length(azapi_update_resource.approval) == 0 && length(azapi_resource_action.grafana_network_sync) == 0
    error_message = "No implicit approval or network action."
  }
}

run "physical_exact" {
  command = plan
  variables { connections = { "request" : { "selector" : "physical", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "physical_private_endpoint_id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  assert {
    condition     = azapi_update_resource.approval["request"].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one" && azapi_update_resource.approval["request"].body.properties.privateLinkServiceConnectionState.status == "Approved"
    error_message = "Approve only the exact physical endpoint connection."
  }
}

run "missing" {
  command = plan
  variables { connections = { "request" : { "selector" : "physical", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "physical_private_endpoint_id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "ambiguous" {
  command = plan
  variables { connections = { "request" : { "selector" : "physical", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "physical_private_endpoint_id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }, { "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/two", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "wrong_pe" {
  command = plan
  variables { connections = { "request" : { "selector" : "physical", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "physical_private_endpoint_id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical-other" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "adf_exact" {
  command = plan
  variables { connections = { "request" : { "selector" : "adf", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "adf_managed_private_endpoint_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.DataFactory/factories/adf/managedVirtualNetworks/default/managedPrivateEndpoints/mpe-adx" } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  override_data {
    target = data.azapi_resource.adf_endpoint["request"]
    values = { output = { "properties" : { "resourceId" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } } }
  }
  assert {
    condition     = azapi_update_resource.approval["request"].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one" && azapi_update_resource.approval["request"].body.properties.privateLinkServiceConnectionState.status == "Approved"
    error_message = "Approve only the exact physical endpoint connection."
  }
}

run "adf_missing_resource_id" {
  command = plan
  variables { connections = { "request" : { "selector" : "adf", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "adf_managed_private_endpoint_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.DataFactory/factories/adf/managedVirtualNetworks/default/managedPrivateEndpoints/mpe-adx" } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  override_data {
    target = data.azapi_resource.adf_endpoint["request"]
    values = { output = { "properties" : {} } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "grafana_exact" {
  command = plan
  variables { connections = { "request" : { "selector" : "grafana", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "grafana" : { "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Dashboard/grafana/grafana", "physical_endpoint_name" : "physical", "group_id" : "cluster", "request_message" : "correlation", "refresh_after_approval" : true } } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  assert {
    condition     = azapi_update_resource.approval["request"].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one" && azapi_update_resource.approval["request"].body.properties.privateLinkServiceConnectionState.status == "Approved"
    error_message = "Approve only the exact physical endpoint connection."
  }
  assert {
    condition     = azapi_update_resource.approval["request"].body.properties.privateLinkServiceConnectionState.description == "correlation" && azapi_resource_action.grafana_network_sync["request"].action == "refreshManagedPrivateEndpoints"
    error_message = "Keep the correlation message and explicitly synchronize Grafana."
  }
}

run "grafana_wrong_message" {
  command = plan
  variables { connections = { "request" : { "selector" : "grafana", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "grafana" : { "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Dashboard/grafana/grafana", "physical_endpoint_name" : "physical", "group_id" : "cluster", "request_message" : "correlation", "refresh_after_approval" : true } } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "other", "status" : "Pending" } } }] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "grafana_wrong_group" {
  command = plan
  variables { connections = { "request" : { "selector" : "grafana", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "grafana" : { "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Dashboard/grafana/grafana", "physical_endpoint_name" : "physical", "group_id" : "cluster", "request_message" : "correlation", "refresh_after_approval" : true } } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "blob", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "grafana_wrong_name" {
  command = plan
  variables { connections = { "request" : { "selector" : "grafana", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "grafana" : { "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Dashboard/grafana/grafana", "physical_endpoint_name" : "physical", "group_id" : "cluster", "request_message" : "correlation", "refresh_after_approval" : true } } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical-other" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}

run "grafana_ambiguous" {
  command = plan
  variables { connections = { "request" : { "selector" : "grafana", "target_type" : "kusto", "target_resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx", "grafana" : { "resource_id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Dashboard/grafana/grafana", "physical_endpoint_name" : "physical", "group_id" : "cluster", "request_message" : "correlation", "refresh_after_approval" : true } } } }
  override_data {
    target = data.azapi_resource_list.target_connections["request"]
    values = { output = { "value" : [{ "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }, { "id" : "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/monitor/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/two", "properties" : { "privateEndpoint" : { "id" : "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" }, "groupId" : "cluster", "privateLinkServiceConnectionState" : { "description" : "correlation", "status" : "Pending" } } }] } }
  }
  expect_failures = [azapi_update_resource.approval["request"]]
}
run "new_adf_id_can_be_unknown_at_plan" {
  command = plan
  module { source = "./tests/unknown_ids" }
  override_data {
    target = module.subject.data.azapi_resource.adf_endpoint["request"]
    values = { output = { properties = { resourceId = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } } }
  }
  override_data {
    target = module.subject.data.azapi_resource_list.target_connections["request"]
    values = { output = { value = [{
      id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Kusto/clusters/adx/privateEndpointConnections/one"
      properties = { privateEndpoint = { id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/physical" } }
    }] } }
  }
  assert {
    condition     = output.keys == ["request"]
    error_message = "Computed MPE IDs must not become for_each keys or decide membership."
  }
}
run "storage_connection_exact_scope" {
  command = plan
  variables {
    connections = {
      blob = {
        selector                     = "physical"
        target_type                  = "storage"
        target_resource_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/storage"
        physical_private_endpoint_id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/blob"
      }
    }
  }
  override_data {
    target = data.azapi_resource_list.target_connections["blob"]
    values = { output = { value = [{
      id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/test/providers/Microsoft.Storage/storageAccounts/storage/privateEndpointConnections/one"
      properties = { privateEndpoint = { id = "/subscriptions/22222222-2222-2222-2222-222222222222/resourceGroups/managed/providers/Microsoft.Network/privateEndpoints/blob" } }
    }] } }
  }
  assert {
    condition     = azapi_update_resource.approval["blob"].type == "Microsoft.Storage/storageAccounts/privateEndpointConnections@2024-01-01"
    error_message = "Storage approvals must use the correct child API."
  }
}
