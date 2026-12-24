# These applies use only mock_provider; no Azure or real state is involved.
mock_provider "azapi" {
  mock_resource "azapi_resource" {
    defaults = {
      id     = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Features/featureProviders/Microsoft.Network/subscriptionFeatureRegistrations/EnableApplicationGatewayNetworkIsolation"
      output = { properties = { state = "Registering" } }
    }
  }
}

run "registration_response_not_ready" {
  command   = apply
  state_key = "pending-registration"
  variables {
    subscription_id = "00000000-0000-0000-0000-000000000000"
    features = {
      appgw-network-isolation = {
        provider_namespace = "Microsoft.Network"
        feature_name       = "EnableApplicationGatewayNetworkIsolation"
      }
    }
  }
  expect_failures = [azapi_resource.this["appgw-network-isolation"]]
}

# Forget only the synthetic test state so test teardown cannot request Delete.
# This is not part of the production module or a consumer state migration.
run "forget_mock_registration" {
  command   = apply
  state_key = "pending-registration"
  module { source = "./tests/forget" }
}
