###############################################################
# MODULE: KeyVault-Key - Outputs
###############################################################

locals {
  all_keys = merge(azurerm_key_vault_key.this, azurerm_key_vault_key.rotation_managed)
}

output "keys" {
  description = "Full azurerm_key_vault_key resources by map key"
  value       = local.all_keys
}

output "ids" {
  description = "Map of key map key => versioned Key ID"
  value       = { for k, v in local.all_keys : k => v.id }
}

output "versionless_ids" {
  description = "Map of key map key => versionless Key ID (for CMK auto-rotation consumers)"
  value       = { for k, v in local.all_keys : k => v.versionless_id }
}

output "names" {
  description = "Map of key map key => key name"
  value       = { for k, v in local.all_keys : k => v.name }
}

output "versions" {
  description = "Map of key map key => provider-reported version. AzureRM 4.81 retains the version from its tracked ID after external rotation; this is not proof of the latest Azure version."
  value       = { for k, v in local.all_keys : k => v.version }
}
