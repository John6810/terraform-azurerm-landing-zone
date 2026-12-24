locals {
  foundation = jsondecode(file("${path.module}/../fixtures/foundation.json"))
  gateway    = jsondecode(file("${path.module}/../../../ApplicationGatewayManaged/tests/fixtures/gateway.json")).configuration
}

# Terraform-only fixture: its output is unknown until apply, which is never run.
resource "terraform_data" "inputs" {
  input = {
    subnet_id = local.foundation.vault.subnet_id
    zone_ids  = local.foundation.vault.private_dns_zone_ids
    pip_name  = "pip-example-waf"
  }
}

module "stack" {
  #checkov:skip=CKV_TF_1: Mock-only wrapper of unchanged registry dependencies; no Naming module or version is added.
  #checkov:skip=CKV2_AZURE_32: This test deliberately defers network inputs; the offline contract gate asserts the existing vault PE/subresource and exact foundation resource set.
  source = "../.."

  subscription_acronym = local.foundation.subscription_acronym
  environment          = local.foundation.environment
  region_code          = local.foundation.region_code
  workload             = local.foundation.workload
  location             = local.foundation.location
  resource_group_name  = local.foundation.resource_group_name
  tenant_id            = local.foundation.tenant_id
  tags                 = local.foundation.tags
  identity             = local.foundation.identity
  diagnostics          = local.foundation.diagnostics
  vault = merge(local.foundation.vault, {
    subnet_id            = terraform_data.inputs.output.subnet_id
    private_dns_zone_ids = terraform_data.inputs.output.zone_ids
  })
  public_ip = {
    name               = terraform_data.inputs.output.pip_name
    availability_zones = ["1", "2", "3"]
  }
  gateway = local.gateway
}
