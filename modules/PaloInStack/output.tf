output "key_vault_id" {
  description = "Managed vault ARM ID."
  value       = module.vault.key_vault_id
}
output "key_vault_uri" {
  description = "Managed vault URI."
  value       = module.vault.key_vault_uri
}
output "private_endpoint_id" {
  description = "Vault private endpoint ID."
  value       = module.vault.private_endpoint_id
}
output "private_endpoint_ip" {
  description = "Vault private endpoint private IP."
  value       = module.vault.private_endpoint_ip
}
output "access_role_assignment_ids" {
  description = "Vault-scoped deployer grants keyed by in_keys/in_secrets."
  value       = module.access.identity_assignment_ids
}
output "key_versionless_id" {
  description = "Stable URI of the disk key; does not expose key material."
  value       = module.key.versionless_ids["disk"]
}
output "disk_encryption_set_id" {
  description = "DES ARM ID; consumers outside this stack should also depend on des_role_assignment_id."
  value       = module.des.id
}
output "des_principal_id" {
  description = "DES system-assigned principal ID."
  value       = module.des.principal_id
}
output "des_role_assignment_id" {
  description = "DES vault-scoped Crypto Service Encryption User grant ID."
  value       = module.des.role_assignment_id
}

output "vm_ids" {
  description = "PaloCluster vm_ids, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].vm_ids : {}
}

output "vm_names" {
  description = "PaloCluster vm_names, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].vm_names : {}
}

output "mgmt_nic_ids" {
  description = "PaloCluster mgmt_nic_ids, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].mgmt_nic_ids : {}
}

output "untrust_nic_ids" {
  description = "PaloCluster untrust_nic_ids, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].untrust_nic_ids : {}
}

output "trust_nic_ids" {
  description = "PaloCluster trust_nic_ids, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].trust_nic_ids : {}
}

output "mgmt_private_ips" {
  description = "PaloCluster mgmt_private_ips, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].mgmt_private_ips : {}
}

output "untrust_private_ips" {
  description = "PaloCluster untrust_private_ips, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].untrust_private_ips : {}
}

output "trust_private_ips" {
  description = "PaloCluster trust_private_ips, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].trust_private_ips : {}
}

output "mgmt_ip_configuration_names" {
  description = "PaloCluster mgmt_ip_configuration_names, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].mgmt_ip_configuration_names : {}
}

output "untrust_ip_configuration_names" {
  description = "PaloCluster untrust_ip_configuration_names, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].untrust_ip_configuration_names : {}
}

output "trust_ip_configuration_names" {
  description = "PaloCluster trust_ip_configuration_names, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].trust_ip_configuration_names : {}
}

output "external_load_balancer_rule_ids" {
  description = "PaloCluster external_load_balancer_rule_ids, keyed by the caller map; empty while appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].external_load_balancer_rule_ids : {}
}

output "external_public_ip_id" {
  description = "PaloCluster external_public_ip_id; null while the public facade or appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].external_public_ip_id : null
}

output "external_public_ip_address" {
  description = "PaloCluster external_public_ip_address; null while the public facade or appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].external_public_ip_address : null
}

output "external_load_balancer_id" {
  description = "PaloCluster external_load_balancer_id; null while the public facade or appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].external_load_balancer_id : null
}

output "external_backend_pool_id" {
  description = "PaloCluster external_backend_pool_id; null while the public facade or appliances are disabled."
  value       = length(module.appliances) > 0 ? module.appliances[0].external_backend_pool_id : null
}
