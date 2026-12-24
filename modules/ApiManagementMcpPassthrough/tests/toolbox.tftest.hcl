# Every infrastructure provider is mocked, including apply and teardown.
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { output = { properties = { url = "https://foundry.example.com", protocol = "http", tls = { validateCertificateChain = true, validateCertificateName = true }, gatewayUrl = "https://apim-example.azure-api.net/", backendId = "toolbox", subscriptionRequired = false, mcpProperties = { endpoints = { message = { uriTemplate = "/api/projects/example/toolboxes/example/versions/1/mcp" } } } } } }
  }

}

override_resource {
  target = azapi_resource.this
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/apis/toolbox" }
}

override_resource {
  target = azapi_resource.backend
  values = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example/backends/toolbox" }
}

variables {
  api_management_id     = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.ApiManagement/service/apim-example"
  name                  = "toolbox"
  path_prefix           = "/toolbox/"
  backend_origin        = "https://foundry.example.com/"
  backend_mcp_path      = "/api/projects/example/toolboxes/example/versions/1/mcp"
  backend_api_version   = "v1"
  backend_origin_header = "https://agent.example.com"
  access_policy = {
    tenant_id          = "00000000-0000-0000-0000-000000000002"
    audiences          = ["https://ai.azure.com"]
    allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
    mode               = "delegated_user"
    token_version      = "1.0"
    required_scopes    = ["user_impersonation"]
  }
}

run "toolbox_v1_create" {
  command = apply
  assert {
    condition = (
      output.mcp_url == "https://apim-example.azure-api.net/toolbox/mcp" &&
      azapi_resource.backend.body.properties.url == "https://foundry.example.com" &&
      azapi_resource.this.body.properties.mcpProperties.endpoints == { message = { uriTemplate = "/api/projects/example/toolboxes/example/versions/1/mcp" } } &&
      data.azapi_resource.publication.output.properties.backendId == "toolbox" &&
      !data.azapi_resource.publication.output.properties.subscriptionRequired
    )
    error_message = "Toolbox client URL must remain clean; backend origin/path are separate and used once, with the explicit backend and subscription-free readiness."
  }
  assert {
    condition = alltrue([for fragment in [
      "<issuer>https://sts.windows.net/00000000-0000-0000-0000-000000000002/</issuer>",
      "url=\"https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/.well-known/openid-configuration\"",
      "<claim name=\"ver\" match=\"all\"><value>1.0</value></claim>",
      "<claim name=\"tid\" match=\"all\"><value>00000000-0000-0000-0000-000000000002</value></claim>",
      "<claim name=\"appid\" match=\"any\">", "<value>00000000-0000-0000-0000-000000000004</value>",
      "<claim name=\"scp\" match=\"all\" separator=\" \">", "<value>user_impersonation</value>",
      "<audience>https://ai.azure.com</audience>",
      "<set-query-parameter name=\"api-version\" exists-action=\"override\"><value>v1</value></set-query-parameter>",
      "<set-header name=\"Origin\" exists-action=\"override\"><value>https://agent.example.com</value></set-header>",
      "require-expiration-time=\"true\" require-signed-tokens=\"true\"",
      "buffer-request-body=\"false\" buffer-response=\"false\" follow-redirects=\"false\""
    ] : strcontains(local.desired_policy, fragment)]) && !strcontains(local.desired_policy, "name=\"roles\"") && !strcontains(local.desired_policy, "name=\"azp\"") && length(regexall("<set-query-parameter", local.desired_policy)) == 1
    error_message = "Delegated v1 must validate the complete profile, exact scope elements and fixed single api-version, retaining Origin and streaming."
  }
}

run "toolbox_unchanged_plan" {
  command = plan
}

run "toolbox_v2_multiple_scopes" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      token_version      = "2.0"
      required_scopes    = ["user_impersonation", "read_catalog"]
    }
  }
  assert {
    condition     = strcontains(local.desired_policy, "<claim name=\"azp\" match=\"any\">") && strcontains(local.desired_policy, "<claim name=\"ver\" match=\"all\"><value>2.0</value></claim>") && strcontains(local.desired_policy, "<issuer>https://login.microsoftonline.com/00000000-0000-0000-0000-000000000002/v2.0</issuer>") && strcontains(local.desired_policy, "/v2.0/.well-known/openid-configuration") && strcontains(local.desired_policy, "<value>read_catalog</value>") && strcontains(local.desired_policy, "<value>user_impersonation</value>") && !strcontains(local.desired_policy, "name=\"appid\"")
    error_message = "v2 profile must move metadata, issuer, ver and client claim together, and require every scope."
  }
}

run "toolbox_change_fixed_version" {
  command = plan
  variables { backend_api_version = "v2" }
  assert {
    condition     = strcontains(local.desired_policy, "name=\"api-version\" exists-action=\"override\"><value>v2</value>") && azapi_resource.this.body.properties.mcpProperties.endpoints.message.uriTemplate == var.backend_mcp_path
    error_message = "Changing the query version must change only the policy, not the API endpoint or origin."
  }
}

run "toolbox_remove_fixed_version" {
  command = plan
  variables { backend_api_version = null }
  assert {
    condition     = !strcontains(local.desired_policy, "<set-query-parameter")
    error_message = "null must omit the query policy completely."
  }
}

run "unsupported_auth_mode" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "automatic"
      required_scopes    = ["user_impersonation"]
    }
  }
  expect_failures = [var.access_policy]
}

run "unsupported_token_version" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      token_version      = "3.0"
      required_scopes    = ["user_impersonation"]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_missing_scopes" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_null_scopes" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = null
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_empty_scopes" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = []
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_blank_scope" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = [" "]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_null_scope" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = [null]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_combined_scope_string" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = ["read write"]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_tab_scope" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = ["read\twrite"]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_empty_scope_string" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = [""]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_roles_conflict" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_roles     = ["FinOps.Read"]
      required_scopes    = ["user_impersonation"]
    }
  }
  expect_failures = [var.access_policy]
}

run "application_scopes_conflict" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      required_roles     = ["FinOps.Read"]
      required_scopes    = ["user_impersonation"]
    }
  }
  expect_failures = [var.access_policy]
}

run "application_missing_roles" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]

    }
  }
  expect_failures = [var.access_policy]
}

run "invalid_backend_version_empty" {
  command = plan
  variables { backend_api_version = "" }
  expect_failures = [var.backend_api_version]
}

run "invalid_backend_version_whitespace" {
  command = plan
  variables { backend_api_version = "v1 " }
  expect_failures = [var.backend_api_version]
}

run "invalid_backend_version_query_injection" {
  command = plan
  variables { backend_api_version = "v1&access_token=x" }
  expect_failures = [var.backend_api_version]
}

run "invalid_backend_version_policy_expression" {
  command = plan
  variables { backend_api_version = "@(context.Request.Url.Query)" }
  expect_failures = [var.backend_api_version]
}

run "delegated_reject_expression" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = ["@(1)"]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_reject_block_expression" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = ["@{return(1);}"]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_reject_named_value" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = ["{{scope}}"]
    }
  }
  expect_failures = [var.access_policy]
}

run "delegated_reject_named_value_end" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      mode               = "delegated_user"
      required_scopes    = ["scope}}"]
    }
  }
  expect_failures = [var.access_policy]
}

run "application_roles_v1_profile" {
  command = plan
  variables {
    access_policy = {
      tenant_id          = "00000000-0000-0000-0000-000000000002"
      audiences          = ["https://ai.azure.com"]
      allowed_client_ids = ["00000000-0000-0000-0000-000000000004"]
      token_version      = "1.0"
      required_roles     = ["FinOps.Read"]
    }
  }
  assert {
    condition     = strcontains(local.desired_policy, "<claim name=\"appid\" match=\"any\">") && strcontains(local.desired_policy, "<claim name=\"roles\" match=\"all\">") && strcontains(local.desired_policy, "<value>FinOps.Read</value>") && !strcontains(local.desired_policy, "name=\"scp\"") && strcontains(local.desired_policy, "<issuer>https://sts.windows.net/00000000-0000-0000-0000-000000000002/</issuer>")
    error_message = "Explicit v1 profile must use appid/issuer v1 even with application-role authorization; it cannot silently switch to delegated scopes."
  }
}
