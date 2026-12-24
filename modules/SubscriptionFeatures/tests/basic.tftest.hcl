mock_provider "azapi" {
  mock_resource "azapi_resource" {
    override_during = plan
    defaults        = { output = { properties = { state = "Registered" } } }
  }
}
variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
}
run "empty_by_default" {
  command = plan
  assert {
    condition     = length(azapi_resource.this) == 0 && length(output.feature_ids) == 0 && length(output.feature_states) == 0 && output.all_registered
    error_message = "No registration or provider must be managed by default."
  }
}

run "explicit_null_is_empty" {
  command = plan
  variables { features = null }
  assert {
    condition     = length(azapi_resource.this) == 0 && output.all_registered
    error_message = "Explicit null uses the empty default."
  }
}

run "one_registered_feature" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  assert {
    condition     = length(azapi_resource.this) == 1 && azapi_resource.this["appgw-network-isolation"].name == "EnableApplicationGatewayNetworkIsolation" && azapi_resource.this["appgw-network-isolation"].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Features/featureProviders/Microsoft.Network" && azapi_resource.this["appgw-network-isolation"].type == "Microsoft.Features/featureProviders/subscriptionFeatureRegistrations@2021-07-01" && azapi_resource.this["appgw-network-isolation"].body == { properties = { state = "Registered" } } && azapi_resource.this["appgw-network-isolation"].schema_validation_enabled
    error_message = "Only the exact feature registration and its desired state may be managed."
  }
  assert {
    condition     = output.all_registered && output.feature_states["appgw-network-isolation"] == "Registered" && output.feature_ids["appgw-network-isolation"] == azapi_resource.this["appgw-network-isolation"].id
    error_message = "Outputs must come from provider results and retain map keys."
  }
}

run "two_explicit_features" {
  command = plan
  variables {
    features = {
      first  = { provider_namespace = "Microsoft.Example", feature_name = "FeatureA" }
      second = { provider_namespace = "Microsoft.Example", feature_name = "FeatureB" }
    }
  }
  assert {
    condition     = length(azapi_resource.this) == 2 && output.all_registered && toset(keys(output.feature_states)) == toset(["first", "second"])
    error_message = "Only explicitly named features may appear."
  }
}

run "reject_ready_notregistered" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = "NotRegistered" } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_ready_registering" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = "Registering" } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_ready_pending" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = "Pending" } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_ready_notspecified" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = "NotSpecified" } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_ready_unregistering" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = "Unregistering" } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_ready_unregistered" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = "Unregistered" } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_missing_observed_state" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = {} } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_null_observed_state" {
  command = plan
  variables { features = { appgw-network-isolation = { provider_namespace = "Microsoft.Network", feature_name = "EnableApplicationGatewayNetworkIsolation" } } }
  override_resource {
    target          = azapi_resource.this["appgw-network-isolation"]
    override_during = plan
    values          = { output = { properties = { state = null } } }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

run "reject_uuid" {
  command = plan
  variables { subscription_id = "not-a-subscription" }
  expect_failures = [var.subscription_id]
}

run "reject_uuid_path" {
  command = plan
  variables { subscription_id = "/subscriptions/00000000-0000-0000-0000-000000000000" }
  expect_failures = [var.subscription_id]
}

run "reject_namespace" {
  command = plan
  variables { features = { target = { provider_namespace = "Microsoft/Network", feature_name = "Feature" } } }
  expect_failures = [var.features]
}

run "reject_namespace_empty" {
  command = plan
  variables { features = { target = { provider_namespace = "", feature_name = "Feature" } } }
  expect_failures = [var.features]
}

run "reject_name" {
  command = plan
  variables { features = { target = { provider_namespace = "Microsoft.Network", feature_name = "parent/feature" } } }
  expect_failures = [var.features]
}

run "reject_name_empty" {
  command = plan
  variables { features = { target = { provider_namespace = "Microsoft.Network", feature_name = "" } } }
  expect_failures = [var.features]
}

run "reject_null_name" {
  command = plan
  variables { features = { target = { provider_namespace = "Microsoft.Network", feature_name = null } } }
  expect_failures = [var.features]
}

run "reject_null_entry" {
  command = plan
  variables { features = { target = null } }
  expect_failures = [var.features]
}

run "reject_duplicate_target" {
  command = plan
  variables {
    features = {
      first  = { provider_namespace = "Microsoft.Example", feature_name = "Feature" }
      second = { provider_namespace = "microsoft.example", feature_name = "feature" }
    }
  }
  expect_failures = [var.features]
}

run "reject_empty_key" {
  command = plan
  variables { features = { "" = { provider_namespace = "Microsoft.Example", feature_name = "Feature" } } }
  expect_failures = [var.features]
}
