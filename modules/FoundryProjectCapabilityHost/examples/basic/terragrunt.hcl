# Consumer-owned providers, backend and project. All example names are fictional.
terraform {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/FoundryProjectCapabilityHost?ref=${get_env("MODULES_REF", "main")}"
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
