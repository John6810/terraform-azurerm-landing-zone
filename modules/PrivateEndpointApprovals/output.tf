output "connection_ids" {
  description = "Uniquely selected and approved connection IDs by caller key."
  value       = { for key, approval in azapi_update_resource.approval : key => approval.resource_id }
}

output "grafana_sync_ids" {
  description = "Grafana synchronization action IDs, only for explicit refresh requests."
  value       = { for key, sync in azapi_resource_action.grafana_network_sync : key => sync.id }
}
