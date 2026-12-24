###############################################################
# SecuritySentinel — dedicated LAW + Microsoft Sentinel (SOC)
###############################################################

variable "subscription_acronym" {
  type        = string
  nullable    = false
  description = "Subscription acronym (e.g. 'sec')."
}

variable "environment" {
  type        = string
  nullable    = false
  description = "Environment (prod/nprd)."
}

variable "region_code" {
  type        = string
  nullable    = false
  description = "Region short code (e.g. 'gwc')."
}

variable "workload" {
  type        = string
  default     = "01"
  nullable    = false
  description = "Workload/instance suffix for naming."
}

variable "location" {
  type        = string
  nullable    = false
  description = "Azure region."
}

variable "resource_group_name" {
  type        = string
  nullable    = false
  description = "Resource group hosting the Sentinel LAW."
}

###############################################################
# LOG ANALYTICS / SENTINEL
###############################################################
variable "log_retention_days" {
  type        = number
  default     = 90
  nullable    = false
  description = "Interactive retention (days) for the Sentinel workspace."
}

variable "daily_quota_gb" {
  type        = number
  default     = -1
  nullable    = false
  description = "Daily ingestion cap in GB. -1 = NO cap (recommended for a Sentinel workspace — a cap blinds the SOC on a spike)."
}

variable "law_internet_ingestion_enabled" {
  type        = bool
  default     = false
  nullable    = false
  description = "Allow public ingestion. false = private only (via AMPLS)."
}

variable "law_internet_query_enabled" {
  type        = bool
  default     = false
  nullable    = false
  description = "Allow public query. false = private only (via AMPLS)."
}

variable "law_local_authentication_disabled" {
  type        = bool
  default     = true
  nullable    = false
  description = "Disable workspace-key (local) auth → Entra ID only."
}

variable "enable_cmk" {
  type    = bool
  default = false
  # Only flips customer_managed_key_enabled on the onboarding — it provisions
  # NOTHING. CMK for Sentinel requires (heavy, ops-owned, out of this module):
  #   1. a Log Analytics DEDICATED CLUSTER with >= 100 GB/day commitment, CMK enabled on the cluster;
  #   2. this workspace LINKED to that cluster;
  #   3. a Key Vault (same region, soft-delete + purge protection) holding the key;
  #   4. the cluster's system-assigned identity granted wrap/unwrap on the key;
  #   5. the Azure Cosmos DB RP registered + a KV access policy for its principal.
  # Also: MS supports CMK onboarding only via REST/az CLI (not ARM), so the
  # azurerm flag may fail unless all of the above already exists. Leave false
  # unless you run a dedicated cluster — data is still encrypted at rest (MMK).
  nullable    = false
  description = "Customer-managed key for Sentinel onboarding. Requires a pre-existing CMK-enabled dedicated LA cluster (>=100 GB/day) + Key Vault — see comment. Leave false otherwise (MMK still encrypts at rest)."
}

###############################################################
# DATA CONNECTORS (opt-in — need tenant/subscription permissions)
###############################################################
variable "connectors" {
  type = object({
    entra_id           = optional(bool, false) # Microsoft Entra ID Protection alerts (not diagnostic sign-in/audit logs)
    defender_for_cloud = optional(bool, false) # Microsoft Defender for Cloud (subscription alerts)
  })
  default     = {}
  nullable    = false
  description = "Toggle Sentinel alert connectors: Entra ID Protection and Defender for Cloud. Off by default (permission-dependent); does not configure Entra diagnostic log exports."
}

variable "connector_tenant_id" {
  type        = string
  default     = null
  nullable    = true
  description = "Tenant id for the Entra ID Protection alerts connector. Null = current tenant."
}

variable "connector_subscription_id" {
  type        = string
  default     = null
  nullable    = true
  description = "Subscription id for the Defender for Cloud connector. Null = current subscription."
}

variable "tags" {
  type        = map(string)
  default     = {}
  nullable    = false
  description = "Tags."
}

variable "scheduled_alert_rules" {
  description = "Optional scheduled Sentinel rules keyed by stable Terraform keys. Names and KQL are caller-owned; rules default to disabled. query_period must be at least query_frequency."
  type = map(object({
    name                        = string
    display_name                = string
    description                 = optional(string)
    severity                    = string
    query                       = string
    enabled                     = optional(bool, false)
    query_frequency             = optional(string, "PT15M")
    query_period                = optional(string, "PT2H")
    trigger_operator            = optional(string, "GreaterThan")
    trigger_threshold           = optional(number, 0)
    tactics                     = optional(list(string), [])
    techniques                  = optional(list(string), [])
    alert_rule_template_guid    = optional(string)
    alert_rule_template_version = optional(string)
    custom_details              = optional(map(string), {})
    entity_mappings = optional(list(object({
      entity_type = string
      field_mappings = list(object({
        identifier  = string
        column_name = string
      }))
    })), [])
    event_grouping = optional(object({
      aggregation_method = string
    }))
    incident = optional(object({
      create_incident_enabled = bool
      grouping = object({
        enabled                 = optional(bool, true)
        lookback_duration       = optional(string, "PT2H")
        reopen_closed_incidents = optional(bool, false)
        entity_matching_method  = optional(string, "AllEntities")
        by_entities             = optional(list(string), [])
        by_alert_details        = optional(list(string), [])
        by_custom_details       = optional(list(string), [])
      })
    }))
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      trimspace(rule.name) != "" && trimspace(rule.display_name) != "" && trimspace(rule.query) != "", false
    )])
    error_message = "Each scheduled rule must have a non-null, nonblank name, display_name and query."
  }

  validation {
    condition     = try(length(distinct([for rule in var.scheduled_alert_rules : rule.name])) == length(var.scheduled_alert_rules), false)
    error_message = "Scheduled rule Azure names must be unique across scheduled_alert_rules."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      contains(["High", "Medium", "Low", "Informational"], rule.severity) &&
      contains(["Equal", "GreaterThan", "LessThan", "NotEqual"], rule.trigger_operator), false
    )])
    error_message = "severity must be High, Medium, Low or Informational; trigger_operator must be Equal, GreaterThan, LessThan or NotEqual."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      rule.trigger_threshold >= 0 && floor(rule.trigger_threshold) == rule.trigger_threshold, false
    )])
    error_message = "trigger_threshold must be a non-negative integer."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      length(rule.entity_mappings) <= 10 && alltrue([for mapping in rule.entity_mappings :
        contains(local.scheduled_alert_entity_types, mapping.entity_type) &&
        length(mapping.field_mappings) >= 1 && length(mapping.field_mappings) <= 3 &&
        alltrue([for field in mapping.field_mappings : try(trimspace(field.identifier) != "" && trimspace(field.column_name) != "", false)])
      ]), false
    )])
    error_message = "Use at most ten supported entity mappings, each with one to three nonblank identifier/column_name pairs."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      rule.event_grouping == null ? true : contains(["AlertPerResult", "SingleAlert"], rule.event_grouping.aggregation_method), false
    )])
    error_message = "event_grouping.aggregation_method must be AlertPerResult or SingleAlert."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      rule.incident == null ? true : (
        rule.incident.create_incident_enabled != null &&
        contains(["AnyAlert", "Selected", "AllEntities"], rule.incident.grouping.entity_matching_method) &&
        alltrue([for entity in rule.incident.grouping.by_entities : contains(local.scheduled_alert_entity_types, entity)]) &&
        alltrue([for detail in rule.incident.grouping.by_alert_details : contains(["DisplayName", "Severity"], detail)])
      ), false
    )])
    error_message = "incident requires create_incident_enabled and grouping; use a supported entity_matching_method, entity types and alert details (DisplayName or Severity)."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      rule.incident == null ? true : (
        rule.incident.grouping.entity_matching_method == "Selected" ?
        length(concat(rule.incident.grouping.by_entities, rule.incident.grouping.by_alert_details, rule.incident.grouping.by_custom_details)) > 0 :
        length(concat(rule.incident.grouping.by_entities, rule.incident.grouping.by_alert_details, rule.incident.grouping.by_custom_details)) == 0
      ), false
    )])
    error_message = "Grouping by_* selectors require entity_matching_method = Selected, which requires at least one selector."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      rule.incident == null ? true : alltrue([
        for key in rule.incident.grouping.by_custom_details : contains(keys(rule.custom_details), key)
      ]), false
    )])
    error_message = "Every grouping.by_custom_details key must exist in the rule's custom_details map."
  }

  validation {
    condition = alltrue([for rule in var.scheduled_alert_rules : try(
      (rule.alert_rule_template_guid == null || can(regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", rule.alert_rule_template_guid))) &&
      (rule.alert_rule_template_version == null || rule.alert_rule_template_guid != null), false
    )])
    error_message = "alert_rule_template_guid must be a UUID when supplied; alert_rule_template_version requires its GUID."
  }
}
