# Provider configuration belongs to the caller. Its URL must be known before
# this module is planned (typically an output of a previously deployed unit).
resource "grafana_folder" "this" {
  count                        = var.manage_folder ? 1 : 0
  org_id                       = var.org_id
  uid                          = var.folder_uid
  title                        = var.folder_title
  prevent_destroy_if_not_empty = true
}

resource "grafana_dashboard" "this" {
  for_each = var.dashboards
  org_id   = var.org_id
  folder = lookup(
    var.dashboard_folder_uids,
    each.key,
    var.manage_folder ? grafana_folder.this[0].uid : var.folder_uid
  )
  # try lets input validation report malformed JSON rather than an opaque
  # evaluation error. UID and all dashboard content stay caller-controlled.
  config_json = jsonencode(try(merge(jsondecode(each.value), { id = null, version = null }), {}))
  overwrite   = false
}
