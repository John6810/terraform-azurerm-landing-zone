###############################################################
# MODULE: CognitiveAccount - Outputs
#
# NOTE: primary_access_key / secondary_access_key are deliberately NOT exposed.
# With local_auth_enabled = false (the default + policy posture) they do not exist,
# and an output that is "" half the time is a trap. Expose them only as an explicit
# decision if key-based auth is ever genuinely required.
###############################################################

output "id" {
  description = "Resource ID of the Cognitive (Foundry) account."
  value       = azurerm_cognitive_account.this.id
}

output "name" {
  description = "Account name."
  value       = azurerm_cognitive_account.this.name
}

output "endpoint" {
  description = "Account endpoint URL."
  value       = azurerm_cognitive_account.this.endpoint
}

output "custom_subdomain_name" {
  description = "Custom subdomain (required for PE + Entra token auth)."
  value       = azurerm_cognitive_account.this.custom_subdomain_name
}

output "identity" {
  description = "Account identity — { principal_id, tenant_id }. principal_id is populated only for a system-assigned identity (empty/null for UserAssigned-only)."
  value = {
    principal_id = try(one(azurerm_cognitive_account.this.identity).principal_id, null)
    tenant_id    = try(one(azurerm_cognitive_account.this.identity).tenant_id, null)
  }
}

output "project_ids" {
  description = "Map of project key => project resource ID."
  value       = { for k, v in azurerm_cognitive_account_project.this : k => v.id }
}

output "deployment_ids" {
  description = "Map of deployment key => deployment resource ID."
  value       = { for k, v in azurerm_cognitive_deployment.this : k => v.id }
}

output "private_endpoint_ids" {
  description = "Map of private-endpoint key => Private Endpoint resource ID."
  value       = { for k, m in module.private_endpoint : k => m.ids[k] }
}
