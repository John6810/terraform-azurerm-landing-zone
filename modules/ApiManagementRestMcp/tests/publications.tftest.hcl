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
  target = module.publication["first"].azapi_resource.mcp
  values = { "id" : "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/first" }
}

override_resource {
  target = module.publication["first"].azapi_resource.rest
  values = { "id" : "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/first-rest" }
}

override_resource {
  target = module.publication["first"].azapi_resource.backend
  values = { "id" : "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/first-rest" }
}

override_data {
  target = module.publication["first"].data.azapi_resource.service
  values = { "output" : { "properties" : { "gatewayUrl" : "https://apim-example.azure-api.net", "publicNetworkAccess" : "Disabled", "privateEndpointConnections" : [{ "properties" : { "privateLinkServiceConnectionState" : { "status" : "Approved" } } }] } } }
}

override_data {
  target = module.publication["first"].data.azapi_resource.backend
  values = { "output" : { "properties" : { "url" : "https://portal.example.com", "tls" : { "validateCertificateChain" : true, "validateCertificateName" : true } } } }
}

override_data {
  target = module.publication["first"].data.azapi_resource.publication["mcp"]
  values = { "output" : { "properties" : { "type" : "mcp", "path" : "first", "subscriptionRequired" : false } } }
}

override_data {
  target = module.publication["first"].data.azapi_resource.publication["rest"]
  values = { "output" : { "properties" : { "type" : "http", "path" : "first-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com" } } }
}

override_data {
  target = module.publication["first"].data.azapi_resource_list.tools
  values = { "output" : { "value" : [{ "name" : "get_module", "properties" : { "operationId" : "/apis/first-rest/operations/get-module" } }] } }
}

override_resource {
  target = module.publication["second"].azapi_resource.mcp
  values = { "id" : "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/second" }
}

override_resource {
  target = module.publication["second"].azapi_resource.rest
  values = { "id" : "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/second-rest" }
}

override_resource {
  target = module.publication["second"].azapi_resource.backend
  values = { "id" : "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/second-rest" }
}

override_data {
  target = module.publication["second"].data.azapi_resource.service
  values = { "output" : { "properties" : { "gatewayUrl" : "https://apim-example.azure-api.net", "publicNetworkAccess" : "Disabled", "privateEndpointConnections" : [{ "properties" : { "privateLinkServiceConnectionState" : { "status" : "Approved" } } }] } } }
}

override_data {
  target = module.publication["second"].data.azapi_resource.backend
  values = { "output" : { "properties" : { "url" : "https://portal.example.com", "tls" : { "validateCertificateChain" : true, "validateCertificateName" : true } } } }
}

override_data {
  target = module.publication["second"].data.azapi_resource.publication["mcp"]
  values = { "output" : { "properties" : { "type" : "mcp", "path" : "second", "subscriptionRequired" : false } } }
}

override_data {
  target = module.publication["second"].data.azapi_resource.publication["rest"]
  values = { "output" : { "properties" : { "type" : "http", "path" : "second-rest", "subscriptionRequired" : false, "protocols" : ["https"], "serviceUrl" : "https://portal.example.com" } } }
}

override_data {
  target = module.publication["second"].data.azapi_resource_list.tools
  values = { "output" : { "value" : [{ "name" : "get_module", "properties" : { "operationId" : "/apis/second-rest/operations/get-module" } }] } }
}

run "two_publications" {
  command = apply
  module { source = "./tests/fixtures/publications" }
  assert {
    condition     = output.urls == { first = "https://apim-example.azure-api.net/first/mcp", second = "https://apim-example.azure-api.net/second/mcp" }
    error_message = "Both publications must have separate stable client paths on the same gateway."
  }
}
run "two_unchanged" {
  command = plan
  module { source = "./tests/fixtures/publications" }
}
run "remove_first_tool" {
  command = plan
  module { source = "./tests/fixtures/publications" }
  variables { first_tools = {} }
  override_data {
    target = module.publication["first"].data.azapi_resource_list.tools
    values = { output = { value = [] } }
  }
  assert {
    condition     = output.urls == run.two_publications.urls
    error_message = "Removing a tool in the first publication must preserve both API URLs."
  }
}
