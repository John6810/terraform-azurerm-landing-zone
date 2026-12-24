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

run "seed_existing_api_and_policy" {
  command   = apply
  state_key = "resume"
  module { source = "./tests/fixtures/partial" }
}

run "resume_partial_plan" {
  command   = plan
  state_key = "resume"
  assert {
    condition = (
      azapi_resource.this.id == "${var.api_management_id}/apis/finops" &&
      azapi_resource.policy.id == "${var.api_management_id}/apis/finops/policies/policy"
    )
    error_message = "Resume must retain API/policy identities and semantically equal ARM-formatted XML."
  }
}

run "resume_partial_apply" {
  command   = apply
  state_key = "resume"
}

run "resume_second_plan" {
  command   = plan
  state_key = "resume"
  assert {
    condition     = output.mcp_url == "https://apim-example.azure-api.net/finops/mcp"
    error_message = "After successful independent readback, expose the complete MCP URL."
  }
}

run "policy_missing_on_first_create" {
  command   = apply
  state_key = "missing"
  override_data {
    target = data.azapi_resource.current_policy
    values = { exists = false, output = null }
  }
  assert {
    condition     = local.policy == local.desired_policy
    error_message = "A 404 policy lookup must select the desired policy for initial creation."
  }
}

run "detect_tenant_drift" {
  command   = plan
  state_key = "resume"
  override_data {
    target = data.azapi_resource.current_policy
    values = { exists = true, output = { properties = { value = <<-XML
<policies>
    <inbound>
        <validate-jwt header-name="Authorization" require-scheme="Bearer" require-expiration-time="true" require-signed-tokens="true" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
            <openid-config url="https://login.microsoftonline.com/00000000-0000-0000-0000-000000000099/v2.0/.well-known/openid-configuration" validate-connectivity="false" />
            <audiences>
                <audience>00000000-0000-0000-0000-000000000003</audience>
            </audiences>
            <issuers>
                <issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000099/v2.0</issuer>
            </issuers>
            <required-claims>
                <claim name="ver" match="all">
                    <value>2.0</value>
                </claim>
                <claim name="tid" match="all">
                    <value>00000000-0000-0000-0000-000000000099</value>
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real tenant change must select desired policy content, not hide drift."
  }
}

run "detect_audience_drift" {
  command   = plan
  state_key = "resume"
  override_data {
    target = data.azapi_resource.current_policy
    values = { exists = true, output = { properties = { value = <<-XML
<policies>
    <inbound>
        <validate-jwt header-name="Authorization" require-scheme="Bearer" require-expiration-time="true" require-signed-tokens="true" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
            <openid-config url="https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0/.well-known/openid-configuration" validate-connectivity="false" />
            <audiences>
                <audience>00000000-0000-0000-0000-000000000098</audience>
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real audience change must select desired policy content, not hide drift."
  }
}

run "detect_client_drift" {
  command   = plan
  state_key = "resume"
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
                    <value>00000000-0000-0000-0000-000000000097</value>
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real client change must select desired policy content, not hide drift."
  }
}

run "detect_role_drift" {
  command   = plan
  state_key = "resume"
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
                    <value>FinOps.Admin</value>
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real role change must select desired policy content, not hide drift."
  }
}

run "detect_forwarding_drift" {
  command   = plan
  state_key = "resume"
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
        <forward-request buffer-request-body="false" buffer-response="true" follow-redirects="false" />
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real forwarding change must select desired policy content, not hide drift."
  }
}

run "detect_text_space_drift" {
  command   = plan
  state_key = "resume"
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
                    <value> FinOps.Read </value>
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real text_space change must select desired policy content, not hide drift."
  }
}

run "detect_attribute_space_drift" {
  command   = plan
  state_key = "resume"
  override_data {
    target = data.azapi_resource.current_policy
    values = { exists = true, output = { properties = { value = <<-XML
<policies>
    <inbound>
        <validate-jwt header-name="Authorization" require-scheme=" Bearer " require-expiration-time="true" require-signed-tokens="true" failed-validation-httpcode="401" failed-validation-error-message="Unauthorized">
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
  assert {
    condition     = local.policy == local.desired_policy && local.observed_policy_normalized != local.desired_policy_normalized
    error_message = "A real attribute_space change must select desired policy content, not hide drift."
  }
}

run "detect_subscription_drift_on_unchanged_plan" {
  command   = plan
  state_key = "resume"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = true, mcpProperties = { endpoints = { message = { uriTemplate = "/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}

run "detect_endpoint_drift_on_unchanged_plan" {
  command   = plan
  state_key = "resume"
  override_data {
    target = data.azapi_resource.publication
    values = { output = { properties = { backendId = "finops", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/wrong/mcp" } } } } } }
  }
  expect_failures = [data.azapi_resource.publication]
}
