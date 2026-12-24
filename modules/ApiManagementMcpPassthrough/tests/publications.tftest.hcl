# Synthetic apply/plan/removal sequence; there is no real Azure provider.
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { output = { properties = { url = "https://finops.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true }, gatewayUrl = "https://apim-example.azure-api.net", backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }

}

override_resource {
  target = module.publication["finops"].azapi_resource.this
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/finops" }
}

override_resource {
  target = module.publication["catalog"].azapi_resource.this
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/catalog" }
}

override_data {
  target = module.publication["catalog"].data.azapi_resource.publication
  values = { output = { properties = { backendId = "catalog", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
}

override_data {
  target = module.publication["catalog"].data.azapi_resource.backend
  values = { output = { properties = { url = "https://catalog.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true } } } }
}

override_resource {
  target = module.publication["finops"].azapi_resource.backend
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/finops" }
}

override_resource {
  target = module.publication["catalog"].azapi_resource.backend
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/catalog" }
}

run "two_publications" {
  command = apply
  module { source = "./tests/fixtures/publications" }
  assert {
    condition = (
      length(output.ids) == 2 && output.ids["finops"] != output.ids["catalog"] &&
      output.urls["finops"] == "https://apim-example.azure-api.net/finops/mcp" &&
      output.urls["catalog"] == "https://apim-example.azure-api.net/catalog/mcp"
    )
    error_message = "Two publications must coexist on the same gateway with distinct API IDs and paths."
  }
}

run "unchanged_two_publications" {
  command = plan
  module { source = "./tests/fixtures/publications" }
  assert {
    condition     = output.ids == run.two_publications.ids && output.urls == run.two_publications.urls
    error_message = "The unchanged second plan must preserve both publications."
  }
}

run "remove_catalog_plan" {
  command = plan
  module { source = "./tests/fixtures/publications" }
  variables { publications = ["finops"] }
  assert {
    condition = (
      keys(output.ids) == ["finops"] &&
      output.ids["finops"] == run.two_publications.ids["finops"] &&
      output.urls["finops"] == run.two_publications.urls["finops"]
    )
    error_message = "Removing catalog must preserve the FinOps route, ID and URL."
  }
}

run "remove_catalog_mock_apply" {
  command = apply
  module { source = "./tests/fixtures/publications" }
  variables { publications = ["finops"] }
}

run "remaining_publication_unchanged" {
  command = plan
  module { source = "./tests/fixtures/publications" }
  variables { publications = ["finops"] }
  assert {
    condition     = output.ids["finops"] == run.two_publications.ids["finops"]
    error_message = "The surviving publication must remain unchanged after the other is removed."
  }
}
