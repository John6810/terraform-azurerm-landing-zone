mock_provider "azurerm" {}
mock_provider "time" {}

variables {
  name                                = "testhub"
  resource_group_name                 = "rg-hub"
  location                            = "germanywestcentral"
  enable_data_explorer                = true
  eventgrid_delivery_identity_enabled = true
}

# Override only Azure-computed source IDs; the RoleAssignment child is real
# module composition so assertions exercise its actual planned attributes.
override_resource {
  target          = azurerm_eventhub.costs_ingestion[0]
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-hub/providers/Microsoft.EventHub/namespaces/evh-test/eventhubs/costs"
  }
}
override_resource {
  target          = azurerm_eventgrid_system_topic.this
  override_during = plan
  values = {
    identity = {
      type         = "SystemAssigned"
      principal_id = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
      tenant_id    = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    }
  }
}

run "default_delivery_role_description" {
  command = plan
  assert {
    condition     = length(module.eventgrid_sender) == 1 && module.eventgrid_sender[0].description == "Event Grid sends ingestion notifications using its managed identity."
    error_message = "Omitting the description input must retain the current generic description on the role assignment."
  }
}

run "preserve_existing_delivery_role_description" {
  command = plan
  variables {
    eventgrid_delivery_role_description = "FinOps Event Grid sends ingestion notifications using its managed identity."
  }
  assert {
    condition     = module.eventgrid_sender[0].description == "FinOps Event Grid sends ingestion notifications using its managed identity."
    error_message = "The historical description must reach the actual role assignment unchanged."
  }
  assert {
    condition = (
      length(module.eventgrid_sender) == 1 &&
      module.eventgrid_sender[0].role_definition_name == "Azure Event Hubs Data Sender" &&
      module.eventgrid_sender[0].principal_type == "ServicePrincipal" &&
      module.eventgrid_sender[0].principal_id == "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa" &&
      module.eventgrid_sender[0].scope == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-hub/providers/Microsoft.EventHub/namespaces/evh-test/eventhubs/costs"
    )
    error_message = "Overriding the description must preserve the sender's instance, role, principal and Event Hub scope."
  }
}

run "null_delivery_role_description_uses_default" {
  command = plan
  variables {
    eventgrid_delivery_role_description = null
  }
  assert {
    condition     = module.eventgrid_sender[0].description == "Event Grid sends ingestion notifications using its managed identity."
    error_message = "The non-nullable input must fall back to its generic default when explicitly null."
  }
}
