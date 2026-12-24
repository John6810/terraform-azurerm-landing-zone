output "id" {
  description = "ARM ID of the project capability host managed by this module. Verify provisioningState=Succeeded and perform the consumer's runtime acceptance before promotion."
  value       = azapi_resource.this.id
}
