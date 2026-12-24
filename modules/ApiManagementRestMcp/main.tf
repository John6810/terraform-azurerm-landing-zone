data "azapi_resource" "service" {
  type                   = "Microsoft.ApiManagement/service@2024-05-01"
  resource_id            = var.api_management_id
  response_export_values = ["properties.gatewayUrl", "properties.publicNetworkAccess", "properties.privateEndpointConnections"]
  lifecycle {
    postcondition {
      condition = !var.require_private_gateway || try(
        self.output.properties.publicNetworkAccess == "Disabled" &&
        anytrue([for pe in self.output.properties.privateEndpointConnections : pe.properties.privateLinkServiceConnectionState.status == "Approved"]), false
      )
      error_message = "Publication requires an existing gateway with ARM publicNetworkAccess=Disabled and an Approved private endpoint."
    }
    postcondition {
      condition     = can(regex("^https://[^/?#]+/?$", self.output.properties.gatewayUrl))
      error_message = "ARM must return an HTTPS gatewayUrl before publishing the client URL."
    }
  }
}

resource "azapi_resource" "backend" {
  type      = "Microsoft.ApiManagement/service/backends@2025-09-01-preview"
  parent_id = var.api_management_id
  name      = "${var.name}-rest"
  body = { properties = {
    type     = "Single"
    protocol = "http" # ARM enum; HTTPS is required by the URL contract.
    url      = local.backend_url
    tls      = { validateCertificateChain = true, validateCertificateName = true }
  } }
  schema_validation_enabled = true
  response_export_values    = []
  depends_on                = [data.azapi_resource.service]
}

# Import owns the entire REST operation collection. Tool resources reference
# these operations; they do not separately own or re-create the REST operations.
resource "azapi_resource" "rest" {
  type      = local.api_type
  parent_id = var.api_management_id
  name      = local.api_names.rest
  body = { properties = {
    type                             = "http"
    displayName                      = local.api_names.rest
    path                             = local.api_paths.rest
    protocols                        = ["https"]
    serviceUrl                       = local.backend_url
    subscriptionRequired             = true
    format                           = "openapi+json"
    value                            = jsonencode(local.imported_document)
    translateRequiredQueryParameters = "query"
  } }
  create_headers            = { "If-Match" = "*" }
  update_headers            = { "If-Match" = "*" }
  delete_headers            = { "If-Match" = "*" }
  schema_validation_enabled = true
  response_export_values    = []
  depends_on                = [data.azapi_resource.service]
  lifecycle {
    ignore_changes = [body.properties.subscriptionRequired]
  }
}

resource "azapi_resource" "mcp" {
  type      = local.api_type
  parent_id = var.api_management_id
  name      = local.api_names.mcp
  # Native REST conversion: no passthrough backendId/mcpProperties/serviceUrl.
  body = { properties = {
    type                 = "mcp"
    displayName          = local.api_names.mcp
    path                 = local.api_paths.mcp
    protocols            = ["https"]
    subscriptionRequired = true
  } }
  create_headers            = { "If-Match" = "*" }
  update_headers            = { "If-Match" = "*" }
  delete_headers            = { "If-Match" = "*" }
  schema_validation_enabled = true
  response_export_values    = []
  depends_on                = [data.azapi_resource.service]
  lifecycle {
    ignore_changes = [body.properties.subscriptionRequired]
  }
}

locals {
  api_ids = { rest = azapi_resource.rest.id, mcp = azapi_resource.mcp.id }
}

data "azapi_resource" "current_policy" {
  for_each               = local.api_names
  type                   = "Microsoft.ApiManagement/service/apis/policies@2025-09-01-preview"
  resource_id            = "${local.api_ids[each.key]}/policies/policy"
  query_parameters       = { format = ["rawxml"] }
  ignore_not_found       = true
  response_export_values = ["properties.value"]
}

resource "azapi_resource" "policy" {
  for_each                  = local.api_names
  type                      = "Microsoft.ApiManagement/service/apis/policies@2025-09-01-preview"
  parent_id                 = local.api_ids[each.key]
  name                      = "policy"
  body                      = { properties = { format = "rawxml", value = local.policy[each.key] } }
  schema_validation_enabled = true
  response_export_values    = []
  read_query_parameters     = { format = ["rawxml"] }
  depends_on                = [azapi_resource.backend]
}

resource "azapi_resource" "diagnostics" {
  for_each  = local.api_names
  type      = "Microsoft.ApiManagement/service/apis/diagnostics@2025-09-01-preview"
  parent_id = local.api_ids[each.key]
  name      = "azuremonitor"
  body = { properties = {
    loggerId    = "${var.api_management_id}/loggers/azuremonitor"
    sampling    = { samplingType = "fixed", percentage = 100 }
    verbosity   = "error"
    logClientIp = false
    frontend    = { request = local.diagnostic_message, response = local.diagnostic_message }
    backend     = { request = local.diagnostic_message, response = local.diagnostic_message }
  } }
  schema_validation_enabled = true
  response_export_values    = []
}

resource "azapi_resource" "tool" {
  for_each  = var.tools
  type      = "Microsoft.ApiManagement/service/apis/tools@2025-09-01-preview"
  parent_id = azapi_resource.mcp.id
  name      = each.key
  body = { properties = {
    displayName = each.key
    description = each.value.description
    operationId = "${azapi_resource.rest.id}/operations/${each.value.operation_id}"
  } }
  create_headers            = { "If-Match" = "*" }
  update_headers            = { "If-Match" = "*" }
  delete_headers            = { "If-Match" = "*" }
  schema_validation_enabled = true
  response_export_values    = []
  depends_on                = [azapi_resource.policy, azapi_resource.diagnostics]
}

# Release the support API first, then MCP. Narrow PATCHes never re-import
# OpenAPI or merge a GET response into a PUT. Failed auth/diagnostics prevent release.
resource "azapi_resource_action" "rest_subscription_free" {
  type                   = local.api_type
  resource_id            = azapi_resource.rest.id
  method                 = "PATCH"
  when                   = "apply"
  body                   = { properties = { subscriptionRequired = false } }
  headers                = { "If-Match" = "*" }
  response_export_values = []
  depends_on             = [azapi_resource.policy, azapi_resource.diagnostics]
  lifecycle {
    replace_triggered_by = [azapi_resource.rest, azapi_resource.policy, azapi_resource.diagnostics, azapi_resource.backend]
  }
}

resource "azapi_resource_action" "mcp_subscription_free" {
  type                   = local.api_type
  resource_id            = azapi_resource.mcp.id
  method                 = "PATCH"
  when                   = "apply"
  body                   = { properties = { subscriptionRequired = false } }
  headers                = { "If-Match" = "*" }
  response_export_values = []
  depends_on             = [azapi_resource_action.rest_subscription_free, azapi_resource.tool]
  lifecycle {
    replace_triggered_by = [azapi_resource.mcp, azapi_resource_action.rest_subscription_free]
  }
}

data "azapi_resource" "publication" {
  for_each    = local.api_names
  type        = local.api_type
  resource_id = local.api_ids[each.key]
  # Include protocols/serviceUrl and preserve type's presence. AzAPI 2.14.0
  # drops explicit null leaf exports; exporting the parent retains that key.
  response_export_values = ["properties"]
  depends_on             = [azapi_resource_action.mcp_subscription_free]
  lifecycle {
    postcondition {
      condition = try(
        self.output.properties.subscriptionRequired == false && self.output.properties.path == local.api_paths[each.key] &&
        (each.key == "rest" ? (
          # Imported HTTP APIs can omit type in GET responses. An explicit
          # incompatible type (including null) must not use this fallback.
          lookup(self.output.properties, "type", "http") == "http" &&
          self.output.properties.protocols == ["https"] &&
          self.output.properties.serviceUrl == local.backend_url
        ) : self.output.properties.type == "mcp"), false
      )
      error_message = "ARM must confirm exact API paths and subscriptionRequired=false; REST requires an absent or http type, HTTPS only and the configured backend URL; MCP requires explicit type=mcp."
    }
  }
}

data "azapi_resource" "backend" {
  type                   = "Microsoft.ApiManagement/service/backends@2025-09-01-preview"
  resource_id            = azapi_resource.backend.id
  response_export_values = ["properties.url", "properties.tls"]
  lifecycle {
    postcondition {
      condition = try(self.output.properties.url == local.backend_url &&
        self.output.properties.tls.validateCertificateName && self.output.properties.tls.validateCertificateChain, false
      )
      error_message = "ARM must confirm the exact HTTPS REST backend and both certificate checks."
    }
  }
}

data "azapi_resource_list" "tools" {
  type                   = "Microsoft.ApiManagement/service/apis/tools@2025-09-01-preview"
  parent_id              = azapi_resource.mcp.id
  response_export_values = ["value"]
  depends_on             = [azapi_resource.tool]
  lifecycle {
    postcondition {
      condition = try(
        toset([for tool in self.output.value : tool.name]) == toset(keys(var.tools)) &&
        alltrue([for tool in self.output.value : contains([
          "${azapi_resource.rest.id}/operations/${var.tools[tool.name].operation_id}",
          "/apis/${local.api_names.rest}/operations/${var.tools[tool.name].operation_id}"
        ], tool.properties.operationId)]), false
      )
      error_message = "ARM tool collection must match the exact allowlist and selected REST operation references. Stop on unmanaged tools or reference drift."
    }
  }
}
