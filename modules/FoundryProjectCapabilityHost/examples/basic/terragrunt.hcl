# Consumer-owned providers, backend and project. All example names are fictional.
terraform {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/FoundryProjectCapabilityHost?ref=${get_env("MODULES_REF")}"
}

dependency "project" {
  config_path = "../Foundry-Project" # existing unit exporting this project ID
}

inputs = {
  project_id = dependency.project.outputs.id
  name       = "example-agents"
}

# Before the first plan/apply, GET the project's capabilityHosts collection.
# Do not call this module for a host intentionally left under Microsoft ownership.
