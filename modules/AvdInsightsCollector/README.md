# AvdInsightsCollector

Purpose-built **Data Collection Rule** for **Azure Virtual Desktop Insights** + its associations to the session hosts. Ships the performance counters and Windows event logs the AVD Insights workbook reads to a Log Analytics Workspace via AMA.

It also creates the **Data Collection Endpoint** the agent needs to *fetch* that configuration when the workspace sits behind an AMPLS — see [Private Link](#private-link-the-dce).

Sibling of [`ContainerInsightsCollector`](../ContainerInsightsCollector/) (same family: a purpose-built DCR that takes a LAW as input and creates DCR + associations).

> The **workspace is an input** — compose [`../LogAnalyticsWorkspace`](../LogAnalyticsWorkspace/) and pass its `id`. This module never creates a LAW.

## What it collects

| | Stream → table | Content |
|---|---|---|
| Performance counters | `Microsoft-Perf` → **Perf** | The 20 AVD Insights counters, at Microsoft's frequencies |
| Windows event logs | `Microsoft-Event` → **Event** | The 6 AVD Insights logs |

**Why `Microsoft-Perf` / `Microsoft-Event` and not `Microsoft-InsightsMetrics`**: the AVD Insights workbook reads the **Perf** and **Event** tables. `Microsoft-InsightsMetrics` feeds *VM* Insights, isn't read by AVD Insights — and the provider forces `sampling_frequency_in_seconds = 60` for it, which would break the 30s counters.

### Performance counters (`performance_counters`)

Two blocks because Microsoft's sampling frequencies differ ([insights-costs](https://learn.microsoft.com/azure/virtual-desktop/insights-costs)):

- **30s — 15 counters**: `LogicalDisk(C:)` queue lengths, `Memory` (available/page faults/pages/committed), `PhysicalDisk` (queue + sec/Read|Transfer|Write), `Processor Information(_Total)\% Processor Time`, `User Input Delay per Process|Session\Max Input Delay`, `RemoteFX Network\Current TCP RTT|UDP Bandwidth`.
- **60s — 5 counters**: `LogicalDisk(C:)\% Free Space`, `LogicalDisk(C:)\Avg. Disk sec/Transfer`, `Terminal Services\Active|Inactive|Total Sessions`.

> ⚠️ **`Memory` and `Terminal Services` take NO `(*)`.** They are single-instance
> Windows objects: `\Memory(*)\Available MBytes` is an **invalid path** and collects
> **nothing, silently**. Verified on a session host:
>
> ```
> Get-Counter '\Memory(*)\Available MBytes' -> "counter path could not be interpreted"
> Get-Counter '\Memory\Available MBytes'    -> 28534
> ```
>
> Microsoft's counter list writes them with `(*)` — that page is descriptive, not
> literal DCR syntax (it also writes `Logical Disk` while the object is `LogicalDisk`).
> **Do not "fix" this back to match the docs**: these 7 counters collected nothing
> until 2026-09-03. A test guards it.
>
> Multi-instance objects (`PhysicalDisk`, `User Input Delay`, `RemoteFX Network`) DO
> require `(*)`. `RemoteFX Network` only yields data while a session is connected —
> empty on an idle host is expected.

### Windows event logs (`windows_event_logs`)

The 6 logs: `Application`, `System`, `Microsoft-Windows-TerminalServices-RemoteConnectionManager/Admin`, `Microsoft-Windows-TerminalServices-LocalSessionManager/Operational`, `Microsoft-FSLogix-Apps/Operational`, `Microsoft-FSLogix-Apps/Admin`.

> ⚠️ **Levels are a deliberate cost trade-off, not Microsoft doctrine.** MS documents the log *names* but not the workbook's exact levels. Defaults here:
> - **Application / System** → Critical+Error+Warning only (`Level=1 or 2 or 3`) — high volume, Information carries no diagnostic value for AVD.
> - **FSLogix ×2 / TerminalServices ×2** → + Information (`Level=1 or 2 or 3 or 4 or 0`) — low volume, and exactly where profile/session failures are diagnosed.
>
> Override `windows_event_logs` to change this. Windows levels: `0`=LogAlways, `1`=Critical, `2`=Error, `3`=Warning, `4`=Information.

## Private Link: the DCE

Behind an **AMPLS in `PrivateOnly`**, the Azure Monitor Agent cannot reach the default regional configuration endpoint. `GetConfig` loops forever on:

```
403 InvalidAccess — "Configuration access over Private Link requires using a data collection endpoint"
```

The agent then never learns *which* DCRs apply and ships nothing — while the extension still reports `Succeeded` and the `MonAgent*` processes stay alive. **A silent outage**: no `Heartbeat`, no `Perf`, no `Event`.

So this module creates a DCE (`public_network_access_enabled = false`, `kind` omitted — it qualifies OS-bound collection, not config access) and **one association per session host, named `configurationAccessEndpoint`**.

> **Why per-machine, and not `dataCollectionEndpointId` on the DCR?**
> Chicken and egg: the agent must reach the DCE **before** it knows any DCR. An endpoint referenced *inside* a rule can never be discovered by an agent that cannot read rules yet. Hence the association on the VM.
> — [MS docs: enable private link for monitoring VMs](https://learn.microsoft.com/azure/azure-monitor/fundamentals/private-link-vm-kubernetes)

> A DCE is a **network endpoint, not a destination**. Data still lands where `destinations.log_analytics` points, so adding one cannot reroute telemetry to another workspace.

### Two prerequisites outside this module

1. **Scope the DCE into the AMPLS** — `azurerm_monitor_private_link_scoped_service`, on the management subscription. Consume the `dce_id` output. **Without this the 403 persists**, module applied or not.
2. **Keep the subscription in `notScopes`** of any fleet-wide DCE association policy. A VM carries exactly **one** DCE association — a second one silently *replaces* the first, so policy and Terraform would fight on every compliance scan.

## Naming

| Resource | Pattern | Example | Override |
|---|---|---|---|
| DCR | `dcr-{acr}-{env}-{region}-{workload}-avdinsights` | `dcr-avd-prod-gwc-01-avdinsights` | `name` |
| DCE | `dce-{acr}-{env}-{region}-{workload}` | `dce-avd-prod-gwc-01` | `data_collection_endpoint_name` |

Both via the [`Naming`](../Naming/) submodule. The DCR shape mirrors AlzManagement's `dcr-mgm-prod-gwc-01-vminsights`. The DCE deliberately carries **no** `-avdinsights` component: the endpoint is regional and data-set agnostic — one DCE serves every rule in the region — unlike the rule it serves.

## Two-stage apply (session hosts)

`session_host_ids` defaults to **`[]`** on purpose: the DCR must be creatable **before** the session hosts exist (the host pool build consumes the workspace/DCR). Passing not-yet-known host ids would force a `for_each` over unknown keys.

1. **Apply #1** — DCR + DCE created, no associations.
2. **Apply #2** — once the hosts are up, pass their ids → **two** associations per host: one to the DCR (what to collect) and one to the DCE (how to fetch the config).

## Usage

```hcl
module "avd_law" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/LogAnalyticsWorkspace?ref=v0.3.0"

  subscription_acronym = "avd"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "01"
  location             = "germanywestcentral"
  resource_group_name  = azurerm_resource_group.avd.name
}

module "avd_insights" {
  source = "git::https://git.contoso.example/infra/terraform-azure-modules.git//modules/AvdInsightsCollector?ref=v0.3.0"

  subscription_acronym = "avd"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "01"

  location            = "germanywestcentral"
  resource_group_name = azurerm_resource_group.avd.name

  log_analytics_workspace_id = module.avd_law.id

  # Apply #2 — once the hosts exist
  session_host_ids = [for vm in azurerm_windows_virtual_machine.host : vm.id]

  tags = { Environment = "Production" }
}
```

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `name` | `string` | `null` | DCR name override. Null = derived. |
| `data_collection_endpoint_name` | `string` | `null` | DCE name override. Null = derived. |
| `subscription_acronym` / `environment` / `region_code` | `string` | `null` | Naming components (required unless `name` set). |
| `workload` | `string` | `"01"` | Workload segment (the `-avdinsights` component is appended after it). |
| `location` | `string` | — (required) | Azure region (must match the session hosts). |
| `resource_group_name` | `string` | — (required) | RG hosting the DCR. |
| `log_analytics_workspace_id` | `string` | — (required) | LAW resource ID (from `../LogAnalyticsWorkspace`). |
| `session_host_ids` | `list(string)` | `[]` | Session host VM ids to associate — see *Two-stage apply*. |
| `performance_counters` | `list(object)` | MS 20-counter set | Perf counters (`name`, `sampling_frequency_in_seconds`, `counter_specifiers`). |
| `windows_event_logs` | `list(object)` | MS 6-log set | Event logs (`name`, `x_path_queries`). |
| `lock` | `object({ kind, name })` | `null` | Optional CanNotDelete/ReadOnly lock. |
| `tags` | `map(string)` | `{}` | Tags (a `CreatedOn` tag is added). |

## Outputs

| Name | Description |
|------|-------------|
| `id` | DCR resource ID. |
| `name` | DCR name. |
| `association_ids` | Map of session host id → DCR association id (empty until `session_host_ids` is populated). |
| `dce_id` | **DCE resource ID — required by the platform to scope the DCE into the AMPLS.** |
| `dce_name` | DCE name. |
| `dce_configuration_access_endpoint` | Config access URL the agent calls to retrieve its DCRs. |
| `configuration_access_association_ids` | Map of session host id → `configurationAccessEndpoint` association id. |
| `lock_ids` | Map of lock IDs (empty when `lock` is null). |

## Notes

- **No hardcoded `prevent_destroy`** — a hardcoded guard has blocked a legitimate prod destroy before (cf. `Ampls`). Use `var.lock` when you want a delete guard.
- The **AMA extension** on the session hosts is out of scope (deploy it via policy/DINE or the VM extension) — this module only defines *what* to collect, *where* to ship it, and *how the agent fetches that configuration*.
- The AMA also needs a **usable identity**. A DINE parameterised with a placeholder user-assigned identity produces the same silent outage as a missing DCE: agent running, zero telemetry. Both must be right.

## Testing

`tests/basic.tftest.hcl` — plan-time, `mock_provider "azurerm"`: naming, `kind = Windows`, Perf/Event streams, the 15+5 counter split, the 6 event logs, associations per host, name overrides (DCR **and** DCE), lock, counter override, and validators (LAW id, empty counters/logs, sampling frequency bounds).

DCE coverage: derived name carries no `-avdinsights`, `public_network_access_enabled = false`, one `configurationAccessEndpoint` association per host, and each one carries `data_collection_endpoint_id` only — never `data_collection_rule_id`.

Run: `terraform init -backend=false && terraform test`.
