# All infrastructure calls, including apply/teardown, are mocked. No Azure login.
mock_provider "azapi" {
  mock_resource "azapi_resource" {
    defaults = { location = "", tags = {}, output = {} }
  }
  mock_data "azapi_resource" {
    defaults = { output = {} }
  }
  mock_data "azapi_resource_list" {
    defaults = { output = { value = [{ name = "get_module", properties = { operationId = "/apis/modules-rest/operations/get-module" } }] } }
  }
}

override_resource {
  target = azapi_resource.mcp
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/modules" }
}
override_resource {
  target = azapi_resource.rest
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/modules-rest" }
}
override_resource {
  target = azapi_resource.backend
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/modules-rest" }
}
override_data {
  target = data.azapi_resource.service
  values = { output = { properties = {
    gatewayUrl                 = "https://apim-example.azure-api.net/", publicNetworkAccess = "Disabled",
    privateEndpointConnections = [{ properties = { privateLinkServiceConnectionState = { status = "Approved" } } }]
  } } }
}
override_data {
  target = data.azapi_resource.publication["mcp"]
  values = { output = { properties = { type = "mcp", path = "modules", subscriptionRequired = false } } }
}
override_data {
  target = data.azapi_resource.publication["rest"]
  values = { output = { properties = { type = "http", path = "modules-rest", subscriptionRequired = false, protocols = ["https"], serviceUrl = "https://portal.example.com" } } }
}
override_data {
  target = data.azapi_resource.backend
  values = { output = { properties = { url = "https://portal.example.com", tls = { validateCertificateChain = true, validateCertificateName = true } } } }
}

variables {
  api_management_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name              = "modules"
  path_prefix       = "/modules/"
  backend_url       = "https://portal.example.com/"
  openapi_document  = file("examples/pilot/openapi.json")
  tools             = { get_module = { operation_id = "get-module", description = "Read one catalogue module." } }
  access_policy = {
    tenant_id          = "00000000-0000-0000-0000-000000000002"
    audiences          = ["api://example-portal"]
    required_scopes    = ["access_as_user"]
    allowed_roles      = ["Catalogue.Reader", "Catalogue.Contributor"]
    allowed_client_ids = ["00000000-0000-0000-0000-000000000003"]
  }
}

run "pilot" {
  command = apply
  assert {
    condition = (
      azapi_resource.mcp.body == { properties = { type = "mcp", displayName = "modules", path = "modules", protocols = ["https"], subscriptionRequired = true } } &&
      azapi_resource.mcp.type == "Microsoft.ApiManagement/service/apis@2025-09-01-preview" &&
      azapi_resource.mcp.parent_id == var.api_management_id && azapi_resource.rest.parent_id == var.api_management_id &&
      azapi_resource.rest.body.properties.type == "http" && azapi_resource.rest.body.properties.path == "modules-rest" &&
      azapi_resource.rest.body.properties.format == "openapi+json" && azapi_resource.rest.body.properties.translateRequiredQueryParameters == "query" &&
      jsondecode(azapi_resource.rest.body.properties.value).paths == jsondecode(var.openapi_document).paths &&
      jsondecode(azapi_resource.rest.body.properties.value).servers == [{ url = "https://portal.example.com" }]
    )
    error_message = "Import the REST contract and create a native MCP API, never a passthrough or service resource."
  }
  assert {
    condition = (
      keys(azapi_resource.tool) == ["get_module"] &&
      azapi_resource.tool["get_module"].type == "Microsoft.ApiManagement/service/apis/tools@2025-09-01-preview" &&
      azapi_resource.tool["get_module"].parent_id == azapi_resource.mcp.id &&
      azapi_resource.tool["get_module"].body.properties == {
        displayName = "get_module", description = "Read one catalogue module.", operationId = "${azapi_resource.rest.id}/operations/get-module"
      } && length(local.operations) == 3
    )
    error_message = "Only get_module is published even when the REST contract has three operations."
  }
  assert {
    condition = (
      output.mcp_api_id == azapi_resource.mcp.id && output.rest_api_id == azapi_resource.rest.id &&
      output.mcp_path == "/modules/mcp" && output.mcp_url == "https://apim-example.azure-api.net/modules/mcp" &&
      keys(output.tool_ids) == ["get_module"] &&
      azapi_resource.backend.body == { properties = { type = "Single", protocol = "http", url = "https://portal.example.com", tls = { validateCertificateChain = true, validateCertificateName = true } } }
    )
    error_message = "Stable API IDs, one MCP suffix and a strict HTTPS backend are required."
  }
  assert {
    condition = alltrue([for leg in ["rest", "mcp"] :
      azapi_resource.policy[leg].parent_id == local.api_ids[leg] && azapi_resource.diagnostics[leg].parent_id == local.api_ids[leg] &&
      alltrue([for fragment in [
        "require-scheme=\"Bearer\"", "require-expiration-time=\"true\"", "require-signed-tokens=\"true\"",
        "<issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer>",
        "<audience>api://example-portal</audience>", "<claim name=\"scp\" match=\"all\" separator=\" \">",
        "<value>access_as_user</value>", "<claim name=\"roles\" match=\"any\">", "<claim name=\"azp\" match=\"any\">",
        "<claim name=\"tid\"", "<claim name=\"ver\"", "@(context.Request.Headers.GetValueOrDefault(\"Authorization\", \"\"))"
      ] : strcontains(azapi_resource.policy[leg].body.properties.value, fragment)])
    ])
    error_message = "Both APIs require delegated scopes AND at least one role, preserving the original request Bearer."
  }
  assert {
    condition = (
      strcontains(azapi_resource.policy["rest"].body.properties.value, "<set-backend-service backend-id=\"modules-rest\"") &&
      !strcontains(azapi_resource.policy["mcp"].body.properties.value, "<set-backend-service") &&
      alltrue([for leg in ["rest", "mcp"] : alltrue([for forbidden in ["<base", "<trace", "<log-to-eventhub", "<authentication-managed-identity", "<set-body", "name=\"Host\"", "name=\"Mcp-Session-Id\"", "name=\"Accept\""] : !strcontains(local.policy[leg], forbidden)])])
    )
    error_message = "Only REST selects the external backend; neither policy may log tokens or overwrite MCP headers/Host."
  }
  assert {
    condition = alltrue(flatten([for diagnostic in azapi_resource.diagnostics : [for leg in [diagnostic.body.properties.frontend, diagnostic.body.properties.backend] : [for message in [leg.request, leg.response] :
      message.body.bytes == 0 && message.headers == [] && length(message.dataMasking.headers) == 5 &&
      alltrue([for entry in message.dataMasking.headers : entry.mode == "Mask"]) &&
      contains(message.dataMasking.headers, { mode = "Mask", value = "Authorization" }) &&
      alltrue([for entry in message.dataMasking.queryParams : entry.mode == "Hide"])
    ]]]))
    error_message = "Both API diagnostics must exclude bodies and headers; mask headers, hide credential query values."
  }
  assert {
    condition = alltrue([for release in [azapi_resource_action.rest_subscription_free, azapi_resource_action.mcp_subscription_free] :
      release.method == "PATCH" && release.when == "apply" && release.body == { properties = { subscriptionRequired = false } } && release.headers["If-Match"] == "*"
    ])
    error_message = "Use only narrow subscriptionRequired PATCHes after secured bootstrap."
  }
}

run "unchanged" {
  command = plan
  assert {
    condition     = output.mcp_api_id == run.pilot.mcp_api_id && output.rest_api_id == run.pilot.rest_api_id
    error_message = "An unchanged publication must retain its API identities."
  }
}

# Readback regression: all managed objects already exist in the pilot mock state.

run "rest_http_type_readback" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com", "type" : "http" } } }
  }
  assert {
    condition     = data.azapi_resource.publication["rest"].response_export_values == ["properties"]
    error_message = "Export the properties object so explicit null types are not filtered into absent types by AzAPI."
  }
  assert {
    condition     = data.azapi_resource.publication["rest"].output.properties.type == "http" && output.mcp_api_id == run.pilot.mcp_api_id && output.rest_api_id == run.pilot.rest_api_id
    error_message = "The distinct ARM REST response must be accepted without changing API identities."
  }
}

run "rest_http_wrong_url" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://other.example.com", "type" : "http" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_http_extra_protocol" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https", "http"], "serviceUrl" : "https://portal.example.com", "type" : "http" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_http_wrong_path" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "wrong-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com", "type" : "http" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_http_subscription_required" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : true, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com", "type" : "http" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_omitted_type_readback" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com" } } }
  }
  assert {
    condition     = !can(data.azapi_resource.publication["rest"].output.properties.type) && output.mcp_api_id == run.pilot.mcp_api_id && output.rest_api_id == run.pilot.rest_api_id
    error_message = "The distinct ARM REST response must be accepted without changing API identities."
  }
}

run "rest_omitted_wrong_url" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://other.example.com" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_omitted_extra_protocol" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https", "http"], "serviceUrl" : "https://portal.example.com" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_omitted_wrong_path" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "wrong-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_omitted_subscription_required" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : true, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_incompatible_type" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com", "type" : "mcp" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_null_type" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com", "type" : null } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_missing_service_url" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "protocols" : ["https"] } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "rest_missing_protocols" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["rest"]
    values = { "output" : { "properties" : { "path" : "modules-rest", "subscriptionRequired" : false, "serviceUrl" : "https://portal.example.com" } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "mcp_missing_type" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["mcp"]
    values = { "output" : { "properties" : { "path" : "modules", "subscriptionRequired" : false } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "mcp_wrong_type" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["mcp"]
    values = { "output" : { "properties" : { "type" : "http", "path" : "modules", "subscriptionRequired" : false } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "mcp_wrong_path" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["mcp"]
    values = { "output" : { "properties" : { "type" : "mcp", "path" : "wrong", "subscriptionRequired" : false } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "add_tools_plan" {
  command = plan
  variables {
    tools = {
      get_module         = { operation_id = "get-module", description = "Read one catalogue module." }
      search_modules     = { operation_id = "search-modules", description = "Search the catalogue." }
      preview_terragrunt = { operation_id = "preview-terragrunt", description = "Preview only for an authorized destination." }
    }
  }
  override_data {
    target = data.azapi_resource_list.tools
    values = { output = { value = [
      { name = "get_module", properties = { operationId = "/apis/modules-rest/operations/get-module" } },
      { name = "search_modules", properties = { operationId = "/apis/modules-rest/operations/search-modules" } },
      { name = "preview_terragrunt", properties = { operationId = "/apis/modules-rest/operations/preview-terragrunt" } }
    ] } }
  }
  assert {
    condition     = length(azapi_resource.tool) == 3 && output.mcp_api_id == run.pilot.mcp_api_id && output.rest_api_id == run.pilot.rest_api_id
    error_message = "Adding tools must preserve the API identities."
  }
}

run "add_tools" {
  command = apply
  variables {
    tools = {
      get_module         = { operation_id = "get-module", description = "Read one catalogue module." }
      search_modules     = { operation_id = "search-modules", description = "Search the catalogue." }
      preview_terragrunt = { operation_id = "preview-terragrunt", description = "Preview only for an authorized destination." }
    }
  }
  override_data {
    target = data.azapi_resource_list.tools
    values = { output = { value = [
      { name = "get_module", properties = { operationId = "/apis/modules-rest/operations/get-module" } },
      { name = "search_modules", properties = { operationId = "/apis/modules-rest/operations/search-modules" } },
      { name = "preview_terragrunt", properties = { operationId = "/apis/modules-rest/operations/preview-terragrunt" } }
    ] } }
  }
  assert {
    condition     = length(azapi_resource.tool) == 3 && output.mcp_api_id == run.pilot.mcp_api_id && output.rest_api_id == run.pilot.rest_api_id
    error_message = "Adding tools must preserve the API identities."
  }
}

run "remove_tools_plan" {
  command = plan
  assert {
    condition     = keys(azapi_resource.tool) == ["get_module"] && output.mcp_api_id == run.pilot.mcp_api_id
    error_message = "Removing tools must preserve the initial tool and publication."
  }
}

run "remove_added_tools" {
  command = apply
  assert {
    condition     = keys(azapi_resource.tool) == ["get_module"] && output.mcp_api_id == run.pilot.mcp_api_id
    error_message = "Removing tools must preserve the initial tool and publication."
  }
}

run "empty_allowlist" {
  command = plan
  variables { tools = {} }
  override_data {
    target = data.azapi_resource_list.tools
    values = { output = { value = [] } }
  }
  assert {
    condition     = length(azapi_resource.tool) == 0
    error_message = "An empty allowlist must expose no tool, not all REST operations."
  }
}

run "v1_and_origin" {
  command = plan
  variables {
    backend_origin_header = "https://client.example.com"
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002", token_version = "1.0"
      audiences          = ["api://example-portal"], required_scopes = ["access_as_user"], allowed_roles = ["Catalogue.Reader"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000003"]
    }
  }
  assert {
    condition = alltrue([for leg in ["rest", "mcp"] :
      strcontains(local.policy[leg], "<issuer>https://sts.windows.net/00000000-0000-0000-0000-000000000002/</issuer>") &&
      strcontains(local.policy[leg], "<claim name=\"appid\" match=\"any\">") &&
      strcontains(local.policy[leg], "<value>1.0</value>") && !strcontains(local.policy[leg], "name=\"azp\"")
    ]) && strcontains(local.policy["rest"], "<value>https://client.example.com</value>") && !strcontains(local.policy["mcp"], "name=\"Origin\"")
    error_message = "v1 must use matching issuer, version and appid; Origin applies only to REST-to-backend requests."
  }
}

run "public_gateway_rejected" {
  command = plan
  override_data {
    target = data.azapi_resource.service
    values = { output = { properties = { gatewayUrl = "https://apim-example.azure-api.net", publicNetworkAccess = "Enabled", privateEndpointConnections = [] } } }
  }
  expect_failures = [data.azapi_resource.service]
}

run "unapproved_gateway_rejected" {
  command = plan
  override_data {
    target = data.azapi_resource.service
    values = { output = { properties = { gatewayUrl = "https://apim-example.azure-api.net", publicNetworkAccess = "Disabled", privateEndpointConnections = [{ properties = { privateLinkServiceConnectionState = { status = "Pending" } } }] } } }
  }
  expect_failures = [data.azapi_resource.service]
}

run "key_required_readback_rejected" {
  command = plan
  override_data {
    target = data.azapi_resource.publication["mcp"]
    values = { output = { properties = { type = "mcp", path = "modules", subscriptionRequired = true } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "unexpected_tool_rejected" {
  command = plan
  override_data {
    target = data.azapi_resource_list.tools
    values = { output = { value = [{ name = "unexpected", properties = { operationId = "/apis/modules-rest/operations/get-module" } }] } }
  }
  expect_failures = [data.azapi_resource_list.tools]
}

run "arm_policy_formatting" {
  command = plan
  override_data {
    target = data.azapi_resource.current_policy["rest"]
    values = { "output" : { "properties" : { "value" : "<!-- ARM formatting fixture -->\n<policies><inbound><validate-jwt header-name=\"Authorization\" require-scheme=\"Bearer\" require-expiration-time=\"true\" require-signed-tokens=\"true\" failed-validation-httpcode=\"401\" failed-validation-error-message=\"Unauthorized\"><openid-config url=\"https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0/.well-known/openid-configuration\" validate-connectivity=\"false\" /><audiences><audience>api://example-portal</audience></audiences><issuers><issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer></issuers><required-claims><claim name=\"tid\" match=\"all\"><value>00000000-0000-0000-0000-000000000002</value></claim><claim name=\"ver\" match=\"all\"><value>2.0</value></claim><claim name=\"azp\" match=\"any\"><value>00000000-0000-0000-0000-000000000003</value></claim><claim name=\"scp\" match=\"all\" separator=\" \"><value>access_as_user</value></claim><claim name=\"roles\" match=\"any\"><value>Catalogue.Contributor</value><value>Catalogue.Reader</value></claim></required-claims></validate-jwt><set-header name=\"Authorization\" exists-action=\"override\"><value>@(context.Request.Headers.GetValueOrDefault(\"Authorization\", \"\"))</value></set-header><set-backend-service backend-id=\"modules-rest\" /></inbound><backend><forward-request buffer-request-body=\"false\" buffer-response=\"false\" follow-redirects=\"false\" /></backend><outbound><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></outbound><on-error><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></on-error></policies>" } } }
  }
  override_data {
    target = data.azapi_resource.current_policy["mcp"]
    values = { "output" : { "properties" : { "value" : "<!-- ARM formatting fixture -->\n<policies><inbound><validate-jwt header-name=\"Authorization\" require-scheme=\"Bearer\" require-expiration-time=\"true\" require-signed-tokens=\"true\" failed-validation-httpcode=\"401\" failed-validation-error-message=\"Unauthorized\"><openid-config url=\"https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0/.well-known/openid-configuration\" validate-connectivity=\"false\" /><audiences><audience>api://example-portal</audience></audiences><issuers><issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer></issuers><required-claims><claim name=\"tid\" match=\"all\"><value>00000000-0000-0000-0000-000000000002</value></claim><claim name=\"ver\" match=\"all\"><value>2.0</value></claim><claim name=\"azp\" match=\"any\"><value>00000000-0000-0000-0000-000000000003</value></claim><claim name=\"scp\" match=\"all\" separator=\" \"><value>access_as_user</value></claim><claim name=\"roles\" match=\"any\"><value>Catalogue.Contributor</value><value>Catalogue.Reader</value></claim></required-claims></validate-jwt><set-header name=\"Authorization\" exists-action=\"override\"><value>@(context.Request.Headers.GetValueOrDefault(\"Authorization\", \"\"))</value></set-header></inbound><backend><forward-request buffer-request-body=\"false\" buffer-response=\"false\" follow-redirects=\"false\" /></backend><outbound><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></outbound><on-error><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></on-error></policies>" } } }
  }
  assert {
    condition     = alltrue([for leg in ["rest", "mcp"] : local.policy[leg] == data.azapi_resource.current_policy[leg].output.properties.value])
    error_message = "Equivalent ARM comment/whitespace rendering must be reused exactly."
  }
}

run "auth_change_not_ignored" {
  command = plan
  override_data {
    target = data.azapi_resource.current_policy["rest"]
    values = { "output" : { "properties" : { "value" : "<!-- ARM formatting fixture -->\n<policies><inbound><validate-jwt header-name=\"Authorization\" require-scheme=\"Bearer\" require-expiration-time=\"true\" require-signed-tokens=\"true\" failed-validation-httpcode=\"401\" failed-validation-error-message=\"Unauthorized\"><openid-config url=\"https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0/.well-known/openid-configuration\" validate-connectivity=\"false\" /><audiences><audience>api://example-portal</audience></audiences><issuers><issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer></issuers><required-claims><claim name=\"tid\" match=\"all\"><value>00000000-0000-0000-0000-000000000002</value></claim><claim name=\"ver\" match=\"all\"><value>2.0</value></claim><claim name=\"azp\" match=\"any\"><value>00000000-0000-0000-0000-000000000003</value></claim><claim name=\"scp\" match=\"all\" separator=\" \"><value>access_as_user</value></claim><claim name=\"roles\" match=\"any\"><value>Catalogue.Contributor</value><value>Catalogue.Reader</value></claim></required-claims></validate-jwt><set-header name=\"Authorization\" exists-action=\"override\"><value>@(context.Request.Headers.GetValueOrDefault(\"Authorization\", \"\"))</value></set-header><set-backend-service backend-id=\"modules-rest\" /></inbound><backend><forward-request buffer-request-body=\"false\" buffer-response=\"false\" follow-redirects=\"false\" /></backend><outbound><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></outbound><on-error><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></on-error></policies>" } } }
  }
  override_data {
    target = data.azapi_resource.current_policy["mcp"]
    values = { "output" : { "properties" : { "value" : "<!-- ARM formatting fixture -->\n<policies><inbound><validate-jwt header-name=\"Authorization\" require-scheme=\"Bearer\" require-expiration-time=\"true\" require-signed-tokens=\"true\" failed-validation-httpcode=\"401\" failed-validation-error-message=\"Unauthorized\"><openid-config url=\"https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0/.well-known/openid-configuration\" validate-connectivity=\"false\" /><audiences><audience>api://example-portal</audience></audiences><issuers><issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer></issuers><required-claims><claim name=\"tid\" match=\"all\"><value>00000000-0000-0000-0000-000000000002</value></claim><claim name=\"ver\" match=\"all\"><value>2.0</value></claim><claim name=\"azp\" match=\"any\"><value>00000000-0000-0000-0000-000000000003</value></claim><claim name=\"scp\" match=\"all\" separator=\" \"><value>access_as_user</value></claim><claim name=\"roles\" match=\"any\"><value>Catalogue.Contributor</value><value>Catalogue.Reader</value></claim></required-claims></validate-jwt><set-header name=\"Authorization\" exists-action=\"override\"><value>@(context.Request.Headers.GetValueOrDefault(\"Authorization\", \"\"))</value></set-header></inbound><backend><forward-request buffer-request-body=\"false\" buffer-response=\"false\" follow-redirects=\"false\" /></backend><outbound><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></outbound><on-error><set-header name=\"Authorization\" exists-action=\"delete\" /><set-header name=\"Proxy-Authorization\" exists-action=\"delete\" /><set-header name=\"Ocp-Apim-Subscription-Key\" exists-action=\"delete\" /></on-error></policies>" } } }
  }
  variables {
    access_policy = {
      tenant_id       = "00000000-0000-0000-0000-000000000002"
      audiences       = ["api://changed-portal"]
      required_scopes = ["access_as_user", "extra_scope"]
      allowed_roles   = ["Changed.Reader"]
    }
  }
  assert {
    condition     = alltrue([for leg in ["rest", "mcp"] : local.policy[leg] != data.azapi_resource.current_policy[leg].output.properties.value && strcontains(local.policy[leg], "<audience>api://changed-portal</audience>") && strcontains(local.policy[leg], "<value>extra_scope</value>") && strcontains(local.policy[leg], "<value>Changed.Reader</value>")])
    error_message = "Readback formatting must never mask real audience/scope/role changes."
  }
}
