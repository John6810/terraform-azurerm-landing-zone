# Native OTLP ingestion with private Azure Monitor resources

Creates explicitly named Log Analytics, Application Insights and managed identity
resources with a DCE/DCR using the documented 2024-03-11 APIs (AzAPI 2.13).
The collector exports OTLP/HTTP with Microsoft Entra authentication; its dedicated
identity has only Monitoring Metrics Publisher on its DCR. No SQL or broker grants.

This module revision requires AzureRM 5.x. Consumers using AzureRM 4.x can keep
their current module revision until their root supports 5.x. When upgrading,
update the module reference and provider lockfile together. In the refreshed
plan, verify that public ingestion and queries stay disabled and that the
federated credential retains the same managed identity without replacement.

Inputs select an existing resource group, AKS issuer and Azure Monitor workspace.
The module creates a separate capped logs/traces workspace (30-day retention),
Application Insights, DCE, DCR, identity, federated credential and one role grant.
No AKS node, disk, Load Balancer, AMW, private endpoint or AKS monitoring add-on.

Names come directly from the validated house suffix. This avoids pulling an
unused transitive Naming registry module through the older wrappers. The initial
wrapper composition raised new CKV_TF_1 findings in CI even with explicit names;
the implementation was simplified instead of weakening the accepted security baseline.

Before use, the existing central AMPLS owner must attach the three returned IDs:
workspace, Application Insights and DCE. Keep the existing shared AMPLS access
modes and private endpoint. Verify private DNS from the collector namespace before
sending telemetry. This module deliberately cannot turn on public ingress.

The default 0.1 GB/day cap applies only to the new logs/traces workspace. It is a
safety limit, can be exceeded during ingestion lag and stops telemetry when hit;
it does not cap AMW metrics or total Azure spending. Use collector sampling,
cardinality controls and ingestion monitoring as the primary cost controls.
Do not apply a workload-specific cap to the existing shared AKS logging workspace.

Native OTLP via an OpenTelemetry Collector is generally available according to
Microsoft's current overview. AKS/AMA integrated paths remain preview and are not
enabled here. Collector components have community support; Azure services have
Azure support. The old Azure Monitor exporter with local authentication is not used.

Validation: `terraform init -backend=false`, `terraform validate`, `terraform test`.
An Azure plan and a private end-to-end ingestion test are still necessary before
production use. A Terraform plan alone does not validate OTLP ingestion or DNS.

Rollback: stop the collector and revoke its DCR grant first. Preserve the LAW and
Application Insights until retention/export requirements are met. Do not destroy
logs or remove shared AMPLS resources as a routine rollback.

- [Microsoft: native OTLP ingestion](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/opentelemetry-protocol-ingestion)
- [Availability and support](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/opentelemetry-options)
- [Private Link design](https://learn.microsoft.com/en-us/azure/azure-monitor/fundamentals/private-link-security)
- [Daily-cap limitations](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/daily-cap)
