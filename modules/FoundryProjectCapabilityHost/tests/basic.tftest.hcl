# Every infrastructure provider is mocked; apply/teardown never contacts Azure.
mock_provider "azapi" {
  mock_resource "azapi_resource" {
    override_during = plan
    defaults        = { id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example/capabilityHosts/example-agents", location = "", tags = {}, output = {} }
  }
}
variables {
  project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example"
  name       = "example-agents"
}
run "one_basic_host" {
  command = plan
  assert {
    condition     = azapi_resource.this.type == "Microsoft.CognitiveServices/accounts/projects/capabilityHosts@2026-09-01" && azapi_resource.this.parent_id == var.project_id && azapi_resource.this.name == var.name && azapi_resource.this.body == { properties = { capabilityHostKind = "Agents" } } && !azapi_resource.this.schema_validation_enabled && length(azapi_resource.this.response_export_values) == 0
    error_message = "Only the exact project-scoped Basic Agents host may be configured; no data connections, account, networking, identity or role assignments."
  }
  assert {
    condition     = output.id == "${var.project_id}/capabilityHosts/${var.name}"
    error_message = "The output must expose the provider's ID for this host child."
  }
}
run "name_lower_boundary" {
  command = plan
  variables { name = "a123" }
}
run "name_upper_boundary" {
  command = plan
  variables { name = join("", [for i in range(200) : "a"]) }
}
run "name_allowed_characters" {
  command = plan
  variables { name = "A1-b_C" }
}
run "case_insensitive_arm_id" {
  command = plan
  variables { project_id = "/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000001/RESOURCEGROUPS/RG-EXAMPLE/PROVIDERS/MICROSOFT.COGNITIVESERVICES/ACCOUNTS/FOUNDRY-EXAMPLE/PROJECTS/EXAMPLE" }
}

run "reject_name_empty" {
  command = plan
  variables { name = "" }
  expect_failures = [var.name]
}

run "reject_name_three_chars" {
  command = plan
  variables { name = "abc" }
  expect_failures = [var.name]
}

run "reject_name_too_long" {
  command = plan
  variables { name = join("", [for i in range(201) : "a"]) }
  expect_failures = [var.name]
}

run "reject_name_blank" {
  command = plan
  variables { name = "    " }
  expect_failures = [var.name]
}

run "reject_name_space" {
  command = plan
  variables { name = "agent host" }
  expect_failures = [var.name]
}

run "reject_name_leading_hyphen" {
  command = plan
  variables { name = "-agents" }
  expect_failures = [var.name]
}

run "reject_name_leading_underscore" {
  command = plan
  variables { name = "_agents" }
  expect_failures = [var.name]
}

run "reject_name_slash" {
  command = plan
  variables { name = "parent/agents" }
  expect_failures = [var.name]
}

run "reject_name_dot" {
  command = plan
  variables { name = "agents.host" }
  expect_failures = [var.name]
}

run "reject_project_empty" {
  command = plan
  variables { project_id = "" }
  expect_failures = [var.project_id]
}

run "reject_account_not_project" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example" }
  expect_failures = [var.project_id]
}

run "reject_project_child" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example/capabilityHosts/example-agents" }
  expect_failures = [var.project_id]
}

run "reject_project_trailing_slash" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example/" }
  expect_failures = [var.project_id]
}

run "reject_project_bad_subscription" {
  command = plan
  variables { project_id = "/subscriptions/not-a-guid/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example" }
  expect_failures = [var.project_id]
}

run "reject_project_wrong_provider" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.Example/accounts/foundry-example/projects/example" }
  expect_failures = [var.project_id]
}

run "reject_project_query" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example?api-version=2026-09-01" }
  expect_failures = [var.project_id]
}

run "reject_project_fragment" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example#fragment" }
  expect_failures = [var.project_id]
}

run "reject_project_whitespace" {
  command = plan
  variables { project_id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-example/providers/Microsoft.CognitiveServices/accounts/foundry-example/projects/example " }
  expect_failures = [var.project_id]
}

run "unknown_project_id" {
  command = plan
  module { source = "./tests/unknown" }
  assert {
    condition     = output.name == "example-agents"
    error_message = "A parent ID produced by another resource must not prevent planning the host."
  }
}
run "create_mock_host" {
  command   = apply
  state_key = "host"
}
run "unchanged_mock_host" {
  command   = plan
  state_key = "host"
}
run "forget_mock_host" {
  command   = apply
  state_key = "host"
  module { source = "./tests/forget" }
}
