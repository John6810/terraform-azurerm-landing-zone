output "mcp_api_id" {
  description = "Native MCP API ARM ID after publication checks."
  value       = azapi_resource.mcp.id
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend, data.azapi_resource_list.tools]
}

output "rest_api_id" {
  description = "Supporting REST API ARM ID; direct calls require the same delegated authorization."
  value       = azapi_resource.rest.id
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend, data.azapi_resource_list.tools]
}

output "tool_ids" {
  description = "Tool ARM IDs keyed by the explicit MCP allowlist."
  value       = { for name, tool in azapi_resource.tool : name => tool.id }
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend, data.azapi_resource_list.tools]
}

output "mcp_path" {
  description = "Client MCP path, with exactly one final /mcp."
  value       = "/${local.prefix}/mcp"
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend, data.azapi_resource_list.tools]
}

output "mcp_url" {
  description = "Full HTTPS client URL; ARM checks do not prove private DNS or delegated token forwarding at runtime."
  value       = "${trimsuffix(data.azapi_resource.service.output.properties.gatewayUrl, "/")}/${local.prefix}/mcp"
  depends_on  = [data.azapi_resource.publication, data.azapi_resource.backend, data.azapi_resource_list.tools]
}
