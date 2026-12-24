# Azure landing zones with Terraform

<!-- published-module-quickstart -->
## Use a Terraform module

[Browse the module catalogue](./MODULES.md). To try the naming module, save this example as `main.tf` in an empty directory with Terraform 1.12 or later.

```hcl
module "naming" {
  source = "git::https://github.com/John6810/terraform-azurerm-landing-zone.git//modules/Naming?ref=main"

  subscription_acronym = "app"
  environment          = "dev"
  region_code          = "weu"
  workload             = "demo"
}

output "name_segments" {
  value = module.naming.suffix
}
```

Run `terraform init -backend=false` and `terraform validate`. This example can be validated without Azure credentials. For repeatable builds, replace `main` with the full commit SHA from [the public history](https://github.com/John6810/terraform-azurerm-landing-zone/commits/main/).
<!-- end-published-module-quickstart -->

This repository is a reading guide to my work on Azure infrastructure. The deployment code and environment configurations are private.

## Start with the engineering decisions

1. **[Building the first landing zone](https://jonathan-aerts.dev/blog/azure-landing-zone)** covers network design, naming conventions and module interfaces.
2. **[Deploying a second landing zone](https://jonathan-aerts.dev/blog/second-landing-zone-real-test)** shows which parts of the design we could reuse and where we kept separate configuration.
3. **[Testing a shared module library](https://jonathan-aerts.dev/blog/terraform-module-library-as-a-product)** explains how we test changes across four landing zones and detect provider drift.
4. **[Diagnosing a private endpoint outage](https://jonathan-aerts.dev/blog/terraform-plan-no-changes)** follows a DNS failure that a clean Terraform plan missed.

[Jonathan Aerts](https://jonathan-aerts.dev/en) · [More technical articles](https://jonathan-aerts.dev/blog)
