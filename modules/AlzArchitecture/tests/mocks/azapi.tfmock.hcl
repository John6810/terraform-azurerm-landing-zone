# AVM telemetry uses the subscription resource ID as its deployment parent.
mock_data "azapi_client_config" {
  defaults = {
    subscription_id          = "00000000-0000-0000-0000-000000000001"
    subscription_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000001"
  }
}
