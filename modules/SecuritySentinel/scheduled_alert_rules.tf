locals {
  # AzureRM 4.80.0 EntityMappingType values, shared by mapping and grouping inputs.
  scheduled_alert_entity_types = [
    "Account", "AzureResource", "CloudApplication", "DNS", "File", "FileHash",
    "Host", "IP", "Mailbox", "MailCluster", "MailMessage", "Malware", "Process",
    "RegistryKey", "RegistryValue", "SecurityGroup", "SubmissionMail", "URL",
  ]
}

# Stable caller keys and Azure names. The workspace reference also orders rules
# after Sentinel onboarding; existing workspace/connector resources stay intact.
resource "azurerm_sentinel_alert_rule_scheduled" "this" {
  for_each = var.scheduled_alert_rules

  name                        = each.value.name
  log_analytics_workspace_id  = azurerm_sentinel_log_analytics_workspace_onboarding.sentinel.workspace_id
  display_name                = each.value.display_name
  description                 = each.value.description
  severity                    = each.value.severity
  query                       = each.value.query
  enabled                     = each.value.enabled
  query_frequency             = each.value.query_frequency
  query_period                = each.value.query_period
  trigger_operator            = each.value.trigger_operator
  trigger_threshold           = each.value.trigger_threshold
  tactics                     = each.value.tactics
  techniques                  = each.value.techniques
  alert_rule_template_guid    = each.value.alert_rule_template_guid
  alert_rule_template_version = each.value.alert_rule_template_version
  custom_details              = each.value.custom_details
  suppression_enabled         = false

  dynamic "entity_mapping" {
    for_each = each.value.entity_mappings
    content {
      entity_type = entity_mapping.value.entity_type

      dynamic "field_mapping" {
        for_each = entity_mapping.value.field_mappings
        content {
          identifier  = field_mapping.value.identifier
          column_name = field_mapping.value.column_name
        }
      }
    }
  }

  dynamic "event_grouping" {
    for_each = each.value.event_grouping[*]
    content {
      aggregation_method = event_grouping.value.aggregation_method
    }
  }

  dynamic "incident" {
    for_each = each.value.incident[*]
    content {
      create_incident_enabled = incident.value.create_incident_enabled

      grouping {
        enabled                 = incident.value.grouping.enabled
        lookback_duration       = incident.value.grouping.lookback_duration
        reopen_closed_incidents = incident.value.grouping.reopen_closed_incidents
        entity_matching_method  = incident.value.grouping.entity_matching_method
        by_entities             = incident.value.grouping.by_entities
        by_alert_details        = incident.value.grouping.by_alert_details
        by_custom_details       = incident.value.grouping.by_custom_details
      }
    }
  }
}
