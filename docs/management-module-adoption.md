# Management module adoption

This guide describes reusable composition and migration checks. Deployment
inventories, tenant and subscription IDs, addresses, backend configuration and
operational validation reports belong in the consuming environment repository.
Examples and test fixtures in this library are synthetic.

## Choose the resource owner

| Concern | Module contract |
| --- | --- |
| Prometheus workspace and Private Endpoint DNS | [AzureMonitorWorkspace](../modules/AzureMonitorWorkspace/README.md) |
| Monitor private scope and DCE access | [Ampls](../modules/Ampls/README.md) |
| Flow logs and Traffic Analytics | [FlowLogs](../modules/FlowLogs/README.md) |
| Query alerts and their identities | [LogAnalyticsAlerts](../modules/LogAnalyticsAlerts/README.md) |
| Grafana service and managed private endpoints | [Grafana](../modules/Grafana/README.md) |
| Dashboard and folder ownership | [GrafanaDashboards](../modules/GrafanaDashboards/README.md) |
| Private endpoint connection approval | [PrivateEndpointApprovals](../modules/PrivateEndpointApprovals/README.md) |
| Cost ingestion and event delivery | [FinOpsHub](../modules/FinOpsHub/README.md) |
| Storage composition and networking | [StorageAccountStack](../modules/StorageAccountStack/README.md) |

Read the selected module's inputs, defaults and provider requirements at the
revision being adopted. Callers configure providers, authentication and backends.
Keep stable map keys, existing Azure resource names and explicit ownership of
identities, DNS zone groups and role assignments. A policy, generated resource
and module must not manage the same child resource concurrently.

## Prepare an adoption change

1. Record the current owner and Terraform address of each affected resource in
   the consumer repository. Select the module revision and review the caller's
   provider lockfile against its constraints.
2. Preserve existing input values and optional-feature defaults. Enable only
   the feature being adopted; the library does not discover and adopt resources
   merely because they already exist.
3. Prepare address mappings and remove superseded generated resource definitions
   in the same consumer change. Use the [state migration reference](agent-knowledge/state-migrations.md)
   to distinguish moves within one state from transfers between states.
4. Run the module's offline checks and the consumer's validation workflow. Review
   an authorized plan for deletions, replacements, name changes, DNS ownership,
   identity access and unexpected network changes before accepting adoption.
5. Retain the plan evidence and any operational checks with the consumer change.
   Mocked tests verify contracts; they do not prove a deployed environment is
   unchanged or that a managed private endpoint is reachable.

Use the [composition contracts](agent-knowledge/composition-contracts.md) and
[Terraform test guidance](agent-knowledge/terraform-tests.md) for repository-wide
rules. Module-specific instructions remain in the linked READMEs and tests.
