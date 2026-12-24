mock_provider "grafana" {}
variables {
  org_id     = "1"
  folder_uid = "existing-folder"
  dashboards = {
    costs = "{\"id\":42,\"version\":9,\"uid\":\"costs-uid\",\"title\":\"Costs\",\"panels\":[]}"
    rates = "{\"uid\":\"rates-uid\",\"title\":\"Rates\",\"panels\":[]}"
  }
}
run "existing_folder_preserves_uids" {
  command = plan
  assert {
    condition     = length(grafana_folder.this) == 0 && length(grafana_dashboard.this) == 2
    error_message = "Use the existing folder without creating a competing owner."
  }
  assert {
    condition     = jsondecode(grafana_dashboard.this["costs"].config_json).uid == "costs-uid" && jsondecode(grafana_dashboard.this["costs"].config_json).id == null && jsondecode(grafana_dashboard.this["costs"].config_json).version == null && !grafana_dashboard.this["costs"].overwrite
    error_message = "Preserve UID, clear server fields and keep overwrite=false."
  }
}
run "managed_folder" {
  command = plan
  variables {
    manage_folder = true
    folder_title  = "Finance"
  }
  assert {
    condition     = grafana_folder.this[0].uid == var.folder_uid && grafana_folder.this[0].prevent_destroy_if_not_empty
    error_message = "Explicitly own the requested folder and protect its contents."
  }
}
run "missing_folder_title" {
  command = plan
  variables { manage_folder = true }
  expect_failures = [var.folder_title]
}
run "invalid_json" {
  command = plan
  variables { dashboards = { invalid = "not-json" } }
  expect_failures = [var.dashboards]
}
run "duplicate_uid" {
  command = plan
  variables {
    dashboards = {
      first  = "{\"uid\":\"same\",\"title\":\"A\"}"
      second = "{\"uid\":\"same\",\"title\":\"B\"}"
    }
  }
  expect_failures = [var.dashboards]
}
