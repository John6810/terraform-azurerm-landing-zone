output "role_assignment_ids" {
  description = "Map of stable assignment key to local HSM role assignment ID."
  value       = { for k, v in azurerm_key_vault_managed_hardware_security_module_role_assignment.this : k => v.id }
}
