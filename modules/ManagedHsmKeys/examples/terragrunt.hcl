# Fictional example. Supply a published full SHA and the existing provider/backend
# configuration from the consumer; this example does not create or activate a HSM.
terraform {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/ManagedHsmKeys?ref=<FULL_COMMIT_SHA>"
}

dependency "hsm" {
  config_path = "../HSM"
}

inputs = {
  managed_hsm_id = dependency.hsm.outputs.hsm_id
  keys = {
    for environment in ["prod", "nprd"] : environment => {
      name            = "cmk-example-${environment}"
      key_size        = 3072
      key_opts        = ["unwrapKey", "wrapKey"]
      expiration_date = "2028-12-16T23:59:59Z"
    }
  }
}
