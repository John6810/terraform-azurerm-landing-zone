# Every infrastructure provider is mocked, including apply and teardown.
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { output = { properties = { url = "https://finops.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true }, gatewayUrl = "https://apim-example.azure-api.net/", backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }

}

override_resource {
  target = azapi_resource.this
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/finops" }
}

override_resource {
  target = azapi_resource.backend
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/finops" }
}

variables {
  api_management_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name              = "finops"
  path_prefix       = "/finops/"
  backend_origin    = "https://finops.example.com/"
  access_policy = {
    tenant_id          = "00000000-0000-0000-0000-000000000002"
    audiences          = ["00000000-0000-0000-0000-000000000003"]
    allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
    required_roles     = ["FinOps.Read"]
  }
}

run "create_publication" {
  command = apply

  assert {
    condition     = azapi_resource.backend.parent_id == var.api_management_id && azapi_resource.backend.name == var.name && azapi_resource.backend.body == { properties = { type = "Single", protocol = "http", url = "https://finops.example.com", tls = { validateCertificateChain = true, validateCertificateName = true } } }
    error_message = "The dedicated HTTPS backend must have the API name, strict TLS and origin-only URL, without credentials or a duplicated MCP path."
  }
  assert {
    condition = (
      azapi_resource.this.type == "Microsoft.ApiManagement/service/apis@2025-09-01-preview" &&
      azapi_resource.this.parent_id == var.api_management_id && azapi_resource.this.name == "finops" &&
      azapi_resource.this.body.properties.type == "mcp" &&
      azapi_resource.this.body.properties.path == "finops" &&
      azapi_resource.this.body.properties.protocols == ["https"] &&
      azapi_resource.backend.body.properties.url == "https://finops.example.com" &&
      azapi_resource.this.body.properties.backendId == "finops" &&
      !contains(keys(azapi_resource.this.body.properties), "serviceUrl") &&
      azapi_resource.this.body.properties.mcpProperties.transportType == "streamable" &&
      azapi_resource.this.body.properties.mcpProperties.endpoints == { message = { uriTemplate = "/mcp" } } &&
      keys(azapi_resource.this.body.properties.mcpProperties.endpoints) == ["message"]
    )
    error_message = "The MCP endpoint collection must be a dictionary with only message.uriTemplate, never the rejected array or an embedded name."
  }
  assert {
    condition = (
      !azapi_resource.this.schema_validation_enabled &&
      azapi_resource.policy.schema_validation_enabled &&
      azapi_resource.diagnostics.schema_validation_enabled && azapi_resource.backend.schema_validation_enabled
    )
    error_message = "The embedded-schema workaround must apply only to the API, retaining policy and diagnostic validation."
  }
  assert {
    condition = (
      azapi_resource.this.body.properties.subscriptionRequired &&
      !azapi_resource_action.subscription_free.body.properties.subscriptionRequired &&
      azapi_resource_action.subscription_free.method == "PATCH" &&
      azapi_resource_action.subscription_free.when == "apply" &&
      azapi_resource_action.subscription_free.body == { properties = { subscriptionRequired = false } } &&
      azapi_resource_action.subscription_free.resource_id == azapi_resource.this.id &&
      azapi_resource.this.create_headers["If-Match"] == "*" &&
      azapi_resource.this.update_headers["If-Match"] == "*" &&
      azapi_resource.this.delete_headers["If-Match"] == "*" &&
      azapi_resource_action.subscription_free.headers["If-Match"] == "*"
    )
    error_message = "Bootstrap must require a subscription, then release only this API without requiring client keys."
  }
  assert {
    condition = (
      output.id == "${var.api_management_id}/apis/finops" &&
      output.mcp_url == "https://apim-example.azure-api.net/finops/mcp" &&
      azapi_resource.policy.parent_id == output.id && azapi_resource.policy.name == "policy" &&
      azapi_resource.policy.body.properties.format == "rawxml" &&
      azapi_resource.policy.read_query_parameters == tomap({ format = tolist(["rawxml"]) }) &&
      data.azapi_resource.current_policy.query_parameters == tomap({ format = tolist(["rawxml"]) }) &&
      data.azapi_resource.current_policy.ignore_not_found
    )
    error_message = "Output URL must have exactly one /mcp suffix and children must belong to the same API."
  }
  assert {
    condition = alltrue([for fragment in [
      "header-name=\"Authorization\" require-scheme=\"Bearer\"",
      "require-expiration-time=\"true\" require-signed-tokens=\"true\"",
      "validate-connectivity=\"false\"",
      "<issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer>",
      "<audience>00000000-0000-0000-0000-000000000003</audience>",
      "<claim name=\"ver\" match=\"all\"><value>2.0</value></claim>",
      "<claim name=\"azp\" match=\"any\">", "<value>00000000-0000-0000-0000-000000000004</value>",
      "<claim name=\"roles\" match=\"all\">", "<value>FinOps.Read</value>",
      "buffer-request-body=\"false\" buffer-response=\"false\" follow-redirects=\"false\""
    ] : strcontains(azapi_resource.policy.body.properties.value, fragment)])
    error_message = "Policy must require the Entra v2 issuer, audience, allowed client application and role without buffering/redirecting."
  }
  assert {
    condition = alltrue([for forbidden in [
      "<base", "<trace", "<log-to-eventhub", "<authentication-managed-identity", "context.Response.Body", "<set-body", "<retry", "<cache-", "name=\"Host\"", "name=\"Mcp-Session-Id\"", "name=\"MCP-Protocol-Version\"", "name=\"Accept\"", "name=\"Content-Type\"", "name=\"Last-Event-ID\"", "exists-action=\"override\""
    ] : !strcontains(azapi_resource.policy.body.properties.value, forbidden)])
    error_message = "Default policy must preserve Bearer, backend hostname and MCP traffic without inherited token logging, rewriting or retrying."
  }
  assert {
    condition = (
      azapi_resource.diagnostics.parent_id == output.id &&
      azapi_resource.diagnostics.name == "azuremonitor" &&
      azapi_resource.diagnostics.body.properties.loggerId == "${var.api_management_id}/loggers/azuremonitor" &&
      !azapi_resource.diagnostics.body.properties.logClientIp &&
      azapi_resource.diagnostics.body.properties.verbosity == "error" &&
      alltrue(flatten([for leg in [azapi_resource.diagnostics.body.properties.frontend, azapi_resource.diagnostics.body.properties.backend] : [for message in [leg.request, leg.response] :
        message.body.bytes == 0 && length(message.headers) == 0 &&
        length(message.dataMasking.headers) == 5 &&
        alltrue([for entry in message.dataMasking.headers : entry.mode == "Mask"]) &&
        alltrue([for entry in message.dataMasking.queryParams : entry.mode == "Hide"]) &&
        contains(message.dataMasking.headers, { mode = "Mask", value = "Authorization" }) &&
        contains(message.dataMasking.queryParams, { mode = "Hide", value = "access_token" })
      ]]))
    )
    error_message = "All four diagnostic paths must exclude bodies and headers and hide token query parameters."
  }
}

run "unchanged_publication" {
  command = plan
  assert {
    condition     = output.id == run.create_publication.id && output.mcp_url == run.create_publication.mcp_url
    error_message = "An unchanged publication must retain its API identity and client URL."
  }
}

run "change_backend_path" {
  command = plan
  variables { backend_mcp_path = "/api/mcp" }
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/api/mcp" } } } } } }
  }
  assert {
    condition = (
      azapi_resource.backend.body.properties.url == "https://finops.example.com" &&
      azapi_resource.this.body.properties.backendId == "finops" &&
      !contains(keys(azapi_resource.this.body.properties), "serviceUrl") &&
      azapi_resource.this.body.properties.mcpProperties.endpoints == { message = { uriTemplate = "/api/mcp" } } &&
      output.mcp_url == "https://apim-example.azure-api.net/finops/mcp"
    )
    error_message = "The backend path must be exact, with no extra /mcp and no change to the frontend path."
  }
}

run "origin_and_xml_escaping" {
  command = plan
  variables {
    backend_origin_header = "https://agent.example.com"
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["api://example?a=1&b=2"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004", "00000000-0000-0000-0000-000000000005"]
      required_roles     = ["FinOps.Read", "Role<&>"]
    }
  }
  assert {
    condition = (
      strcontains(local.policy, "<set-header name=\"Origin\" exists-action=\"override\"><value>https://agent.example.com</value></set-header>") &&
      strcontains(local.policy, "<audience>api://example?a=1&amp;b=2</audience>") &&
      strcontains(local.policy, "<value>Role&lt;&amp;&gt;</value>") &&
      strcontains(local.policy, "<value>00000000-0000-0000-0000-000000000005</value>")
    )
    error_message = "Origin must be configurable and every audience/role value must be XML text, not executable markup."
  }
}

run "null_optional_values" {
  command = plan
  variables {
    backend_mcp_path      = null
    backend_origin_header = null
  }
  assert {
    condition     = azapi_resource.this.body.properties.mcpProperties.endpoints.message.uriTemplate == "/mcp" && !strcontains(local.policy, "name=\"Origin\"")
    error_message = "Null optional inputs must retain the default endpoint and omit Origin."
  }
}

run "exact_backend_path_with_trailing_slash" {
  command = plan
  variables { backend_mcp_path = "/api/mcp/" }
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/api/mcp/" } } } } } }
  }
  assert {
    condition = (
      azapi_resource.this.body.properties.mcpProperties.endpoints == { message = { uriTemplate = "/api/mcp/" } } &&
      output.mcp_url == "https://apim-example.azure-api.net/finops/mcp"
    )
    error_message = "The dictionary must retain the exact caller path and trailing slash without adding a backend /mcp suffix."
  }
}

run "invalid_service_id" {
  command = plan
  variables {
    api_management_id = "/subscriptions/not-an-apim"
  }
  expect_failures = [var.api_management_id]
}

run "invalid_name" {
  command = plan
  variables {
    name = "bad/name"
  }
  expect_failures = [var.name]
}

run "invalid_prefix" {
  command = plan
  variables {
    path_prefix = "finops?token=secret"
  }
  expect_failures = [var.path_prefix]
}

run "duplicate_frontend_mcp" {
  command = plan
  variables {
    path_prefix = "/finops/mcp/"
  }
  expect_failures = [var.path_prefix]
}

run "empty_prefix" {
  command = plan
  variables {
    path_prefix = "/"
  }
  expect_failures = [var.path_prefix]
}

run "insecure_backend" {
  command = plan
  variables {
    backend_origin = "http://finops.example.com"
  }
  expect_failures = [var.backend_origin]
}

run "backend_origin_contains_path" {
  command = plan
  variables {
    backend_origin = "https://finops.example.com/mcp"
  }
  expect_failures = [var.backend_origin]
}

run "backend_origin_contains_credentials" {
  command = plan
  variables {
    backend_origin = "https://user:password@finops.example.com"
  }
  expect_failures = [var.backend_origin]
}

run "invalid_backend_path" {
  command = plan
  variables {
    backend_mcp_path = "/mcp?access_token=example"
  }
  expect_failures = [var.backend_mcp_path]
}

run "duplicate_backend_mcp" {
  command = plan
  variables {
    backend_mcp_path = "/mcp/mcp"
  }
  expect_failures = [var.backend_mcp_path]
}

run "backend_dot_segment" {
  command = plan
  variables {
    backend_mcp_path = "/api/../mcp"
  }
  expect_failures = [var.backend_mcp_path]
}

run "invalid_origin_header" {
  command = plan
  variables {
    backend_origin_header = "https://agent.example.com/path"
  }
  expect_failures = [var.backend_origin_header]
}

run "invalid_tenant" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "organizations"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = ["FinOps.Read"]
    }
  }
  expect_failures = [var.access_policy]
}

run "empty_audiences" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = []
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = ["FinOps.Read"]
    }
  }
  expect_failures = [var.access_policy]
}

run "blank_audience" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = [" "]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = ["FinOps.Read"]
    }
  }
  expect_failures = [var.access_policy]
}

run "null_audience" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = [null]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = ["FinOps.Read"]
    }
  }
  expect_failures = [var.access_policy]
}

run "empty_client_allowlist" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = []
      required_roles     = ["FinOps.Read"]
    }
  }
  expect_failures = [var.access_policy]
}

run "invalid_client_identity" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = ["*"]
      required_roles     = ["FinOps.Read"]
    }
  }
  expect_failures = [var.access_policy]
}

run "empty_roles" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = []
    }
  }
  expect_failures = [var.access_policy]
}

run "null_roles" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = null
    }
  }
  expect_failures = [var.access_policy]
}

run "blank_role" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = [""]
    }
  }
  expect_failures = [var.access_policy]
}

run "reject_unconfirmed_subscription_free_access" {
  command   = apply
  state_key = "unconfirmed"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = true, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "maximum_length_name" {
  command = plan
  variables {
    name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
  assert {
    condition     = length(azapi_resource.this.name) == 80 && length(azapi_resource.backend.name) == 80
    error_message = "An 80-character API name must be accepted."
  }
}

run "name_too_long" {
  command = plan
  variables {
    name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
  expect_failures = [var.name]
}

run "reject_insecure_gateway_url" {
  command = plan
  override_data {
    target = data.azapi_resource.service
    values = { output = { properties = { gatewayUrl = "http://apim-example.azure-api.net" } } }
  }
  expect_failures = [output.mcp_url]
}

run "reject_lost_endpoint_after_release" {
  command   = apply
  state_key = "lost_endpoint"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = null } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "reject_array_endpoint_after_release" {
  command   = apply
  state_key = "array_endpoint"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = [{ name = "message", uriTemplate = "/mcp" }] } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "reject_different_absolute_backend_path" {
  command   = apply
  state_key = "wrong_path"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/wrong/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "change_backend_origin" {
  command = plan
  variables { backend_origin = "https://replacement.example.com/" }
  override_data {
    target = data.azapi_resource.backend
    values = { output = { properties = { url = "https://replacement.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true } } } }
  }
  assert {
    condition     = azapi_resource.backend.body.properties.url == "https://replacement.example.com" && azapi_resource.this.body.properties.backendId == "finops" && azapi_resource.this.body.properties.mcpProperties.endpoints.message.uriTemplate == "/mcp" && output.mcp_url == "https://apim-example.azure-api.net/finops/mcp"
    error_message = "Changing the backend origin updates its URL without renaming the API, changing the endpoint or changing the client URL."
  }
}
