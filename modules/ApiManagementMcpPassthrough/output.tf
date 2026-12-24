output "id" {
  description = "ARM ID of the published MCP API, ready after its policy, diagnostics and subscription-free access are configured."
  value       = azapi_resource.this.id
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend]
}

output "mcp_url" {
  description = "Complete HTTPS MCP endpoint for clients such as Foundry; includes exactly one final /mcp."
  value       = "${trimsuffix(data.azapi_resource.service.output.properties.gatewayUrl, "/")}/${local.prefix}/mcp"
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend]

  precondition {
    condition     = can(regex("^https://[^/]+/?$", data.azapi_resource.service.output.properties.gatewayUrl))
    error_message = "The existing service must return a valid HTTPS gatewayUrl origin."
  }
}
