# Test-only cleanup of an in-memory/mock resource. Never use for adoption.
terraform {
  required_providers { azapi = { source = "Azure/azapi", version = "~> 2.14" } }
}
removed {
  from = azapi_resource.this
  lifecycle { destroy = false }
}
