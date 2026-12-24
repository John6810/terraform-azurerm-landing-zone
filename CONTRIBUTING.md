# Feedback and module checks

This library is published from a maintainer-managed Azure DevOps repository after CI Modules, Drift Lint and IaC Security Scan pass. To report a bug or suggest a change, [open a GitHub issue](https://github.com/John6810/terraform-azurerm-landing-zone/issues). Include the module name, the public commit SHA, the Terraform and provider versions, and a minimal example using fictional values. Maintainers integrate changes upstream and publish the validated result here. Edits to exported files on GitHub can block a subsequent publication.

## Run checks locally

Clone the whole repository so sibling module sources resolve. Work from the target module directory. Start with `terraform fmt -check`, `terraform init -backend=false` and `terraform validate`. Initialization downloads providers and modules.

Before running `terraform test`, inspect the test's providers, aliases and helper scripts. Use the module's documented offline checker where applicable. The [testing guide](docs/agent-knowledge/terraform-tests.md) explains provider mocking, overrides and synthetic fixtures. Scripts shared between module tests are in [scripts](scripts/).

The [module catalogue](MODULES.md) links to the source and examples. Use a public Git commit SHA to reproduce a reported issue.
