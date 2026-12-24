locals {
  lineage_columns = ["PlatformExportId", "PlatformExportRunId", "PlatformCopyRunId", "PlatformSourcePart"]
  lineage_schema  = join(",\n", [for name in local.lineage_columns : "    ${name}: string"])
  lineage_mapping = [for name in local.lineage_columns : { Column = name, Properties = { Field = name } }]

  # Canonical schemas and transformations. No parsing/rewriting of the legacy
  # monolithic KQL source: consumers depend on inputs, not source indentation.
  manifest_price_script = local.manifest_mode ? templatefile("${path.module}/kql/manifest/prices.kql.tftpl", {
    pricing_units        = file("${path.module}/kql/manifest/pricing-units.kql")
    lineage_schema       = local.lineage_schema
    price_raw_schema     = file("${path.module}/kql/manifest/prices-raw-schema.kql")
    price_raw_mapping    = jsonencode(concat(jsondecode(file("${path.module}/kql/manifest/prices-mapping.json")), local.lineage_mapping))
    price_transform_body = file("${path.module}/kql/manifest/prices-transform.kql")
    retention_days       = min(var.adx_soft_delete_days, 45)
  }) : null
  manifest_script = local.manifest_mode ? replace(templatefile("${path.module}/kql/manifest/ingestion.kql.tftpl", {
    price_script   = local.manifest_price_script
    raw_schema     = file("${path.module}/kql/manifest/costs-raw-schema.kql")
    final_schema   = file("${path.module}/kql/manifest/costs-final-schema.kql")
    lineage_schema = local.lineage_schema
    raw_mapping    = jsonencode(concat(jsondecode(file("${path.module}/kql/manifest/costs-mapping.json")), local.lineage_mapping))
    transform_body = file("${path.module}/kql/manifest/costs-transform.kql")
    retention_days = var.adx_soft_delete_days
  }), "\r\n", "\n") : null

  # Match Management's existing CRLF ingestion script during adoption. The
  # original legacy mode remains byte-for-byte unchanged. Other new scripts
  # use stable LF bytes, so checkout line endings do not trigger updates.
  ingestion_setup_content = local.manifest_mode ? replace(replace(file("${path.module}/kql/ingestion_setup.kql"), "\r\n", "\n"), "\n", "\r\n") : file("${path.module}/kql/ingestion_setup.kql")
  hub_setup_content = local.manifest_mode ? replace(join("\n\n", [
    file("${path.module}/kql/hub_setup.kql"),
    "// Platform manifest schema: ${azurerm_kusto_script.manifest_ingestion[0].force_an_update_when_value_changed}",
    file("${path.module}/kql/manifest/costs.kql"),
    file("${path.module}/kql/manifest/savings.kql"),
  ]), "\r\n", "\n") : file("${path.module}/kql/hub_setup.kql")

  manifest_pipeline_datasets = local.manifest_mode ? {
    manifest_source_dataset = azurerm_data_factory_custom_dataset.manifest_source[0].name
    manifest_sink_dataset   = azurerm_data_factory_custom_dataset.manifest_sink[0].name
    adx_status_dataset      = azurerm_data_factory_custom_dataset.adx_status[0].name
    source_dataset          = azurerm_data_factory_dataset_parquet.msexports.name
    sink_dataset            = azurerm_data_factory_dataset_parquet.ingestion.name
  } : {}
  manifest_pipeline_annotations = local.manifest_mode ? [
    "Manifest collection",
    "Schema: ${azurerm_kusto_script.hub_setup[0].force_an_update_when_value_changed}",
    "Routing: ${azurerm_eventgrid_event_subscription.manifests[0].name}",
    "Validation: ${azurerm_kusto_database_principal_assignment.manifest_status_viewer[0].name}",
    "ADX: ${azurerm_data_factory_custom_dataset.adx_status[0].name}",
  ] : null
}

resource "azurerm_kusto_script" "manifest_ingestion" {
  count                              = local.manifest_mode ? 1 : 0
  name                               = var.manifest_resource_names.ingestion_script
  database_id                        = azurerm_kusto_database.ingestion[0].id
  script_content                     = local.manifest_script
  continue_on_errors_enabled         = false
  force_an_update_when_value_changed = md5(local.manifest_script)
  depends_on                         = [azurerm_kusto_script.ingestion_setup]
}

resource "azurerm_data_factory_custom_dataset" "manifest_source" {
  count           = local.manifest_mode ? 1 : 0
  name            = var.manifest_resource_names.source_dataset
  data_factory_id = azurerm_data_factory.this.id
  type            = "Json"
  description     = "Cost Management manifest listing all expected partitions."
  linked_service { name = azurerm_data_factory_linked_service_data_lake_storage_gen2.storage.name }
  parameters = { folderPath = "" }
  type_properties_json = jsonencode({
    location = {
      type       = "AzureBlobFSLocation", fileSystem = "msexports"
      folderPath = { value = "@dataset().folderPath", type = "Expression" }
      fileName   = "manifest.json"
    }
    encodingName = "UTF-8"
  })
}
resource "azurerm_data_factory_custom_dataset" "manifest_sink" {
  count           = local.manifest_mode ? 1 : 0
  name            = var.manifest_resource_names.sink_dataset
  data_factory_id = azurerm_data_factory.this.id
  type            = "Json"
  description     = "Manifest published only after all partitions pass validation."
  linked_service { name = azurerm_data_factory_linked_service_data_lake_storage_gen2.storage.name }
  parameters = { folderPath = "" }
  type_properties_json = jsonencode({
    location = {
      type       = "AzureBlobFSLocation", fileSystem = "ingestion"
      folderPath = { value = "@dataset().folderPath", type = "Expression" }
      fileName   = "manifest.json"
    }
    encodingName = "UTF-8"
  })
}
resource "azurerm_data_factory_linked_service_kusto" "adx_status" {
  count                    = local.manifest_mode ? 1 : 0
  name                     = var.manifest_resource_names.adx_linked_service
  data_factory_id          = azurerm_data_factory.this.id
  integration_runtime_name = local.adf_runtime_name
  kusto_endpoint           = trimsuffix(azurerm_kusto_cluster.this[0].uri, "/")
  kusto_database_name      = azurerm_kusto_database.ingestion[0].name
  use_managed_identity     = true
}
resource "azurerm_data_factory_custom_dataset" "adx_status" {
  count                = local.manifest_mode ? 1 : 0
  name                 = var.manifest_resource_names.adx_status_dataset
  data_factory_id      = azurerm_data_factory.this.id
  type                 = "AzureDataExplorerTable"
  type_properties_json = "{}"
  linked_service { name = azurerm_data_factory_linked_service_kusto.adx_status[0].name }
}
resource "azurerm_eventgrid_event_subscription" "manifests" {
  count                = local.manifest_mode ? 1 : 0
  name                 = var.manifest_resource_names.event_subscription
  scope                = azurerm_storage_account.this.id
  eventhub_id          = var.eventgrid_delivery_identity_enabled ? module.eventgrid_sender[0].scope : azurerm_eventhub.costs_ingestion[0].id
  included_event_types = ["Microsoft.Storage.BlobCreated"]
  dynamic "delivery_identity" {
    for_each = var.eventgrid_delivery_identity_enabled ? [1] : []
    content { type = "SystemAssigned" }
  }
  subject_filter {
    subject_begins_with = "/blobServices/default/containers/ingestion/blobs/manifests/"
    subject_ends_with   = "/manifest.json"
  }
  depends_on = [azurerm_kusto_script.manifest_ingestion, azurerm_eventgrid_system_topic.this]
}
resource "azurerm_kusto_database_principal_assignment" "manifest_status_viewer" {
  count               = local.manifest_mode ? 1 : 0
  name                = var.manifest_resource_names.adf_viewer
  resource_group_name = var.resource_group_name
  cluster_name        = azurerm_kusto_cluster.this[0].name
  database_name       = azurerm_kusto_database.ingestion[0].name
  tenant_id           = azurerm_data_factory.this.identity[0].tenant_id
  principal_id        = azurerm_data_factory.this.identity[0].principal_id
  principal_type      = "App"
  role                = "Viewer"
}

resource "azurerm_data_factory_pipeline" "prices" {
  count           = local.manifest_mode ? 1 : 0
  name            = var.manifest_resource_names.prices_pipeline
  data_factory_id = azurerm_data_factory.this.id
  activities_json = templatefile("${path.module}/pipelines/pricesheets_manifest.json.tftpl", local.manifest_pipeline_datasets)
  variables       = { exportStatus = "pending" }
  parameters = {
    folderPath       = ""
    datasetType      = "prices"
    datasetVersion   = "2023-05-01"
    expectedExportId = var.manifest_collection.prices_export_id
  }
  annotations = local.manifest_pipeline_annotations
}
resource "azurerm_data_factory_trigger_blob_event" "prices" {
  count                 = local.manifest_mode ? 1 : 0
  name                  = var.manifest_resource_names.prices_trigger
  data_factory_id       = azurerm_data_factory.this.id
  storage_account_id    = azurerm_storage_account.this.id
  events                = ["Microsoft.Storage.BlobCreated"]
  blob_path_begins_with = "/msexports/blobs/${var.manifest_collection.prices_blob_prefix}"
  blob_path_ends_with   = "manifest.json"
  ignore_empty_blobs    = true
  activated             = var.automatic_triggers_enabled
  pipeline {
    name       = azurerm_data_factory_pipeline.prices[0].name
    parameters = { folderPath = "@triggerBody().folderPath" }
  }
  depends_on = [module.adf_storage_blob]
}

output "collection_contract" {
  description = "Collection mode and canonical script fingerprints for operational adoption."
  value = {
    mode                  = var.collection_mode
    manifest_script_md5   = local.manifest_mode ? md5(local.manifest_script) : null
    ingestion_script_md5  = md5(local.ingestion_setup_content)
    automatic_triggers_on = var.automatic_triggers_enabled
  }
}
