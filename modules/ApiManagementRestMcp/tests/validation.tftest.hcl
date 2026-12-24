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


run "invalid_apim_id" {
  command = plan
  variables {
    api_management_id = "not-an-id"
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

run "duplicate_mcp_suffix" {
  command = plan
  variables {
    path_prefix = "modules/mcp"
  }
  expect_failures = [var.path_prefix]
}

run "path_traversal" {
  command = plan
  variables {
    path_prefix = "../modules"
  }
  expect_failures = [var.path_prefix]
}

run "insecure_backend" {
  command = plan
  variables {
    backend_url = "http://portal.example.com"
  }
  expect_failures = [var.backend_url]
}

run "malformed_backend" {
  command = plan
  variables {
    backend_url = "bad"
  }
  expect_failures = [var.backend_url]
}

run "backend_query" {
  command = plan
  variables {
    backend_url = "https://portal.example.com?token=x"
  }
  expect_failures = [var.backend_url]
}

run "invalid_origin" {
  command = plan
  variables {
    backend_origin_header = "https://portal.example.com/path"
  }
  expect_failures = [var.backend_origin_header]
}

run "unknown_operation" {
  command = plan
  variables {
    tools = { get_module = { operation_id = "missing", description = "Read." } }
  }
  expect_failures = [var.tools]
}

run "empty_tool_description" {
  command = plan
  variables {
    tools = { get_module = { operation_id = "get-module", description = " " } }
  }
  expect_failures = [var.tools]
}

run "invalid_tool_name" {
  command = plan
  variables {
    tools = { "-bad" = { operation_id = "get-module", description = "Read." } }
  }
  expect_failures = [var.tools]
}

run "invalid_required_scopes" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "00000000-0000-0000-0000-000000000002", "audiences" : ["api://example-portal"], "required_scopes" : [], "allowed_roles" : ["Catalogue.Reader"] }
  }
  expect_failures = [var.access_policy]
}

run "invalid_required_scopes_space" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "00000000-0000-0000-0000-000000000002", "audiences" : ["api://example-portal"], "required_scopes" : ["access_as_user other"], "allowed_roles" : ["Catalogue.Reader"] }
  }
  expect_failures = [var.access_policy]
}

run "invalid_allowed_roles" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "00000000-0000-0000-0000-000000000002", "audiences" : ["api://example-portal"], "required_scopes" : ["access_as_user"], "allowed_roles" : [] }
  }
  expect_failures = [var.access_policy]
}

run "invalid_audiences" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "00000000-0000-0000-0000-000000000002", "audiences" : [], "required_scopes" : ["access_as_user"], "allowed_roles" : ["Catalogue.Reader"] }
  }
  expect_failures = [var.access_policy]
}

run "invalid_token_version" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "00000000-0000-0000-0000-000000000002", "audiences" : ["api://example-portal"], "required_scopes" : ["access_as_user"], "allowed_roles" : ["Catalogue.Reader"], "token_version" : "3.0" }
  }
  expect_failures = [var.access_policy]
}

run "invalid_tenant_id" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "bad", "audiences" : ["api://example-portal"], "required_scopes" : ["access_as_user"], "allowed_roles" : ["Catalogue.Reader"] }
  }
  expect_failures = [var.access_policy]
}

run "invalid_allowed_client_ids" {
  command = plan
  variables {
    access_policy = { "tenant_id" : "00000000-0000-0000-0000-000000000002", "audiences" : ["api://example-portal"], "required_scopes" : ["access_as_user"], "allowed_roles" : ["Catalogue.Reader"], "allowed_client_ids" : ["bad"] }
  }
  expect_failures = [var.access_policy]
}

run "missing_operation_id" {
  command = plan
  variables {
    tools            = {}
    openapi_document = "{\"openapi\": \"3.0.3\", \"info\": {\"title\": \"Example module catalogue\", \"version\": \"1.0.0\"}, \"paths\": {\"/api/modules/{name}\": {\"get\": {\"parameters\": [{\"name\": \"name\", \"in\": \"path\", \"required\": true, \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Catalogue module with name, inputs, outputs, dependencies and revision\"}}}}, \"/api/modules\": {\"get\": {\"operationId\": \"search-modules\", \"parameters\": [{\"name\": \"query\", \"in\": \"query\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Matching modules\"}}}}, \"/api/preview\": {\"post\": {\"operationId\": \"preview-terragrunt\", \"requestBody\": {\"required\": true, \"content\": {\"application/json\": {\"schema\": {\"type\": \"object\", \"required\": [\"module\", \"destination\"], \"properties\": {\"module\": {\"type\": \"string\"}, \"destination\": {\"type\": \"string\"}}}}}}, \"responses\": {\"200\": {\"description\": \"Authorized preview; no deployment\"}, \"403\": {\"description\": \"Caller cannot preview for this destination\"}}}}}}"
  }
  expect_failures = [var.openapi_document]
}

run "unstable_operation_id" {
  command = plan
  variables {
    tools            = {}
    openapi_document = "{\"openapi\": \"3.0.3\", \"info\": {\"title\": \"Example module catalogue\", \"version\": \"1.0.0\"}, \"paths\": {\"/api/modules/{name}\": {\"get\": {\"operationId\": \"Get_Module\", \"parameters\": [{\"name\": \"name\", \"in\": \"path\", \"required\": true, \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Catalogue module with name, inputs, outputs, dependencies and revision\"}}}}, \"/api/modules\": {\"get\": {\"operationId\": \"search-modules\", \"parameters\": [{\"name\": \"query\", \"in\": \"query\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Matching modules\"}}}}, \"/api/preview\": {\"post\": {\"operationId\": \"preview-terragrunt\", \"requestBody\": {\"required\": true, \"content\": {\"application/json\": {\"schema\": {\"type\": \"object\", \"required\": [\"module\", \"destination\"], \"properties\": {\"module\": {\"type\": \"string\"}, \"destination\": {\"type\": \"string\"}}}}}}, \"responses\": {\"200\": {\"description\": \"Authorized preview; no deployment\"}, \"403\": {\"description\": \"Caller cannot preview for this destination\"}}}}}}"
  }
  expect_failures = [var.openapi_document]
}

run "duplicate_operation_id" {
  command = plan
  variables {
    tools            = {}
    openapi_document = "{\"openapi\": \"3.0.3\", \"info\": {\"title\": \"Example module catalogue\", \"version\": \"1.0.0\"}, \"paths\": {\"/api/modules/{name}\": {\"get\": {\"operationId\": \"get-module\", \"parameters\": [{\"name\": \"name\", \"in\": \"path\", \"required\": true, \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Catalogue module with name, inputs, outputs, dependencies and revision\"}}}}, \"/api/modules\": {\"get\": {\"operationId\": \"get-module\", \"parameters\": [{\"name\": \"query\", \"in\": \"query\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Matching modules\"}}}}, \"/api/preview\": {\"post\": {\"operationId\": \"preview-terragrunt\", \"requestBody\": {\"required\": true, \"content\": {\"application/json\": {\"schema\": {\"type\": \"object\", \"required\": [\"module\", \"destination\"], \"properties\": {\"module\": {\"type\": \"string\"}, \"destination\": {\"type\": \"string\"}}}}}}, \"responses\": {\"200\": {\"description\": \"Authorized preview; no deployment\"}, \"403\": {\"description\": \"Caller cannot preview for this destination\"}}}}}}"
  }
  expect_failures = [var.openapi_document]
}

run "authorization_parameter" {
  command = plan
  variables {
    tools            = {}
    openapi_document = "{\"openapi\": \"3.0.3\", \"info\": {\"title\": \"Example module catalogue\", \"version\": \"1.0.0\"}, \"paths\": {\"/api/modules/{name}\": {\"get\": {\"operationId\": \"get-module\", \"parameters\": [{\"name\": \"name\", \"in\": \"path\", \"required\": true, \"schema\": {\"type\": \"string\"}}, {\"name\": \"Authorization\", \"in\": \"header\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Catalogue module with name, inputs, outputs, dependencies and revision\"}}}}, \"/api/modules\": {\"get\": {\"operationId\": \"search-modules\", \"parameters\": [{\"name\": \"query\", \"in\": \"query\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Matching modules\"}}}}, \"/api/preview\": {\"post\": {\"operationId\": \"preview-terragrunt\", \"requestBody\": {\"required\": true, \"content\": {\"application/json\": {\"schema\": {\"type\": \"object\", \"required\": [\"module\", \"destination\"], \"properties\": {\"module\": {\"type\": \"string\"}, \"destination\": {\"type\": \"string\"}}}}}}, \"responses\": {\"200\": {\"description\": \"Authorized preview; no deployment\"}, \"403\": {\"description\": \"Caller cannot preview for this destination\"}}}}}}"
  }
  expect_failures = [var.openapi_document]
}

run "remote_reference" {
  command = plan
  variables {
    tools            = {}
    openapi_document = "{\"openapi\": \"3.0.3\", \"info\": {\"title\": \"Example module catalogue\", \"version\": \"1.0.0\"}, \"paths\": {\"/api/modules/{name}\": {\"get\": {\"operationId\": \"get-module\", \"parameters\": [{\"name\": \"name\", \"in\": \"path\", \"required\": true, \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Catalogue module with name, inputs, outputs, dependencies and revision\"}}}}, \"/api/modules\": {\"get\": {\"operationId\": \"search-modules\", \"parameters\": [{\"name\": \"query\", \"in\": \"query\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Matching modules\"}}}}, \"/api/preview\": {\"post\": {\"operationId\": \"preview-terragrunt\", \"requestBody\": {\"required\": true, \"content\": {\"application/json\": {\"schema\": {\"type\": \"object\", \"required\": [\"module\", \"destination\"], \"properties\": {\"module\": {\"type\": \"string\"}, \"destination\": {\"type\": \"string\"}}}}}}, \"responses\": {\"200\": {\"description\": \"Authorized preview; no deployment\"}, \"403\": {\"description\": \"Caller cannot preview for this destination\"}}}}}, \"components\": {\"schemas\": {\"Remote\": {\"$ref\": \"https://example.com/schema.json\"}}}}"
  }
  expect_failures = [var.openapi_document]
}

run "unsupported_swagger" {
  command = plan
  variables {
    tools            = {}
    openapi_document = "{\"openapi\": \"2.0\", \"info\": {\"title\": \"Example module catalogue\", \"version\": \"1.0.0\"}, \"paths\": {\"/api/modules/{name}\": {\"get\": {\"operationId\": \"get-module\", \"parameters\": [{\"name\": \"name\", \"in\": \"path\", \"required\": true, \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Catalogue module with name, inputs, outputs, dependencies and revision\"}}}}, \"/api/modules\": {\"get\": {\"operationId\": \"search-modules\", \"parameters\": [{\"name\": \"query\", \"in\": \"query\", \"schema\": {\"type\": \"string\"}}], \"responses\": {\"200\": {\"description\": \"Matching modules\"}}}}, \"/api/preview\": {\"post\": {\"operationId\": \"preview-terragrunt\", \"requestBody\": {\"required\": true, \"content\": {\"application/json\": {\"schema\": {\"type\": \"object\", \"required\": [\"module\", \"destination\"], \"properties\": {\"module\": {\"type\": \"string\"}, \"destination\": {\"type\": \"string\"}}}}}}, \"responses\": {\"200\": {\"description\": \"Authorized preview; no deployment\"}, \"403\": {\"description\": \"Caller cannot preview for this destination\"}}}}}}"
  }
  expect_failures = [var.openapi_document]
}
