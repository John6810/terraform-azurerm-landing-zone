# REVIEW — Index

On-demand module reviews (`$review-module <Name>` in Codex; see [agent workflows](../docs/agent-workflows.md)). Findings filed by domain
(A1 compute, A2 network L2/L3, A3 edge/DNS, A4 data/storage/crypto,
A5 ALZ/gov/monitoring/security/finops).

| Module | Domain | Date | Verdict | Findings |
|--------|--------|------|---------|----------|
| GrafanaDashboards | A5 | 2026-12-17 | Provider v5 validated offline, upgrade documented | GD-V5-001 (MEDIUM) resolved. 12 mocked scenarios agree on both majors ([A5](A5-alz-gov-monitoring.md#grafanadashboards-provider-v5-pr-641---2026-12-17)) |
| ManagedHsmKeys | A4 | 2026-12-16 | Source contract reviewed; consumer adoption pending | HSMKEY-F1/F2 documentation clarified; 30 mocked tests, schema and destruction guard ([A4](A4-data-storage-crypto.md#managedhsmkeys---2026-12-16)) |
| ApiManagement | A3 | 2026-12-08 | COMPLIANT within reviewed source/contract scope | APIM-F1 IMPORTANT + APIM-F2 MINOR resolved ([A3](A3-edge-dns.md#apimanagement--2026-12-08)) |
| ApiManagementMcpPassthrough | A3 | 2026-12-09 | Toolbox source contract reviewed; runtime acceptance pending | F1-F6 retained; F7 literal scopes corrected; FinOps no-op upgrade and delegated profiles ([A3](A3-edge-dns.md#foundry-toolbox-delegated-publication---2026-12-09)) |
| ApiManagementRestMcp | A3 | 2026-12-10 | REST ARM readback corrected; consumer plan/runtime acceptance pending | F1/F2 retained; F3 fixed with both REST type forms and ten managed no-ops ([A3](A3-edge-dns.md#imported-rest-api-readback-correction---2026-12-10)) |
| CognitiveAccount | A5 | 2026-09-15 | Sound — no permissive-default regressions; MEDIUMs actioned in-PR | 3 MEDIUM (fixed) + 3 LOW + 1 NIT ([A5](A5-alz-gov-monitoring.md#cognitiveaccount--2026-09-15)) |
| FoundryProjectCapabilityHost | A5 | 2026-12-10 | Source reviewed; Azure acceptance pending | F1 import filter documented; 27 mocked cases, schema and destruction guards ([A5](A5-alz-gov-monitoring.md#foundryprojectcapabilityhost---2026-12-10)) |
| AlertProcessingRule | A5 | 2026-09-04 | Sound — fixes applied in-PR | 3 IMPORTANT + 3 MINOR ([A5](A5-alz-gov-monitoring.md#alertprocessingrule--2026-09-04)) |
| ActivityLogAlerts | A5 | 2026-09-04 | Sound — fixes applied in-PR | 1 IMPORTANT + 1 MEDIUM + minors ([A5](A5-alz-gov-monitoring.md#activitylogalerts--2026-09-04)) |
| SecurityCenterSubscription | A5 | 2026-09-04 | Sound — no Critical/High/Medium | Low/Nit only, actioned ([A5](A5-alz-gov-monitoring.md#securitycentersubscription--2026-09-04)) |
| SecurityCenterSubscription (amendment: subscription_id guardrail normalization) | A5 | 2026-09-04 | Sound — no Critical/High/Medium; LOW fixed in-PR | 1 LOW (fixed) + 1 NIT ([A5](A5-alz-gov-monitoring.md#securitycentersubscription--amendment-subscription_id-guardrail-normalization--2026-09-04)) |
| ConsumptionBudget | A5 | 2026-09-04 | Sound (subscription-scope extension) | 1 MEDIUM + Low/Nit, actioned ([A5](A5-alz-gov-monitoring.md#consumptionbudget--2026-09-04)) |
| EventGridSystemTopic | A5 | 2026-09-09 | Sound — new module; MEDIUMs fixed in-PR | 3 MEDIUM (fixed) + 2 LOW + 1 NIT ([A5](A5-alz-gov-monitoring.md#eventgridsystemtopic--2026-09-09)) |
| DiagnosticSettings (amendment: subscription-scope Activity Log) | A5 | 2026-09-09 | Sound — IMPORTANT (false guard) fixed in-PR | 1 IMPORTANT (fixed) + 1 MINOR ([A5](A5-alz-gov-monitoring.md#diagnosticsettings--amendment-subscription-scope-activity-log--2026-09-09)) |
| SecurityCenterSubscription (azapi rewrite: notificationsSources) | A5 | 2026-09-09 | Sound — null-leak disproven; MEDIUM (moved-block migration) fixed in-PR | 1 MEDIUM (fixed) + 1 LOW + NIT (jsonencode test added) ([A5](A5-alz-gov-monitoring.md#securitycentersubscription--azapi-rewrite-notificationssources--2026-09-09)) |

## Repository tooling reviews

These cross-cutting reviews are outside the A1–A5 module domains.

| Scope | Date | Verdict | Findings |
| --- | --- | --- | --- |
| Azure DevOps pipelines and helpers | 2026-11-09 | Fixes delivered in PR 559; branch policies applied; final validation tracked in PR | 7 findings fixed + PIPE-003 retired; 28 offline tests passed; 585 HCL files parse ([review](pipelines-2026-11-09.md#policy-activation-and-final-validation--2026-11-09)) |
