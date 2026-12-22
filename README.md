# Azure landing zones with Terraform

This repository is a reading guide to my work on Azure infrastructure. The deployment code and environment configurations are private. This repository contains no Terraform modules.

## Try the public code

The separate [Azure platform reference](https://github.com/John6810/azure-platform-reference) uses fictional data. It models hub-and-spoke networking, a private Blob endpoint and DNS ownership. Run the [Terraform tests](https://github.com/John6810/azure-platform-reference/tree/main/tests) without Azure credentials.

## Start with the engineering decisions

1. **[Building the first landing zone](https://jonathan-aerts.dev/blog/azure-landing-zone)** covers network design, naming conventions and module interfaces.
2. **[Deploying a second landing zone](https://jonathan-aerts.dev/blog/second-landing-zone-real-test)** shows which parts of the design we could reuse and where we kept separate configuration.
3. **[Testing a shared module library](https://jonathan-aerts.dev/blog/terraform-module-library-as-a-product)** explains how we test changes across four landing zones and detect provider drift.
4. **[Diagnosing a private endpoint outage](https://jonathan-aerts.dev/blog/terraform-plan-no-changes)** follows a DNS failure that a clean Terraform plan missed.

[Jonathan Aerts](https://jonathan-aerts.dev/en) · [More technical articles](https://jonathan-aerts.dev/blog)
