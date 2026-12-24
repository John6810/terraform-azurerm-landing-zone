# Built-in terraform_data computes the synthetic parent ID; AzAPI is mocked.
terraform {
  required_providers { azapi = { source = "Azure/azapi", version = "~> 2.14" } }
}
variable "project_id" { type = string }
variable "name" { type = string }
resource "terraform_data" "project" { input = var.project_id }
module "host" {
  source     = "../.."
  project_id = terraform_data.project.output
  name       = var.name
}
output "name" { value = var.name }
