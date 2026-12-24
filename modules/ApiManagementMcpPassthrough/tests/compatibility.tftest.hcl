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


run "seed_f682_finops" {
  command   = apply
  state_key = "f682"
  module { source = "./tests/fixtures/f682" }
}

run "f682_module_only_upgrade" {
  command   = plan
  state_key = "f682"
  assert {
    condition     = azapi_resource.policy.body.properties.value == local.observed_policy && azapi_resource.this.id == "${var.api_management_id}/apis/finops" && output.mcp_url == "https://apim-example.azure-api.net/finops/mcp" && var.backend_api_version == null && var.access_policy.mode == "application_roles" && var.access_policy.token_version == "2.0"
    error_message = "Module-only upgrade must keep FinOps policy, resource IDs, endpoint and default authentication unchanged."
  }
}

run "default_policy_render_unchanged" {
  command   = plan
  state_key = "f682"
  assert {
    condition = replace(local.desired_policy, "\r\n", "\n") == replace(templatefile("${path.module}/tests/fixtures/f682/policy-default.xml.tftpl", {
      tenant_id             = local.tenant_id
      audiences             = local.audiences
      client_ids            = sort([for id in var.access_policy.allowed_client_ids : lower(id)])
      roles                 = local.roles
      backend_origin_header = var.backend_origin_header
    }), "\r\n", "\n")
    error_message = "Default policy content must be identical to f682, including claims, streaming and forwarding (apart from checkout line endings)."
  }
}

run "f682_explicit_null_options" {
  command   = plan
  state_key = "f682"
  variables {
    backend_api_version = null
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["00000000-0000-0000-0000-000000000003"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = ["FinOps.Read"]
      required_scopes    = null
      mode               = null
      token_version      = null
    }
  }
}
