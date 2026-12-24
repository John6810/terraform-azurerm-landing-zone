locals {
  api_type       = "Microsoft.ApiManagement/service/apis@2025-09-01-preview"
  backend_type   = "Microsoft.ApiManagement/service/backends@2025-09-01-preview"
  prefix         = trim(var.path_prefix, "/")
  backend_origin = trimsuffix(var.backend_origin, "/")
  tenant_id      = lower(var.access_policy.tenant_id)
  token_v1       = var.access_policy.token_version == "1.0"
  issuer         = local.token_v1 ? "https://sts.windows.net/${local.tenant_id}/" : "https://login.microsoftonline.com/${local.tenant_id}/v2.0"
  openid_config  = "https://login.microsoftonline.com/${local.tenant_id}${local.token_v1 ? "" : "/v2.0"}/.well-known/openid-configuration"

  # XML text escaping prevents configured claims from becoming policy markup.
  audiences = [for value in sort(var.access_policy.audiences) : replace(replace(replace(value, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")]
  roles     = [for value in sort(var.access_policy.required_roles) : replace(replace(replace(value, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")]
  scopes    = [for value in sort(var.access_policy.required_scopes) : replace(replace(replace(value, "&", "&amp;"), "<", "&lt;"), ">", "&gt;")]
  desired_policy = templatefile("${path.module}/policy.xml.tftpl", {
    tenant_id             = local.tenant_id
    audiences             = local.audiences
    client_ids            = sort([for id in var.access_policy.allowed_client_ids : lower(id)])
    roles                 = local.roles
    scopes                = local.scopes
    delegated_user        = var.access_policy.mode == "delegated_user"
    token_version         = var.access_policy.token_version
    client_claim          = local.token_v1 ? "appid" : "azp"
    issuer                = local.issuer
    openid_config         = local.openid_config
    backend_api_version   = var.backend_api_version
    backend_origin_header = var.backend_origin_header
  })

  # Reuse ARM's formatting only when policy content still matches. Do not
  # normalize attribute/text values or ignore policy changes in lifecycle.
  observed_policy            = try(data.azapi_resource.current_policy.output.properties.value, null)
  desired_policy_normalized  = replace(trimspace(replace(local.desired_policy, "/(?s)<!--.*?-->/", "")), "/>\\s+</", "><")
  observed_policy_normalized = try(replace(trimspace(replace(local.observed_policy, "/(?s)<!--.*?-->/", "")), "/>\\s+</", "><"), null)
  policy                     = local.observed_policy != null && local.observed_policy_normalized == local.desired_policy_normalized ? local.observed_policy : local.desired_policy

  # Applies to both legs and both directions. Never record credentials or bodies.
  diagnostic_message = {
    body    = { bytes = 0 }
    headers = []
    dataMasking = {
      headers     = [for name in ["Authorization", "Proxy-Authorization", "Ocp-Apim-Subscription-Key", "Cookie", "Set-Cookie"] : { mode = "Mask", value = name }]
      queryParams = [for name in ["access_token", "id_token", "refresh_token", "token", "code", "subscription-key"] : { mode = "Hide", value = name }]
    }
  }
}

data "azapi_resource" "service" {
  type                   = "Microsoft.ApiManagement/service@2024-05-01"
  resource_id            = var.api_management_id
  response_export_values = ["properties.gatewayUrl"]
}

# The same-version Microsoft MCP sample uses an origin-only backend URL and
# the API endpoint for the path. Do not append backend_mcp_path here as well.
resource "azapi_resource" "backend" {
  type      = local.backend_type
  parent_id = var.api_management_id
  name      = var.name
  body = {
    properties = {
      type     = "Single"
      protocol = "http" # ARM protocol enum; the URL itself enforces HTTPS.
      url      = local.backend_origin
      tls = {
        validateCertificateChain = true
        validateCertificateName  = true
      }
    }
  }
  schema_validation_enabled = true
  response_export_values    = []
}

data "azapi_resource" "backend" {
  type                   = local.backend_type
  resource_id            = azapi_resource.backend.id
  response_export_values = ["properties.url", "properties.protocol", "properties.tls"]

  lifecycle {
    postcondition {
      condition = try(
        self.output.properties.url == local.backend_origin &&
        self.output.properties.protocol == "http" &&
        self.output.properties.tls.validateCertificateChain == true &&
        self.output.properties.tls.validateCertificateName == true, false
      )
      error_message = "ARM did not confirm the exact HTTPS backend origin with certificate chain/name validation. Stop publication and inspect the backend readback."
    }
  }
}

resource "azapi_resource" "this" {
  type      = local.api_type
  parent_id = var.api_management_id
  name      = var.name
  body = {
    properties = {
      type                 = "mcp"
      displayName          = var.name
      path                 = local.prefix
      protocols            = ["https"]
      backendId            = azapi_resource.backend.name
      subscriptionRequired = true
      mcpProperties = {
        transportType = "streamable"
        endpoints = {
          message = { uriTemplate = var.backend_mcp_path }
        }
      }
    }
  }
  create_headers = { "If-Match" = "*" }
  update_headers = { "If-Match" = "*" }
  delete_headers = { "If-Match" = "*" }
  # The 2025-09-01-preview schema in AzAPI 2.14.0 expects an array, but the
  # API PUT requires a dictionary. The publication readback checks message.uriTemplate.
  # Keep the workaround API-only and assert the exact JSON body in offline tests.
  # backendId (child name, not ARM ID) is also absent from the embedded schema,
  # but present in Microsoft's MCP sample using this exact API version.
  schema_validation_enabled = false
  response_export_values    = []

  lifecycle {
    # Bootstrap requires a subscription until policy and safe diagnostics exist.
    # Only the release resource below owns this property after creation.
    ignore_changes = [body.properties.subscriptionRequired]
  }
}

resource "azapi_resource" "diagnostics" {
  type      = "Microsoft.ApiManagement/service/apis/diagnostics@2025-09-01-preview"
  parent_id = azapi_resource.this.id
  name      = "azuremonitor"
  body = {
    properties = {
      loggerId    = "${var.api_management_id}/loggers/azuremonitor"
      sampling    = { samplingType = "fixed", percentage = 100 }
      verbosity   = "error"
      logClientIp = false
      frontend    = { request = local.diagnostic_message, response = local.diagnostic_message }
      backend     = { request = local.diagnostic_message, response = local.diagnostic_message }
    }
  }
  schema_validation_enabled = true
  response_export_values    = []
}

resource "azapi_resource" "policy" {
  type                      = "Microsoft.ApiManagement/service/apis/policies@2025-09-01-preview"
  parent_id                 = azapi_resource.this.id
  name                      = "policy"
  body                      = { properties = { format = "rawxml", value = local.policy } }
  schema_validation_enabled = true
  response_export_values    = []
  read_query_parameters     = { format = ["rawxml"] }
}

data "azapi_resource" "current_policy" {
  type                   = "Microsoft.ApiManagement/service/apis/policies@2025-09-01-preview"
  resource_id            = "${azapi_resource.this.id}/policies/policy"
  query_parameters       = { format = ["rawxml"] }
  ignore_not_found       = true
  response_export_values = ["properties.value"]
}

# Unlike azapi_update_resource, an action sends this PATCH body directly; it
# never merges the API GET or applies the stale array-shaped GetWriteOnly filter.
resource "azapi_resource_action" "subscription_free" {
  type                   = local.api_type
  resource_id            = azapi_resource.this.id
  method                 = "PATCH"
  when                   = "apply"
  body                   = { properties = { subscriptionRequired = false } }
  headers                = { "If-Match" = "*" }
  response_export_values = []
  depends_on             = [azapi_resource.policy, azapi_resource.diagnostics, data.azapi_resource.backend]

  lifecycle {
    replace_triggered_by = [azapi_resource.this, azapi_resource.policy, azapi_resource.diagnostics, azapi_resource.backend]
  }
}

# An action's Read is a state-only operation. This independent ARM GET is the
# authority for readiness, both after a PATCH and on every subsequent plan.
data "azapi_resource" "publication" {
  type                   = local.api_type
  resource_id            = azapi_resource.this.id
  response_export_values = ["properties.subscriptionRequired", "properties.mcpProperties.endpoints", "properties.backendId"]
  depends_on             = [azapi_resource_action.subscription_free]

  lifecycle {
    postcondition {
      condition     = try(self.output.properties.backendId == azapi_resource.backend.name, false)
      error_message = "ARM did not confirm the named external MCP backend reference. Do not expose a publication that still resolves tools inside APIM."
    }
    postcondition {
      condition     = try(self.output.properties.subscriptionRequired == false, false)
      error_message = "ARM has not confirmed subscription-free access. Do not switch the MCP client to this publication yet."
    }
    postcondition {
      condition = try(
        keys(self.output.properties.mcpProperties.endpoints) == ["message"] &&
        self.output.properties.mcpProperties.endpoints.message.uriTemplate == var.backend_mcp_path, false
      )
      error_message = "ARM did not confirm the exact message endpoint path requested by backend_mcp_path. Stop client cutover and inspect the independent API readback."
    }
  }
}
