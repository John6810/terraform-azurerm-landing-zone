output "versionless_ids" {
  description = "Map key to Managed HSM key URI without a version, from AzureRM id. This is a data-plane URI, not an ARM ID."
  value       = { for key, resource in azurerm_key_vault_managed_hardware_security_module_key.this : key => resource.id }
}

output "versioned_ids" {
  description = "Map key to the exact key version URI reported by AzureRM versioned_id at refresh. Compare before/after adoption; an external rotation can change this value."
  value       = { for key, resource in azurerm_key_vault_managed_hardware_security_module_key.this : key => resource.versioned_id }
}
