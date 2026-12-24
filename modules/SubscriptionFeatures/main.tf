resource "azapi_resource" "this" {
  for_each = var.features

  type      = "Microsoft.Features/featureProviders/subscriptionFeatureRegistrations@2021-07-01"
  parent_id = "/subscriptions/${var.subscription_id}/providers/Microsoft.Features/featureProviders/${each.value.provider_namespace}"
  name      = each.value.feature_name
  body = {
    properties = {
      state = "Registered"
    }
  }
  schema_validation_enabled = true
  response_export_values    = ["properties.state"]

  # These bound ARM requests/LROs, not the feature's business-state transition.
  # AzAPI 2.13.0 cannot poll a successful HTTP response until properties.state
  # becomes Registered. Its final GET must pass the postcondition instead.
  timeouts {
    create = "30m"
    update = "30m"
    read   = "5m"
  }

  lifecycle {
    prevent_destroy = true
    # Evaluate the observed output, never the desired body. During adoption
    # AzAPI marks output unknown for the pending update, deferring this check.
    postcondition {
      condition     = try(self.output.properties.state == "Registered", false)
      error_message = "Feature registration is not confirmed Registered by Azure. Keep its state and block dependent units. Registering/Pending may need time or approval; inspect the feature, then rerun a fresh plan after Azure reports Registered. Do not unregister, destroy, taint or reimport to retry."
    }
  }
}
