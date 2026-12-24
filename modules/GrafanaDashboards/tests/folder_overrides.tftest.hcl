mock_provider "grafana" {}

variables {
  org_id     = "1"
  folder_uid = "ffsy2p2y3ruv4a"
  dashboards = {
    costs = jsonencode({ uid = "costs-uid", title = "Costs", panels = [] })
    rates = jsonencode({ uid = "rates-uid", title = "Rates", panels = [] })
    credentials = jsonencode({
      id = 74, version = 11, uid = "jol5xt8", title = "Credential expiry", panels = [], tags = ["Management"]
    })
  }
}

run "default_folder_for_every_dashboard" {
  command = plan
  assert {
    condition = (
      length(grafana_folder.this) == 0 &&
      length(grafana_dashboard.this) == 3 &&
      alltrue([for dashboard in grafana_dashboard.this : dashboard.folder == var.folder_uid]) &&
      output.folder_uid == var.folder_uid
    )
    error_message = "Without overrides, every dashboard must retain the default external folder and no folder may be managed."
  }
}

run "credentials_override_preserves_other_dashboards" {
  command = plan
  variables {
    dashboard_folder_uids = { credentials = "cfsyal3m0prlsb" }
  }
  assert {
    condition = (
      length(grafana_folder.this) == 0 &&
      length(grafana_dashboard.this) == 3 &&
      grafana_dashboard.this["costs"].folder == "ffsy2p2y3ruv4a" &&
      grafana_dashboard.this["rates"].folder == "ffsy2p2y3ruv4a" &&
      grafana_dashboard.this["credentials"].folder == "cfsyal3m0prlsb" &&
      output.folder_uid == "ffsy2p2y3ruv4a"
    )
    error_message = "Only credentials must use the override folder, without creating or adopting a folder."
  }
  assert {
    condition = alltrue([for key, dashboard in grafana_dashboard.this :
      jsondecode(dashboard.config_json).uid == jsondecode(var.dashboards[key]).uid &&
      dashboard.org_id == var.org_id && !dashboard.overwrite
    ])
    error_message = "Folder selection must preserve every dashboard UID, organization and overwrite=false."
  }
  assert {
    condition = (
      jsondecode(grafana_dashboard.this["credentials"].config_json).id == null &&
      jsondecode(grafana_dashboard.this["credentials"].config_json).version == null &&
      jsondecode(grafana_dashboard.this["credentials"].config_json).title == "Credential expiry" &&
      jsondecode(grafana_dashboard.this["credentials"].config_json).tags == ["Management"]
    )
    error_message = "An overridden dashboard must retain its content while server id/version fields are cleared."
  }
}

run "override_with_managed_default_folder" {
  command = plan
  variables {
    manage_folder         = true
    folder_title          = "FinOps"
    dashboard_folder_uids = { credentials = "cfsyal3m0prlsb" }
  }
  assert {
    condition = (
      length(grafana_folder.this) == 1 &&
      grafana_folder.this[0].uid == var.folder_uid &&
      grafana_folder.this[0].title == "FinOps" &&
      grafana_folder.this[0].prevent_destroy_if_not_empty &&
      grafana_dashboard.this["costs"].folder == grafana_folder.this[0].uid &&
      grafana_dashboard.this["rates"].folder == grafana_folder.this[0].uid &&
      grafana_dashboard.this["credentials"].folder == "cfsyal3m0prlsb" &&
      output.folder_uid == grafana_folder.this[0].uid
    )
    error_message = "Only the default folder may be managed; the credentials override must still refer to its external folder."
  }
}

run "reject_unknown_dashboard_key" {
  command = plan
  variables {
    dashboard_folder_uids = { unknown = "cfsyal3m0prlsb" }
  }
  expect_failures = [var.dashboard_folder_uids]
}

run "reject_empty_folder_uid" {
  command = plan
  variables {
    dashboard_folder_uids = { credentials = "" }
  }
  expect_failures = [var.dashboard_folder_uids]
}

run "reject_whitespace_folder_uid" {
  command = plan
  variables {
    dashboard_folder_uids = { credentials = " \t\n " }
  }
  expect_failures = [var.dashboard_folder_uids]
}

run "reject_null_folder_uid" {
  command = plan
  variables {
    dashboard_folder_uids = { credentials = null }
  }
  expect_failures = [var.dashboard_folder_uids]
}
