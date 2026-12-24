mock_provider "azurerm" {}
mock_provider "time" {}
variables {
  name                = "testhub"
  resource_group_name = "rg-hub"
  location            = "germanywestcentral"
}

override_resource {
  target          = azurerm_eventhub.costs_ingestion[0]
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-hub/providers/Microsoft.EventHub/namespaces/evh-example/eventhubs/evh-costs-ingestion"
  }
}

override_resource {
  target          = azurerm_storage_container.this["config"]
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-hub/providers/Microsoft.Storage/storageAccounts/stexample/blobServices/default/containers/config"
  }
}

run "legacy_contract_preserved" {
  command = plan
  assert {
    condition     = azurerm_storage_blob.settings.name == "settings.json" && azurerm_storage_blob.settings.storage_container_id == azurerm_storage_container.this["config"].id
    error_message = "Hub settings must resolve to settings.json in the config container."
  }
  assert {
    condition     = azurerm_eventgrid_event_subscription.ingestion_to_eventhub[0].eventhub_id == azurerm_eventhub.costs_ingestion[0].id
    error_message = "Legacy ingestion must deliver directly to the costs Event Hub."
  }
  assert {
    condition     = length(azurerm_kusto_script.manifest_ingestion) == 0 && length(azurerm_data_factory_pipeline.prices) == 0 && length(azurerm_data_factory_managed_private_endpoint.outbound) == 0 && length(module.eventgrid_sender) == 0
    error_message = "New collection, network and delivery resources must be opt-in."
  }
  assert {
    condition     = azurerm_kusto_script.ingestion_setup[0].script_content == file("kql/ingestion_setup.kql") && azurerm_kusto_script.hub_setup[0].script_content == file("kql/hub_setup.kql") && jsondecode(azurerm_data_factory_pipeline.msexports_etl.activities_json) == jsondecode(file("pipelines/msexports_etl.json"))
    error_message = "Legacy script bytes and pipeline behavior must stay unchanged."
  }
}
run "independent_network_controls" {
  command = plan
  variables {
    enable_public_access                  = true
    storage_public_network_access_enabled = false
    adf_public_network_access_enabled     = false
    blob_delete_retention_days            = 7
    container_delete_retention_days       = 7
    storage_network_rules                 = { default_action = "Deny", bypass = ["AzureServices"] }
  }
  assert {
    condition     = !azurerm_storage_account.this.public_network_access_enabled && !azurerm_data_factory.this.public_network_enabled && azurerm_kusto_cluster.this[0].public_network_access_enabled
    error_message = "Per-component overrides must win while omitted settings inherit enable_public_access."
  }
  assert {
    condition     = length(azurerm_storage_account.this.network_rules) == 1 && azurerm_storage_account.this.network_rules[0].default_action == "Deny" && contains(azurerm_storage_account.this.network_rules[0].bypass, "AzureServices") && azurerm_storage_account.this.blob_properties[0].delete_retention_policy[0].days == 7 && azurerm_storage_account.this.blob_properties[0].container_delete_retention_policy[0].days == 7
    error_message = "Keep trusted services and soft-delete retention separate from public access."
  }
}
run "private_runtime_and_exact_endpoints" {
  command = plan
  variables {
    adf_managed_virtual_network_enabled = true
    adf_private_runtime_name            = "ir-existing-private"
    adf_managed_private_endpoints = {
      adx  = { name = "mpe-existing-adx", target = "adx" }
      blob = { name = "mpe-existing-blob", target = "storage_blob" }
      dfs  = { name = "mpe-existing-dfs", target = "storage_dfs" }
    }
  }
  assert {
    condition     = azurerm_data_factory.this.managed_virtual_network_enabled && azurerm_data_factory_integration_runtime_azure.private[0].virtual_network_enabled && azurerm_data_factory_linked_service_data_lake_storage_gen2.storage.integration_runtime_name == "ir-existing-private"
    error_message = "Storage linked service must use the declared private Azure IR."
  }
  assert {
    condition     = length(azurerm_data_factory_managed_private_endpoint.outbound) == 3 && azurerm_data_factory_managed_private_endpoint.outbound["adx"].subresource_name == "cluster" && azurerm_data_factory_managed_private_endpoint.outbound["dfs"].subresource_name == "dfs"
    error_message = "Create only the explicit ADX/Blob/DFS endpoints."
  }
}
run "private_ir_requires_managed_vnet" {
  command = plan
  variables { adf_private_runtime_name = "ir-private" }
  expect_failures = [var.adf_private_runtime_name]
}
run "manifest_requires_explicit_contract" {
  command = plan
  variables { collection_mode = "manifest" }
  expect_failures = [var.collection_mode]
}
run "sas_cannot_be_disabled_without_identity" {
  command = plan
  variables { eventhub_local_authentication_enabled = false }
  expect_failures = [var.eventhub_local_authentication_enabled]
}
run "manifest_management_configuration" {
  command = plan
  variables {
    collection_mode = "manifest"
    manifest_collection = {
      billing_account_id = "/providers/Microsoft.Billing/billingAccounts/test-account"
      billing_profile_id = "/providers/Microsoft.Billing/billingAccounts/test-account/billingProfiles/test-profile"
      costs_export_id    = "/providers/Microsoft.Billing/billingAccounts/test-account/providers/Microsoft.CostManagement/exports/daily-costs"
      prices_export_id   = "/providers/Microsoft.Billing/billingAccounts/test-account/billingProfiles/test-profile/providers/Microsoft.CostManagement/exports/daily-prices"
    }
    storage_replication_type               = "LRS"
    adx_sku_name                           = "Dev(No SLA)_Standard_D11_v2"
    adx_sku_capacity                       = 1
    adx_disk_encryption_enabled            = false
    adx_double_encryption_enabled          = false
    adf_managed_virtual_network_enabled    = true
    adf_private_runtime_name               = "ir-existing-private"
    eventgrid_delivery_identity_enabled    = true
    eventhub_local_authentication_enabled  = false
    eventhub_public_network_access_enabled = false
    eventhub_network_rules                 = { default_action = "Allow", trusted_service_access_enabled = true }
  }
  assert {
    condition     = local.manifest_mode && md5(local.manifest_script) == jsondecode(file("tests/fixtures/manifest-script-baseline.json")).md5
    error_message = "Canonical manifest KQL must reproduce the existing Platform script exactly."
  }
  assert {
    condition     = azurerm_eventgrid_event_subscription.manifests[0].delivery_identity[0].type == "SystemAssigned" && azurerm_eventgrid_event_subscription.ingestion_to_eventhub[0].delivery_identity[0].type == "SystemAssigned" && length(module.eventgrid_sender) == 1
    error_message = "Both ingestion subscriptions must use identity delivery and its Data Sender grant."
  }
  assert {
    condition = (
      module.eventgrid_sender[0].scope == azurerm_eventhub.costs_ingestion[0].id &&
      azurerm_eventgrid_event_subscription.ingestion_to_eventhub[0].eventhub_id == module.eventgrid_sender[0].scope &&
      azurerm_eventgrid_event_subscription.manifests[0].eventhub_id == module.eventgrid_sender[0].scope
    )
    error_message = "Manifest and parquet subscriptions must deliver to the Event Hub covered by the Data Sender grant."
  }
  assert {
    condition     = !azurerm_eventhub_namespace.this[0].public_network_access_enabled && !azurerm_eventhub_namespace.this[0].network_rulesets[0].public_network_access_enabled && azurerm_eventhub_namespace.this[0].network_rulesets[0].trusted_service_access_enabled && !azurerm_eventhub_namespace.this[0].local_authentication_enabled
    error_message = "Private Event Hubs must preserve trusted services and disable SAS at both network levels consistently."
  }
  assert {
    condition     = azurerm_kusto_cluster.this[0].sku[0].capacity == 1 && !azurerm_kusto_cluster.this[0].disk_encryption_enabled && !azurerm_kusto_cluster.this[0].double_encryption_enabled && azurerm_storage_account.this.account_replication_type == "LRS"
    error_message = "Management's existing capacity and encryption choices must not increase."
  }
  assert {
    condition     = azurerm_data_factory_linked_service_kusto.adx_status[0].integration_runtime_name == "ir-existing-private" && azurerm_data_factory_trigger_blob_event.msexports.activated && azurerm_data_factory_trigger_blob_event.prices[0].activated
    error_message = "Status queries use the chosen IR and both automatic triggers remain enabled by default."
  }
  assert {
    condition     = strcontains(azurerm_data_factory_pipeline.msexports_etl.activities_json, "expectedPriceExportId") && azurerm_data_factory_pipeline.msexports_etl.parameters["expectedPriceExportId"] == var.manifest_collection.prices_export_id && strcontains(azurerm_data_factory_pipeline.msexports_etl.activities_json, "ValidateCompleteExport") && strcontains(azurerm_data_factory_pipeline.prices[0].activities_json, "PlatformPriceExportStatus()")
    error_message = "Wait for the exact price export and verify ADX completeness before reporting success."
  }
}
