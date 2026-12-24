# Two existing resources are seeded by a MOCK apply, never imported from Azure.
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { output = { properties = { url = "https://finops.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true }, gatewayUrl = "https://apim-example.azure-api.net", backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }
}

override_resource {
  target = azapi_resource.this
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/finops" }
}

override_resource {
  target = azapi_resource.policy
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/finops/policies/policy" }
}

override_data {
  target = data.azapi_resource.current_policy
  values = { exists = true, output = { properties = { value = <<-XML
<policies>
    <inbound>
        <validate-jwt header-name="Authorization" require-scheme="Bearer" require-expiration-time="true" require-signed-tokens="true" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
            <openid-config url="https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0/.well-known/openid-configuration" validate-connectivity="false" />
            <audiences>
                <audience>00000000-0000-0000-0000-000000000003</audience>
            </audiences>
            <issuers>
                <issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer>
            </issuers>
            <required-claims>
                <claim name="ver" match="all">
                    <value>2.0</value>
                </claim>
                <claim name="tid" match="all">
                    <value>00000000-0000-0000-0000-000000000002</value>
                </claim>
                <claim name="azp" match="any">
                    <value>00000000-0000-0000-0000-000000000004</value>
                </claim>
                <claim name="roles" match="all">
                    <value>FinOps.Read</value>
                </claim>
            </required-claims>
        </validate-jwt>
    </inbound>
    <backend>
        <forward-request buffer-request-body="false" buffer-response="false" follow-redirects="false" />
    </backend>
    <outbound>
        <set-header name="Authorization" exists-action="delete" />
        <set-header name="Proxy-Authorization" exists-action="delete" />
        <set-header name="Ocp-Apim-Subscription-Key" exists-action="delete" />
    </outbound>
    <on-error>
        <set-header name="Authorization" exists-action="delete" />
        <set-header name="Proxy-Authorization" exists-action="delete" />
        <set-header name="Ocp-Apim-Subscription-Key" exists-action="delete" />
    </on-error>
</policies>
XML
  } } }
}

override_resource {
  target = azapi_resource.backend
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/finops" }
}

variables {
  api_management_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name              = "finops"
  path_prefix       = "finops"
  backend_origin    = "https://finops.example.com"
  access_policy = {
    tenant_id          = "00000000-0000-0000-0000-000000000002"
    audiences          = ["00000000-0000-0000-0000-000000000003"]
    allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
    required_roles     = ["FinOps.Read"]
  }
}


run "seed_published_without_backend" {
  command   = apply
  state_key = "published"
  module { source = "./tests/fixtures/published" }
}

run "upgrade_published_plan" {
  command   = plan
  state_key = "published"
  assert {
    condition     = azapi_resource.this.id == "${var.api_management_id}/apis/finops" && azapi_resource.policy.id == "${var.api_management_id}/apis/finops/policies/policy" && azapi_resource.this.body.properties.backendId == "finops" && !azapi_resource.this.body.properties.subscriptionRequired
    error_message = "Upgrade must retain API/policy identities and subscription-free access while adding the named external backend."
  }
}

run "upgrade_published_apply" {
  command   = apply
  state_key = "published"
  assert {
    condition     = output.mcp_url == "https://apim-example.azure-api.net/finops/mcp" && azapi_resource.policy.body.properties.value == local.observed_policy && data.azapi_resource.backend.output.properties.url == "https://finops.example.com"
    error_message = "Upgrade must preserve the Foundry URL and effective JWT policy, with an independently verified backend."
  }
}

run "upgrade_second_plan" {
  command   = plan
  state_key = "published"
}

run "reject_missing_backend_link" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = null, subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "reject_wrong_backend_link" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "other", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "reject_arm_id_instead_of_backend_name" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "reject_backend_path_duplicated" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.backend
    values = { output = { properties = { url = "https://finops.example.com/mcp", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true } } } }
  }
  expect_failures = [data.azapi_resource.backend]
}

run "reject_wrong_backend_origin" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.backend
    values = { output = { properties = { url = "https://other.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true } } } }
  }
  expect_failures = [data.azapi_resource.backend]
}

run "reject_backend_http" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.backend
    values = { output = { properties = { url = "http://finops.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true } } } }
  }
  expect_failures = [data.azapi_resource.backend]
}

run "reject_disabled_certificate_chain" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.backend
    values = { output = { properties = { url = "https://finops.example.com", protocol = "http", tls = { validateCertificateChain = false, validateCertificateName = true } } } }
  }
  expect_failures = [data.azapi_resource.backend]
}

run "reject_disabled_certificate_name" {
  command   = plan
  state_key = "published"
  override_data {
    target = data.azapi_resource.backend
    values = { output = { properties = { url = "https://finops.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = false } } } }
  }
  expect_failures = [data.azapi_resource.backend]
}
