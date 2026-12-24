mock_provider "azurerm" {}
mock_provider "azapi" {}
mock_provider "time" {}

variables {
  name                = "sqr-dimensions"
  location            = "germanywestcentral"
  resource_group_name = "rg-monitoring"
  law_id              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-monitoring/providers/Microsoft.OperationalInsights/workspaces/law"
  alerts = {
    sample = { kql = "Heartbeat | project Computer" }
  }
}

run "no_dimensions_by_default" {
  command = plan
  assert {
    condition     = length(azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension) == 0
    error_message = "Existing callers must retain an unsplit alert when dimensions are omitted."
  }
  assert {
    condition = (
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].name == "sqr-dimensions-sample" &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].scopes == tolist([var.law_id]) &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].query == var.alerts.sample.kql &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].time_aggregation_method == "Count" &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].auto_mitigation_enabled == false &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].evaluation_frequency == "PT5M" &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].window_duration == "PT15M"
    )
    error_message = "Adding dimension support must preserve the alert key, name, scope, query and existing defaults."
  }
}

run "explicit_empty_dimensions" {
  command = plan
  variables {
    alerts = { sample = { kql = "Heartbeat | project Computer", dimensions = [] } }
  }
  assert {
    condition     = length(azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension) == 0
    error_message = "An empty list must generate no dimension block."
  }
}

run "null_dimensions_use_empty_default" {
  command = plan
  variables {
    alerts = { sample = { kql = "Heartbeat | project Computer", dimensions = null } }
  }
  assert {
    condition     = length(azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension) == 0
    error_message = "Explicit null must use the optional field's empty-list default."
  }
}

run "wildcard_with_default_include_and_stateful_opt_in" {
  command = plan
  variables {
    alerts = { sample = {
      kql                     = "Heartbeat | project Computer"
      evaluation_frequency    = "PT1H"
      window_duration         = "PT1H"
      auto_mitigation_enabled = true
      dimensions              = [{ name = "Computer", values = ["*"] }]
    } }
  }
  assert {
    condition = (
      length(azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension) == 1 &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension[0].name == "Computer" &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension[0].operator == "Include" &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension[0].values == tolist(["*"]) &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].auto_mitigation_enabled == true &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].evaluation_frequency == "PT1H"
    )
    error_message = "The wildcard, default Include operator and explicit stateful settings must reach the alert unchanged."
  }
}

run "six_distinct_dimensions" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "datatable(D0:string, D1:string, D2:string, D3:string, D4:string, D5:string)['a','b','c','d','e','f']"
      dimensions = [for index in range(6) : { name = "D${index}", values = ["*"] }]
    } }
  }
  assert {
    condition     = azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension == var.alerts.sample.dimensions
    error_message = "All six dimensions, operators and values must be transmitted without alteration."
  }
}

run "exclude_values" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "Heartbeat | project Computer"
      dimensions = [{ name = "Computer", operator = "Exclude", values = ["test-host", "maintenance-host"] }]
    } }
  }
  assert {
    condition     = azurerm_monitor_scheduled_query_rules_alert_v2.this["sample"].criteria[0].dimension == var.alerts.sample.dimensions
    error_message = "Exclude and its explicit values must reach the dimension block unchanged."
  }
}

run "dimensions_are_scoped_to_each_alert" {
  command = plan
  variables {
    alerts = {
      first  = { kql = "Heartbeat | project Computer", dimensions = [{ name = "Computer", values = ["first-host"] }] }
      second = { kql = "Heartbeat | project Computer", dimensions = [{ name = "Computer", values = ["second-host"] }] }
      legacy = { kql = "Heartbeat | project Computer" }
    }
  }
  assert {
    condition = (
      length(azurerm_monitor_scheduled_query_rules_alert_v2.this) == 3 &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["first"].criteria[0].dimension == var.alerts.first.dimensions &&
      azurerm_monitor_scheduled_query_rules_alert_v2.this["second"].criteria[0].dimension == var.alerts.second.dimensions &&
      length(azurerm_monitor_scheduled_query_rules_alert_v2.this["legacy"].criteria[0].dimension) == 0
    )
    error_message = "Dimension names may be reused across alerts, and dimension settings must not leak into other rules."
  }
}

run "reject_invalid_dimension_operator" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "Heartbeat | project Computer"
      dimensions = [{ name = "Computer", operator = "Equals", values = ["*"] }]
    } }
  }
  expect_failures = [var.alerts]
}

run "reject_empty_dimension_values" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "Heartbeat | project Computer"
      dimensions = [{ name = "Computer", values = [] }]
    } }
  }
  expect_failures = [var.alerts]
}

run "reject_duplicate_dimension_names" {
  command = plan
  variables {
    alerts = { sample = {
      kql = "Heartbeat | project Computer"
      dimensions = [
        { name = "Computer", values = ["first-host"] },
        { name = "Computer", values = ["second-host"] }
      ]
    } }
  }
  expect_failures = [var.alerts]
}

run "reject_more_than_six_dimensions" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "Heartbeat | project Computer"
      dimensions = [for index in range(7) : { name = "D${index}", values = ["*"] }]
    } }
  }
  expect_failures = [var.alerts]
}

run "reject_empty_dimension_name" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "Heartbeat | project Computer"
      dimensions = [{ name = "", values = ["*"] }]
    } }
  }
  expect_failures = [var.alerts]
}

run "reject_whitespace_dimension_name" {
  command = plan
  variables {
    alerts = { sample = {
      kql        = "Heartbeat | project Computer"
      dimensions = [{ name = " \t ", values = ["*"] }]
    } }
  }
  expect_failures = [var.alerts]
}
