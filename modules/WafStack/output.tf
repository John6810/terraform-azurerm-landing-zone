output "key_vault_id" {
  description = "Dedicated certificate vault ARM ID."
  value       = module.vault.key_vault_id
}
output "key_vault_name" {
  description = "Dedicated certificate vault name."
  value       = module.vault.key_vault_name
}
output "key_vault_uri" {
  description = "Dedicated certificate vault URI."
  value       = module.vault.key_vault_uri
}
output "private_endpoint_id" {
  description = "Vault PE ARM ID."
  value       = module.vault.private_endpoint_id
}
output "private_endpoint_ip" {
  description = "Vault PE private IP."
  value       = module.vault.private_endpoint_ip
}
output "identity_id" {
  description = "Certificate reader UAMI ARM ID."
  value       = module.identity.id
}
output "identity_principal_id" {
  description = "Certificate reader service principal object ID."
  value       = module.identity.principal_id
}
output "identity_client_id" {
  description = "Certificate reader UAMI client ID."
  value       = module.identity.client_id
}
output "certificate_reader_role_assignment_id" {
  description = "Vault-scoped Key Vault Secrets User grant ID."
  value       = module.identity.role_assignment_ids["certificates"]
}
output "application_gateway_id" {
  description = "Gateway ARM ID; null during the foundation phase."
  value       = length(module.gateway) == 0 ? null : module.gateway[0].id
}
output "waf_policy_id" {
  description = "Global WAF policy ARM ID; null during the foundation phase."
  value       = length(module.gateway) == 0 ? null : module.gateway[0].waf_policy_id
}
output "public_ip_address" {
  description = "Reserved or gateway-owned public IP address; null only when neither is configured."
  value       = var.public_ip != null ? azurerm_public_ip.this[0].ip_address : (length(module.gateway) == 0 ? null : module.gateway[0].public_ip_address)
}
output "public_ip_id" {
  description = "Reserved or gateway-owned public IP ARM ID; null only when neither is configured."
  value       = var.public_ip != null ? azurerm_public_ip.this[0].id : (length(module.gateway) == 0 ? null : module.gateway[0].public_ip_id)
}
