# Scheduled analytics rules

`SecuritySentinel.scheduled_alert_rules` is an optional, non-nullable map with
default `{}`. Empty or explicit null creates no scheduled rules. Existing LAW,
Sentinel onboarding, connector addresses, defaults and historical outputs are
unchanged. This interface does not install Content Hub solutions or manage
`BuiltInFusion`; pre-existing solutions and Fusion stay outside these resources.

Each key produces
`azurerm_sentinel_alert_rule_scheduled.this["<key>"]`. The key owns the Terraform
address; `name` is the stable Azure identifier chosen by the caller. Neither is
generated from a timestamp, random value, query, description or enabled status.
The workspace ID is read from
`azurerm_sentinel_log_analytics_workspace_onboarding.sentinel.workspace_id`,
which orders scheduled rules after onboarding.

The caller supplies the KQL, rule selection and activation decision. For the
first Platform Security batch, keep `enabled = false` until Entra log completeness
has been validated. Activation is then an explicit Terraform input change.
This disabled default introduces no new role or licensing prerequisite. No
playbook, Logic App, notification, remediation, local provider or REST activation
script is added by this interface.

## Input fields

Each map value is an object with the following fields. Required strings must be
non-null and nonblank; Azure names must be unique within the map.

| Field | Type | Default | Meaning |
|-------|------|---------|---------|
| `name` | `string` | Required | Stable Azure rule name/ID, independent of the map key. Changing it replaces the rule. |
| `display_name` | `string` | Required | Human-readable rule name. |
| `description` | `string` | `null` | Optional description passed unchanged. |
| `severity` | `string` | Required | `High`, `Medium`, `Low`, `Informational`. |
| `query` | `string` | Required | Caller-owned KQL, passed unchanged. |
| `enabled` | `bool` | `false` | Explicit activation; overrides AzureRM's native `true` default. |
| `query_frequency` | `string` | `"PT15M"` | Query interval in provider-supported ISO 8601 duration format. |
| `query_period` | `string` | `"PT2H"` | Query lookback; must be at least `query_frequency`. |
| `trigger_operator` | `string` | `"GreaterThan"` | `Equal`, `GreaterThan`, `LessThan`, `NotEqual`. |
| `trigger_threshold` | `number` | `0` | Non-negative integer result-count threshold. |
| `tactics` | `list(string)` | `[]` | Provider-supported ATT&CK tactics. |
| `techniques` | `list(string)` | `[]` | ATT&CK technique references. |
| `alert_rule_template_guid` | `string` | `null` | Optional template UUID. Changing it forces replacement in AzureRM 4.80.0. |
| `alert_rule_template_version` | `string` | `null` | Optional version, permitted only with the template GUID. |
| `custom_details` | `map(string)` | `{}` | Alert detail key to KQL result column, for example `AuditEventId = "AuditEventId"`. |
| `entity_mappings` | `list(object(...))` | `[]` | At most ten mappings, as described below. |
| `event_grouping` | `object(...)` | `null` | Optional event aggregation block; omitted if null. |
| `incident` | `object(...)` | `null` | Optional incident block; omitted if null. A supplied object requires `grouping`. |

For optional attributes with non-null defaults, explicit null uses that default.
In particular, `enabled = null` remains disabled. Optional null objects are not
converted into empty blocks. Omitting `incident` leaves the native provider/API
behavior in control; it is not an instruction to disable incident creation.

`suppression_enabled` is always **false** and is not exposed as an input: generating
an alert must not stop subsequent queries. Incident grouping groups alerts; it
does not deduplicate the query results across evaluations. Platform owns KQL
deduplication and must keep `AuditEventId` in the results when using that custom
detail for grouping.

AzureRM 4.80.0 validates query frequency and period durations between `PT5M` and
`P14D`, and requires `query_period >= query_frequency` when creating/updating a
rule. The module passes duration strings through and adds no separate ISO 8601
parser or regex. Fixtures exercise the caller's `PT15M` / `PT2H` contract and an
`PT1H` / `P1D` alternative. These mock plans do not execute the provider's Azure
create/update checks or validate KQL against real tables.

### Entity mappings

Each `entity_mappings` entry contains `entity_type` and a required
`field_mappings` list of **one to three** objects with nonblank `identifier` and
`column_name`. These are emitted as provider `entity_mapping` / `field_mapping`
blocks, preserving the identifiers and column names.

Supported entity types match AzureRM 4.80.0: `Account`, `AzureResource`,
`CloudApplication`, `DNS`, `File`, `FileHash`, `Host`, `IP`, `Mailbox`,
`MailCluster`, `MailMessage`, `Malware`, `Process`, `RegistryKey`, `RegistryValue`,
`SecurityGroup`, `SubmissionMail`, `URL`. The caller must select identifiers
appropriate to the chosen entity and project the matching KQL columns.

### Event and incident grouping

`event_grouping` contains required `aggregation_method`: `AlertPerResult` or
`SingleAlert`.

`incident` requires `create_incident_enabled` (bool) and a `grouping` object.
AzureRM 4.80.0 requires the nested grouping block whenever an incident block is
supplied. An empty grouping object uses these module defaults:

| Grouping field | Type | Default | Contract |
|----------------|------|---------|----------|
| `enabled` | `bool` | `true` | Enable incident grouping. |
| `lookback_duration` | `string` | `"PT2H"` | Provider-supported ISO 8601 lookback duration. |
| `reopen_closed_incidents` | `bool` | `false` | Forward the caller's reopening choice. |
| `entity_matching_method` | `string` | `"AllEntities"` | `AnyAlert`, `AllEntities`, `Selected`. |
| `by_entities` | `list(string)` | `[]` | Entity types from the supported list above. |
| `by_alert_details` | `list(string)` | `[]` | `DisplayName` and/or `Severity`. |
| `by_custom_details` | `list(string)` | `[]` | Keys that exist in this rule's `custom_details`. |

Nonempty `by_*` selectors require `Selected`. `Selected` requires at least one
selector; missing custom detail keys fail module validation before any Azure
operation.

## Disabled consumer example

The examples below use Terraform module-call syntax; keep the KQL file in the
consumer. In Terragrunt `inputs`, replace the query file expression with
`file("${get_terragrunt_dir()}/queries/audit-changes.kql")` (Terraform's
`path.module` is not a Terragrunt variable). The UUID below is an example of a
fixed caller identifier, not a generated module default.

```hcl
scheduled_alert_rules = {
  audit_changes = {
    name         = "10000000-0000-4000-8000-000000000001"
    display_name = "Audit changes"
    severity     = "Medium"
    query        = file("${path.module}/queries/audit-changes.kql")
    enabled      = false
  }
}
```

No template association is required. A locally adapted rule can describe its
source in `description` without claiming to be an exact Microsoft template copy.
Supply `alert_rule_template_guid` / `alert_rule_template_version` only when that
association is intended and its actual template metadata has been verified.

## Group incidents by AuditEventId

For the same rule, a consumer can supply this complete configuration. Its KQL
must return `AuditEventId` and `AadUserId`; the module does not add those columns.

```hcl
scheduled_alert_rules = {
  audit_changes = {
    name            = "10000000-0000-4000-8000-000000000001"
    display_name    = "Audit changes"
    description     = "Consumer-owned detection, awaiting log completeness validation."
    severity        = "Medium"
    query           = file("${path.module}/queries/audit-changes.kql")
    enabled         = false
    query_frequency = "PT15M"
    query_period    = "PT2H"
    custom_details  = { AuditEventId = "AuditEventId" }

    entity_mappings = [{
      entity_type = "Account"
      field_mappings = [{
        identifier  = "AadUserId"
        column_name = "AadUserId"
      }]
    }]
    event_grouping = { aggregation_method = "AlertPerResult" }
    incident = {
      create_incident_enabled = true
      grouping = {
        entity_matching_method = "Selected"
        lookback_duration      = "PT2H"
        by_custom_details      = ["AuditEventId"]
      }
    }
  }
}
```

No downstream `generate` resource block or REST activation script is needed:
the scheduled rule resources remain in this module. The output
`scheduled_alert_rule_ids` returns `{ audit_changes = <Azure rule ID> }`.

## Identity, changes and verification

Changing only `enabled`, KQL or `description` does not change the Terraform key,
Azure name or workspace binding. AzureRM 4.80.0 updates those fields in place.
Its replacement fields are `name`, `log_analytics_workspace_id` and
`alert_rule_template_guid`. Changing a map key changes the Terraform address;
coordinate any intentional key migration rather than creating a second owner of
the same Azure rule. There are no `ignore_changes`, replacement triggers,
automatic imports or changes to existing rule addresses in this addition.

The plan-only tests verify configured identities and field transmission; they
do not run an Azure update or prove a no-replacement plan against existing state.
The provider's replacement behavior is checked against its pinned source.
Platform must review the real plans from `30-soc/Sentinel` before deploying or
enabling the first batch. Existing Content Hub solutions and `BuiltInFusion`
must not be re-created or adopted as scheduled rules.

References:

- [AzureRM 4.80.0 scheduled rule contract](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.80.0/website/docs/r/sentinel_alert_rule_scheduled.html.markdown)
- [AzureRM 4.80.0 schema and update implementation](https://github.com/hashicorp/terraform-provider-azurerm/blob/v4.80.0/internal/services/sentinel/sentinel_alert_rule_scheduled_resource.go)
- [Microsoft Sentinel scheduled rule configuration](https://learn.microsoft.com/azure/sentinel/scheduled-rules-overview)
- [Entity mapping](https://learn.microsoft.com/azure/sentinel/map-data-fields-to-entities)
