# Plan-only contract tests; no Azure calls, import or persisted consumer state.
mock_provider "azurerm" {}
mock_provider "time" {}
mock_provider "random" {}

override_resource {
  target          = module.law.azurerm_log_analytics_workspace.this
  override_during = plan
  values = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-sec-prod-gwc-sentinel/providers/Microsoft.OperationalInsights/workspaces/law-sec-prod-gwc-01"
    workspace_id = "00000000-0000-0000-0000-000000000010"
  }
}

variables {
  subscription_acronym = "sec"
  environment          = "prod"
  region_code          = "gwc"
  location             = "germanywestcentral"
  resource_group_name  = "rg-sec-prod-gwc-sentinel"
}

run "empty_default_preserves_existing_contract" {
  command = plan
  assert {
    condition = (
      length(azurerm_sentinel_alert_rule_scheduled.this) == 0 &&
      output.scheduled_alert_rule_ids == {} &&
      length(azurerm_sentinel_data_connector_azure_active_directory.entra) == 0 &&
      length(azurerm_sentinel_data_connector_azure_security_center.defender) == 0 &&
      output.law_name == "law-sec-prod-gwc-01" &&
      output.resource_group_name == "rg-sec-prod-gwc-sentinel" &&
      output.law_id == azurerm_sentinel_log_analytics_workspace_onboarding.sentinel.workspace_id &&
      output.law_workspace_id == "00000000-0000-0000-0000-000000000010" &&
      azurerm_sentinel_log_analytics_workspace_onboarding.sentinel.customer_managed_key_enabled == false
    )
    error_message = "Existing callers must keep the workspace, onboarding, connector defaults and historical outputs with no scheduled rules."
  }
}

run "explicit_null_map_uses_empty_default" {
  command = plan
  variables {
    scheduled_alert_rules = null
  }
  assert {
    condition     = length(azurerm_sentinel_alert_rule_scheduled.this) == 0 && output.scheduled_alert_rule_ids == {}
    error_message = "A non-nullable map with an empty default must create no rules for explicit null."
  }
}

run "minimal_rule_is_disabled_and_uses_onboarding" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
      }
    }
  }
  override_resource {
    target          = azurerm_sentinel_alert_rule_scheduled.this["audit"]
    override_during = plan
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-sec-prod-gwc-sentinel/providers/Microsoft.OperationalInsights/workspaces/law-sec-prod-gwc-01/providers/Microsoft.SecurityInsights/alertRules/10000000-0000-0000-0000-000000000001"
    }
  }
  assert {
    condition = (
      keys(azurerm_sentinel_alert_rule_scheduled.this) == ["audit"] &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].name == var.scheduled_alert_rules.audit.name &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].display_name == var.scheduled_alert_rules.audit.display_name &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].query == var.scheduled_alert_rules.audit.query &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].severity == "Medium" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].log_analytics_workspace_id == azurerm_sentinel_log_analytics_workspace_onboarding.sentinel.workspace_id &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].enabled == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].suppression_enabled == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].query_frequency == "PT15M" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].query_period == "PT2H" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].trigger_operator == "GreaterThan" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].trigger_threshold == 0
    )
    error_message = "Minimal rules must preserve caller fields, bind to onboarding and remain disabled without suppression."
  }
  assert {
    condition = (
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].entity_mapping) == 0 &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].event_grouping) == 0 &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].incident) == 0 &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].alert_rule_template_guid == null &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].alert_rule_template_version == null &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].description == null &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].tactics) == 0 &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].techniques) == 0 &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].custom_details) == 0
    )
    error_message = "Unspecified enrichment, optional nested blocks and template metadata must not be synthesized."
  }
  assert {
    condition = output.scheduled_alert_rule_ids == {
      audit = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-sec-prod-gwc-sentinel/providers/Microsoft.OperationalInsights/workspaces/law-sec-prod-gwc-01/providers/Microsoft.SecurityInsights/alertRules/10000000-0000-0000-0000-000000000001"
    }
    error_message = "The output must map the caller key to the resource's Azure ID."
  }
}

run "complete_rule_preserves_enrichment_and_selected_grouping" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name                        = "10000000-0000-0000-0000-000000000001"
        display_name                = "Audit fixture"
        description                 = "Consumer-owned query; fixture only."
        severity                    = "High"
        query                       = "datatable(TimeGenerated:datetime, AuditEventId:string, AadUserId:string, TenantId:string, SourceIp:string) []"
        enabled                     = false
        query_frequency             = "PT15M"
        query_period                = "PT2H"
        trigger_operator            = "NotEqual"
        trigger_threshold           = 2
        tactics                     = ["Persistence", "PrivilegeEscalation"]
        techniques                  = ["T1098", "T1098.001"]
        alert_rule_template_guid    = "20000000-0000-0000-0000-000000000001"
        alert_rule_template_version = "1.0.2"
        custom_details              = { AuditEventId = "AuditEventId" }
        entity_mappings = [
          { entity_type = "Account", field_mappings = [
            { identifier = "AadUserId", column_name = "AadUserId" },
            { identifier = "AadTenantId", column_name = "TenantId" },
          ] },
          { entity_type = "IP", field_mappings = [{ identifier = "Address", column_name = "SourceIp" }] },
        ]
        event_grouping = { aggregation_method = "AlertPerResult" }
        incident = {
          create_incident_enabled = true
          grouping = {
            enabled                 = true
            lookback_duration       = "PT2H"
            reopen_closed_incidents = false
            entity_matching_method  = "Selected"
            by_custom_details       = ["AuditEventId"]
          }
        }
      }
    }
  }
  assert {
    condition = (
      azurerm_sentinel_alert_rule_scheduled.this["audit"].description == var.scheduled_alert_rules.audit.description &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].query == var.scheduled_alert_rules.audit.query &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].severity == "High" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].trigger_operator == "NotEqual" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].trigger_threshold == 2 &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].tactics == toset(var.scheduled_alert_rules.audit.tactics) &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].techniques == toset(var.scheduled_alert_rules.audit.techniques) &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].custom_details == var.scheduled_alert_rules.audit.custom_details &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].alert_rule_template_guid == var.scheduled_alert_rules.audit.alert_rule_template_guid &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].alert_rule_template_version == "1.0.2" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].enabled == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].suppression_enabled == false
    )
    error_message = "Complete rule fields must be transmitted without activation or query suppression."
  }
  assert {
    condition = azurerm_sentinel_alert_rule_scheduled.this["audit"].entity_mapping == tolist([
      for mapping in var.scheduled_alert_rules.audit.entity_mappings : {
        entity_type   = mapping.entity_type
        field_mapping = mapping.field_mappings
      }
    ])
    error_message = "Plural input mappings must become the provider's singular entity_mapping/field_mapping blocks."
  }
  assert {
    condition = (
      azurerm_sentinel_alert_rule_scheduled.this["audit"].event_grouping == tolist([{ aggregation_method = "AlertPerResult" }]) &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].incident) == 1 &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].create_incident_enabled == true &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping) == 1 &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].enabled == true &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].lookback_duration == "PT2H" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].reopen_closed_incidents == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].entity_matching_method == "Selected" &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].by_entities) == 0 &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].by_alert_details) == 0 &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].by_custom_details == tolist(["AuditEventId"])
    )
    error_message = "Incident grouping must use exactly AuditEventId, preserving event grouping and supplied settings."
  }
}

run "optional_nulls_and_incident_grouping_defaults" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name                        = "10000000-0000-0000-0000-000000000001"
        display_name                = "Audit fixture"
        severity                    = "Low"
        query                       = "AuditLogs | where false"
        enabled                     = null
        entity_mappings             = null
        event_grouping              = null
        alert_rule_template_guid    = null
        alert_rule_template_version = null
        incident                    = { create_incident_enabled = false, grouping = {} }
      }
    }
  }
  assert {
    condition = (
      azurerm_sentinel_alert_rule_scheduled.this["audit"].enabled == false &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].entity_mapping) == 0 &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].event_grouping) == 0 &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].create_incident_enabled == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].enabled == true &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].lookback_duration == "PT2H" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].reopen_closed_incidents == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].entity_matching_method == "AllEntities" &&
      length(azurerm_sentinel_alert_rule_scheduled.this["audit"].incident[0].grouping[0].by_custom_details) == 0
    )
    error_message = "Optional nulls must retain defaults; a supplied incident must emit its required grouping with module defaults."
  }
}

run "multiple_rules_keep_caller_keys" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        description  = "Original query"
      }
      signins = {
        name            = "10000000-0000-0000-0000-000000000002"
        display_name    = "Sign-in fixture"
        severity        = "Informational"
        query           = "SigninLogs | where false"
        query_frequency = "PT1H"
        query_period    = "P1D"
        event_grouping  = { aggregation_method = "SingleAlert" }
        incident        = { create_incident_enabled = true, grouping = { entity_matching_method = "AnyAlert" } }
      }
    }
  }
  assert {
    condition = (
      keys(azurerm_sentinel_alert_rule_scheduled.this) == ["audit", "signins"] &&
      keys(output.scheduled_alert_rule_ids) == ["audit", "signins"] &&
      alltrue([for key, rule in azurerm_sentinel_alert_rule_scheduled.this :
        rule.name == var.scheduled_alert_rules[key].name && rule.enabled == false &&
        rule.log_analytics_workspace_id == azurerm_sentinel_log_analytics_workspace_onboarding.sentinel.workspace_id
      ]) &&
      azurerm_sentinel_alert_rule_scheduled.this["signins"].query_frequency == "PT1H" &&
      azurerm_sentinel_alert_rule_scheduled.this["signins"].query_period == "P1D"
    )
    error_message = "Rules must be indexed by caller keys, preserve Azure names, default to disabled and accept provider duration forms."
  }
}

run "content_and_activation_changes_keep_identity" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false | project TimeGenerated, Id"
        description  = "Updated query"
        enabled      = true
      }
      signins = {
        name            = "10000000-0000-0000-0000-000000000002"
        display_name    = "Sign-in fixture"
        severity        = "Informational"
        query           = "SigninLogs | where false"
        query_frequency = "PT1H"
        query_period    = "P1D"
        event_grouping  = { aggregation_method = "SingleAlert" }
        incident        = { create_incident_enabled = true, grouping = { entity_matching_method = "AnyAlert" } }
      }
    }
  }
  assert {
    condition = (
      keys(azurerm_sentinel_alert_rule_scheduled.this) == ["audit", "signins"] &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].name == "10000000-0000-0000-0000-000000000001" &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].log_analytics_workspace_id == output.law_id &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].enabled == true &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].suppression_enabled == false &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].query == var.scheduled_alert_rules.audit.query &&
      azurerm_sentinel_alert_rule_scheduled.this["audit"].description == "Updated query" &&
      azurerm_sentinel_alert_rule_scheduled.this["signins"].enabled == false &&
      azurerm_sentinel_alert_rule_scheduled.this["signins"].name == "10000000-0000-0000-0000-000000000002"
    )
    error_message = "Changing enabled, query or description must preserve the keys, Azure names and workspace binding."
  }
}

run "reject_blank_name" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = " "
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_blank_display_name" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = " "
        severity     = "Medium"
        query        = "AuditLogs | where false"
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_blank_query" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = " "
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_severity" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Critical"
        query        = "AuditLogs | where false"
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_operator" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name             = "10000000-0000-0000-0000-000000000001"
        display_name     = "Audit fixture"
        severity         = "Medium"
        query            = "AuditLogs | where false"
        trigger_operator = "AtLeast"
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_negative_threshold" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name              = "10000000-0000-0000-0000-000000000001"
        display_name      = "Audit fixture"
        severity          = "Medium"
        query             = "AuditLogs | where false"
        trigger_threshold = -1
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_fractional_threshold" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name              = "10000000-0000-0000-0000-000000000001"
        display_name      = "Audit fixture"
        severity          = "Medium"
        query             = "AuditLogs | where false"
        trigger_threshold = 0.5
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_too_many_entity_mappings" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name            = "10000000-0000-0000-0000-000000000001"
        display_name    = "Audit fixture"
        severity        = "Medium"
        query           = "AuditLogs | where false"
        entity_mappings = [for i in range(11) : { entity_type = "Account", field_mappings = [{ identifier = "Name", column_name = "AccountName" }] }]
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_missing_mapping_identifiers" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name            = "10000000-0000-0000-0000-000000000001"
        display_name    = "Audit fixture"
        severity        = "Medium"
        query           = "AuditLogs | where false"
        entity_mappings = [{ entity_type = "Account", field_mappings = [] }]
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_too_many_mapping_identifiers" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name            = "10000000-0000-0000-0000-000000000001"
        display_name    = "Audit fixture"
        severity        = "Medium"
        query           = "AuditLogs | where false"
        entity_mappings = [{ entity_type = "Account", field_mappings = [for i in range(4) : { identifier = "Name", column_name = "AccountName" }] }]
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_entity_type" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name            = "10000000-0000-0000-0000-000000000001"
        display_name    = "Audit fixture"
        severity        = "Medium"
        query           = "AuditLogs | where false"
        entity_mappings = [{ entity_type = "User", field_mappings = [{ identifier = "Name", column_name = "AccountName" }] }]
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_blank_mapping_column" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name            = "10000000-0000-0000-0000-000000000001"
        display_name    = "Audit fixture"
        severity        = "Medium"
        query           = "AuditLogs | where false"
        entity_mappings = [{ entity_type = "Account", field_mappings = [{ identifier = "Name", column_name = " " }] }]
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_event_grouping" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name           = "10000000-0000-0000-0000-000000000001"
        display_name   = "Audit fixture"
        severity       = "Medium"
        query          = "AuditLogs | where false"
        event_grouping = { aggregation_method = "PerEvent" }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_matching_method" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        incident     = { create_incident_enabled = true, grouping = { entity_matching_method = "All" } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_unknown_custom_detail" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        incident     = { create_incident_enabled = true, grouping = { entity_matching_method = "Selected", by_custom_details = ["MissingKey"] } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_custom_selector_without_selected_method" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name           = "10000000-0000-0000-0000-000000000001"
        display_name   = "Audit fixture"
        severity       = "Medium"
        query          = "AuditLogs | where false"
        custom_details = { AuditEventId = "AuditEventId" }
        incident       = { create_incident_enabled = true, grouping = { by_custom_details = ["AuditEventId"] } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_entity_selector_without_selected_method" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        incident     = { create_incident_enabled = true, grouping = { by_entities = ["Account"] } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_alert_selector_without_selected_method" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        incident     = { create_incident_enabled = true, grouping = { entity_matching_method = "AnyAlert", by_alert_details = ["Severity"] } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_selected_without_selector" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        incident     = { create_incident_enabled = true, grouping = { entity_matching_method = "Selected" } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_alert_detail" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name         = "10000000-0000-0000-0000-000000000001"
        display_name = "Audit fixture"
        severity     = "Medium"
        query        = "AuditLogs | where false"
        incident     = { create_incident_enabled = true, grouping = { entity_matching_method = "Selected", by_alert_details = ["Description"] } }
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_template_version_without_guid" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name                        = "10000000-0000-0000-0000-000000000001"
        display_name                = "Audit fixture"
        severity                    = "Medium"
        query                       = "AuditLogs | where false"
        alert_rule_template_version = "1.0.2"
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_invalid_template_guid" {
  command = plan
  variables {
    scheduled_alert_rules = {
      audit = {
        name                     = "10000000-0000-0000-0000-000000000001"
        display_name             = "Audit fixture"
        severity                 = "Medium"
        query                    = "AuditLogs | where false"
        alert_rule_template_guid = "not-a-guid"
      }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}

run "reject_duplicate_azure_name" {
  command = plan
  variables {
    scheduled_alert_rules = {
      first  = { name = "10000000-0000-0000-0000-000000000001", display_name = "Audit fixture", severity = "Medium", query = "AuditLogs | where false" }
      second = { name = "10000000-0000-0000-0000-000000000001", display_name = "Audit fixture", severity = "Medium", query = "AuditLogs | where false" }
    }
  }
  expect_failures = [var.scheduled_alert_rules]
}
