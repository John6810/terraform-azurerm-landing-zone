output "dashboards" {
  description = "Dashboard IDs, UIDs and URLs keyed by the stable input keys."
  value       = { for key, dashboard in grafana_dashboard.this : key => { id = dashboard.id, uid = dashboard.uid, url = dashboard.url } }
}

output "folder_uid" {
  description = "Target folder UID, whether externally or module-managed."
  value       = var.manage_folder ? grafana_folder.this[0].uid : var.folder_uid
}
