variable "collection_mode" {
  description = "legacy preserves the original collector; manifest validates complete cost/price exports and publishes lineage-aware functions."
  type        = string
  default     = "legacy"
  nullable    = false
  validation {
    condition     = contains(["legacy", "manifest"], var.collection_mode)
    error_message = "collection_mode must be legacy or manifest."
  }
  validation {
    condition     = var.collection_mode != "manifest" || (var.enable_data_explorer && var.manifest_collection != null)
    error_message = "Manifest collection requires Data Explorer and explicit manifest_collection billing/export IDs."
  }
}

variable "manifest_collection" {
  description = "Billing account/profile ARM IDs and exact cost/price export IDs. One cost/price export pair per hub; no environment IDs are embedded in the module. Prefixes are relative to msexports."
  type = object({
    billing_account_id = string
    billing_profile_id = string
    costs_export_id    = string
    prices_export_id   = string
    costs_blob_prefix  = optional(string, "dailyexport/")
    prices_blob_prefix = optional(string, "pricesexport/")
  })
  default = null
  validation {
    condition = var.manifest_collection == null ? true : (
      can(regex("(?i)^/providers/Microsoft\\.Billing/billingAccounts/[A-Za-z0-9_:.-]+$", var.manifest_collection.billing_account_id)) &&
      can(regex("(?i)^/providers/Microsoft\\.Billing/billingAccounts/[A-Za-z0-9_:.-]+/billingProfiles/[A-Za-z0-9_-]+$", var.manifest_collection.billing_profile_id)) &&
      startswith(lower(var.manifest_collection.billing_profile_id), "${lower(var.manifest_collection.billing_account_id)}/billingprofiles/") &&
      alltrue([for id in [var.manifest_collection.costs_export_id, var.manifest_collection.prices_export_id] :
        can(regex("(?i)^/providers/Microsoft\\.Billing/billingAccounts/[A-Za-z0-9_:.-]+(/billingProfiles/[A-Za-z0-9_-]+)?/providers/Microsoft\\.CostManagement/exports/[A-Za-z0-9_-]+$", id)) &&
        startswith(lower(id), "${lower(var.manifest_collection.billing_account_id)}/")
      ]) && startswith(lower(var.manifest_collection.prices_export_id), "${lower(var.manifest_collection.billing_profile_id)}/providers/microsoft.costmanagement/exports/")
    )
    error_message = "Manifest IDs must be valid billing ARM IDs; profile/exports must belong to the specified account and prices to the specified profile."
  }
  validation {
    condition = var.manifest_collection == null ? true : (
      alltrue([for prefix in [var.manifest_collection.costs_blob_prefix, var.manifest_collection.prices_blob_prefix] : can(regex("^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*/$", prefix))]) &&
      !startswith(var.manifest_collection.costs_blob_prefix, var.manifest_collection.prices_blob_prefix) &&
      !startswith(var.manifest_collection.prices_blob_prefix, var.manifest_collection.costs_blob_prefix)
    )
    error_message = "Cost/price blob prefixes must be non-overlapping relative paths ending in '/'."
  }
}

variable "manifest_resource_names" {
  description = "Names of manifest extension resources. Override to adopt existing resources; KQL table/function names stay fixed for database compatibility."
  type = object({
    ingestion_script   = optional(string, "manifest-ingestion")
    source_dataset     = optional(string, "ds_manifest_source")
    sink_dataset       = optional(string, "ds_manifest_sink")
    adx_linked_service = optional(string, "ls_adx_status")
    adx_status_dataset = optional(string, "ds_adx_status")
    event_subscription = optional(string, "manifests-to-eventhub")
    adf_viewer         = optional(string, "adf-manifest-viewer")
    prices_pipeline    = optional(string, "pricesheets_ETL")
    prices_trigger     = optional(string, "pricesheets_ManifestAdded")
  })
  default  = {}
  nullable = false
  validation {
    condition     = alltrue([for name in values(var.manifest_resource_names) : length(trimspace(name)) > 0])
    error_message = "Manifest resource names must be nonempty."
  }
}

variable "automatic_triggers_enabled" {
  description = "Enable automatic cost/price triggers. Default true preserves existing activation; false supports staged network/approval adoption."
  type        = bool
  default     = true
  nullable    = false
}

locals {
  manifest_mode = var.collection_mode == "manifest" && var.enable_data_explorer && var.manifest_collection != null
}
