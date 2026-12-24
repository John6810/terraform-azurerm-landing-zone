# REVIEW — A5: ALZ / Governance / Monitoring / Security / FinOps

Domain: Alz*, Policy*, Rbac/RoleAssignment, ResourceLock, *Monitor*, Grafana,
Prometheus*, Diagnostic*, ActionGroup, LogAnalyticsAlerts, FinOpsHub,
ConsumptionBudget, SecurityCenter* (Workspace / Pricing / Subscription),
AlertProcessingRule, ActivityLogAlerts.

---

## CognitiveAccount — 2026-09-15

Reviewer: `module-reviewer`. **First review — new module** (Microsoft Foundry account:
`azurerm_cognitive_account` kind=`AIServices` + `azurerm_cognitive_account_project` (map) +
`azurerm_cognitive_deployment` (map), first module in the repo under
`Microsoft.CognitiveServices`; filed under A5 as the module's entire design is ALZ-guardrail
compliance — flag for a future dedicated AI/Cognitive domain file if more AI modules land).
Static: fmt clean, validate Success, test 9/9 (re-run live, mock azurerm+time). Verified vs
the pinned/installed azurerm 4.81.0 (`terraform providers schema -json` pulled directly, not
just registry docs — doc IDs 13599736/13599743/13599746, which the Terraform MCP always
resolves to latest 5.5.0 text) + MS Learn (private-endpoint-DNS-zone table, Key Vault
trusted-services table fetched live, Azure OpenAI/Foundry CMK docs, Azure resource-name-rules,
deployment sku-capacity CLI examples). Verdict: **sound — the security-critical hardening
defaults are ALL correct (no permissive-default regressions found, the #1 risk per the launch
brief); 3 MEDIUM + 3 LOW + 1 NIT, none blocking.**

### HIGH — none found
Every hardened default was cross-checked against the *provider's own documented default* (not
memory): `local_auth_enabled` (provider default `true` → module `false`),
`public_network_access_enabled` (provider default `true` → module `false`),
`outbound_network_access_restricted` (provider default `false` → module `true`),
`project_management_enabled` (provider default `false` → module hardcoded `true`, correctly
framed as a functional requirement for Foundry projects, not a policy-hardening flip),
`network_acls.default_action` (module variable default `"Deny"`, block always emitted),
`identity` (always emitted, never `dynamic`/conditional). All four hardened booleans plus the
identity/network_acls blocks are **plain `Optional` in the pinned schema — never
`Optional+Computed`** (confirmed via the installed `terraform providers schema -json`, not
inferred), so none of them carry the SecurityCenterSubscription-notificationsSources-style
reset/drift risk; acceptance criterion #3 (second plan = `No changes`) holds structurally for
every field this module sets. The one genuinely `Optional+Computed` field in scope
(`azurerm_cognitive_deployment.rai_policy_name`) is only ever passed through as `null` when
unset by the caller — the safe usage pattern for `Optional+Computed`, no drift.

### MEDIUM
- **A5-CA-1 (`main.tf:84-90`, README "CMK — chicken-and-egg") — removing `customer_managed_key`
  from a `project_management_enabled = true` account forces a new resource, and
  `lifecycle.prevent_destroy = true` will then hard-block that replace.** Per the
  `azurerm_cognitive_account` registry docs (doc 13599736, `customer_managed_key` block):
  "When `project_management_enabled` is set to `true`, removing this block forces a new
  resource to be created." Combined with the module's `prevent_destroy = true` (intentional,
  mirrors ContainerRegistry — not itself a finding), a caller who ever needs to remove CMK from
  a live account (rotate away, troubleshoot a Key Vault firewall/trusted-services failure, etc.)
  will hit a hard Terraform error instead of a graceful path, and will need a manual
  `state rm`/`import`-style workaround. The README's CMK section documents the forward
  bootstrap flow (create without CMK under a temporary exemption, then add CMK — which per the
  same doc note does *not* force a new resource, so that direction is safe) but not this reverse
  failure mode. Recommend a short README addition under "CMK — chicken-and-egg" documenting the
  removal-is-blocked behavior and the fallback procedure. *(Doc text pulled from the Terraform
  MCP, which resolves to current/5.5.0 docs; the `customer_managed_key` block shape is
  byte-identical between the pinned 4.81.0 schema and 5.5.0's, so the note is very likely
  applicable at 4.81.0 too, but this specific prose wasn't independently confirmed against a
  4.81.0-tagged doc snapshot — network access to GitHub raw content was unavailable in this
  environment.)*
- **A5-CA-2 (`main.tf:94-112`) — no precondition covers `identity_type = "SystemAssigned,
  UserAssigned"` (dual identity) + CMK without `identity_client_id`.** The three existing
  preconditions correctly cover: UserAssigned-requires-ids, ids-requires-UserAssigned, and
  identity_client_id-requires-UserAssigned+ids. But per the registry docs, `identity_client_id`
  "only needs to be specified when there're multiple identities attached to the Cognitive
  Account" — implying that when both SystemAssigned and UserAssigned are attached
  simultaneously, Azure needs `identity_client_id` to disambiguate which identity unwraps the
  CMK. Today a caller can set `identity_type = "SystemAssigned, UserAssigned"` +
  `customer_managed_key` with `identity_client_id = null` and pass every existing precondition,
  only to hit an ambiguous-identity error at apply. Recommend either a 4th precondition
  (`identity_type != "SystemAssigned, UserAssigned" || try(var.customer_managed_key.identity_client_id,
  null) != null` when CMK is set) or a README callout for this specific combination.
- **A5-CA-3 (`variables.tf:226-246`, `main.tf:158-161`) — `deployments[*].sku_capacity` is
  `optional(number)` with no default and no "> 0" validation, but every official deployment path
  treats capacity as effectively mandatory.** MS Learn's own CLI/PowerShell/REST examples for
  `az cognitiveservices account deployment create` (["Create and deploy an Azure OpenAI in
  Azure AI Foundry Models resource"](https://learn.microsoft.com/azure/ai-foundry/openai/how-to/create-resource),
  ["Get started using provisioned deployments"](https://learn.microsoft.com/azure/ai-foundry/openai/how-to/provisioned-get-started))
  always pass `--sku-capacity` alongside `--sku-name`; none show a capacity-omitted example.
  A caller who forgets `sku_capacity` in a `deployments` map entry gets `capacity = null` sent
  to the API — `terraform validate`/`plan` won't catch it, and the failure (or a
  silently-useless 0-capacity deployment) only surfaces at `apply`. Recommend either dropping
  the `optional()` (make it required) or adding `alltrue([for d in values(var.deployments) :
  d.sku_capacity != null && d.sku_capacity > 0])`.

### Resolution (actioned in the creation PR)
- **A5-CA-1 FIXED (doc)** — README "CMK — chicken-and-egg" now documents the reverse failure
  mode: adding CMK later is safe, but REMOVING it on a `project_management_enabled=true` account
  forces a new resource which `prevent_destroy=true` hard-blocks — must lift prevent_destroy /
  migrate state deliberately.
- **A5-CA-2 FIXED** — added a 4th lifecycle precondition: `identity_type = "SystemAssigned,
  UserAssigned"` + CMK now requires `customer_managed_key.identity_client_id` (disambiguation).
  README note added too.
- **A5-CA-3 PARTIAL** — kept `sku_capacity` optional (the launch spec set `optional(number)`
  deliberately) but added a `> 0` validation and a description note that it's effectively
  required by every documented deployment path. Not forced to required, to honor the spec'd
  interface.
- **A5-CA-4 DECLINED** — no `output "resource"`: the launch spec EXPLICITLY forbids exposing
  primary/secondary_access_key (they don't exist with local_auth off; an ""-half-the-time output
  is a trap). A full-object output would surface them, so omitting it honors that instruction.
- **A5-CA-5 DECLINED (for now)** — project `endpoints`/`default` outputs are beyond the spec's
  explicit output list; easy to add later if a consumer needs the inference endpoint.
- **A5-CA-6 / A5-CA-7 / NIT — no change**: list-vs-set is cosmetic (auto-converts, order-
  insensitive → no diff, reviewer-confirmed); the ~>4.0 pin is house-wide; the name min-length is
  theoretical. Re-tested after the fixes: 9/9.

### LOW
- **A5-CA-4 (`output.tf`)** — no `output "resource"` (full object, `sensitive = true`), unlike
  the pattern applied 5x elsewhere in the repo for resources with sensitive computed attributes
  (ContainerRegistry, Vm-Windows, PaloCluster, ApplicationGateway, TlsSelfSignedCert — "Truth
  6" per those modules' own comments). `azurerm_cognitive_account` has exactly this shape:
  `primary_access_key`/`secondary_access_key` are `computed` + `sensitive: true` in the pinned
  schema. Not required (only ~43% of sibling modules have this output), but if ever added it
  **must** carry `sensitive = true` for the same reason ContainerRegistry's does.
- **A5-CA-5 (`output.tf`, `azurerm_cognitive_account_project` schema)** — the project resource's
  computed `endpoints` (map of endpoint URLs) and `default` (bool) attributes aren't surfaced
  via `project_ids`. `endpoints` in particular looks directly useful for wiring a project's
  inference endpoint into downstream app config without a second data lookup. Cheap addition,
  not blocking.
- **A5-CA-6** — minor schema type mismatches vs the pinned schema (Terraform auto-converts,
  cosmetic only, same family of finding already logged repo-wide for AVD ScalingPlan/Firewall):
  `identity_ids` (schema `set(string)`) declared `list(string)` in `variables.tf` (used for both
  the account and, implicitly, the mirrored project identity); `network_acls.ip_rules` (schema
  `set(string)`) and `network_acls.virtual_network_rules` (schema `set` nesting) declared as
  `list`/`list(object(...))`.
- azurerm pinned `~> 4.0` (installed 4.81.0) vs latest **5.5.0** (`get_latest_provider_version`
  confirmed) — house-wide deliberate pin (CLAUDE.md), not a module-specific defect. Worth
  flagging for the eventual v5 migration specifically because `azurerm_ai_services` is fully
  removed by then (confirmed absent even from the 5.5.0 docs — the module's own header note is
  accurate) and Cognitive Services is an actively-changing service surface.

### NIT
- **A5-CA-7** — the explicit `var.name` override regex
  (`^[a-zA-Z0-9][a-zA-Z0-9-]{1,62}[a-zA-Z0-9]$`, effective minimum 3 chars) is marginally
  stricter than the upstream `Azure/naming/azurerm` `cognitive_account` definition (min 2 chars,
  confirmed via the module's own cached `.terraform/modules/naming.this/resourceDefinition.json`)
  — purely theoretical, not worth changing.

### COMPLIANT (verified)
- All required arguments present on all three resources, cross-checked directly against
  `terraform providers schema -json` pulled from the pinned/installed azurerm 4.81.0 (not just
  registry docs): `azurerm_cognitive_account` (`name`, `resource_group_name`, `location`,
  `kind`, `sku_name`); `azurerm_cognitive_account_project` (`name`, `cognitive_account_id`,
  `location`, `identity` block — `min_items=1`, correctly always emitted); `azurerm_cognitive_deployment`
  (`name`, `cognitive_account_id`, `model{format,name}` — `min_items=1`, `sku{name}` —
  `min_items=1`). No deprecated/removed/renamed arguments anywhere in the three schemas at
  4.81.0.
- `azurerm_ai_services` confirmed absent even from the *latest* (5.5.0) provider docs via a live
  `search_providers` query (`no documentation found for service_slug 'ai_services'`) — the
  module's stated rationale for targeting `azurerm_cognitive_account` directly is accurate, not
  speculative.
- DiagnosticSettings delegation (`main.tf:169-187`): the injected object satisfies every
  validation in `../DiagnosticSettings/variables.tf` — `target_resource_id` always well-formed
  (`azurerm_cognitive_account.this.id`), "at least one of logs/log_groups/metrics" satisfied by
  the `log_groups=["allLogs"]`/`metrics=["AllMetrics"]` defaults, "at least one destination" is
  correctly left to the caller (same contract as every sibling — ContainerRegistry, ServiceBus).
- PE wiring: `subresource_names=["account"]` and `member_name` default `"account"` both confirmed
  correct per MS Learn's private-endpoint-DNS-zone reference table (groupId `account` for
  `Microsoft.CognitiveServices/accounts`), and `member_name == subresource name` is the
  established house convention (ContainerRegistry → `"registry"`, ServiceBus → `"namespace"`),
  not a divergence. The `module "private_endpoint"` block (`main.tf:228-252`) is byte-for-byte
  the same pattern as ContainerRegistry's and ServiceBus's.
- The three privatelink DNS zones documented (`privatelink.openai.azure.com`,
  `privatelink.cognitiveservices.azure.com`, `privatelink.services.ai.azure.com`) are exactly
  correct per MS Learn's private-endpoint-dns reference table for "Foundry Tools
  (Microsoft.CognitiveServices/accounts)".
- The README's Key Vault "trusted services" ambiguity callout is verified accurate against the
  **live** MS Learn trusted-services table (fetched fresh this review, 2026-09-15): Cognitive
  Services/Azure OpenAI/Foundry are genuinely absent from that table (only Azure AI Search and
  Azure Machine Learning appear among AI-adjacent services) — a well-grounded, appropriately
  hedged open question, not an invented one.
- The README's CMK-doc contradiction callout (foundry-classic doc allows system- or
  user-assigned identity; the current ai-foundry doc says user-assigned "is not supported") is
  verified accurate — both cited MS Learn pages fetched directly and match the README's
  characterization word for word.
- RSA/RSA-HSM 2048-only CMK key-size constraint confirmed via the MS Learn Azure OpenAI
  encryption-at-rest doc.
- CMK preconditions (UserAssigned-requires-ids / ids-requires-UserAssigned /
  identity_client_id-requires-UserAssigned+ids) are internally consistent and correctly cover
  all three `identity_type` enum values (aside from the dual-identity gap in A5-CA-2 above).
- Naming: `cognitive_account` confirmed present in the exact pinned `Azure/naming/azurerm 0.4.3`
  module cache (slug `"cog"`, length 2-64) — matches the module's header comment and its
  override-regex ceiling.
- House conformity: 4-file pattern; `../Naming` for_each-guard + cross-var validator;
  `time_static` + `CreatedOn` tag (+1h convention); `../ResourceLock`, `../RoleAssignment`,
  `../PrivateEndpoint`, `../DiagnosticSettings` delegation all via relative `../Sibling` paths —
  matches the canonical pattern exactly.
- Access keys deliberately not exposed as outputs — correct, matches
  `primary_access_key`/`secondary_access_key` being `sensitive`+`computed` and effectively
  unusable/empty when `local_auth_enabled = false` (the default).
- Tests: 9/9 pass (re-run live in this review), covering every hardened default, both CMK
  precondition failure paths, and both variable-validation failure paths — solid first-version
  coverage, though it doesn't yet exercise A5-CA-2/A5-CA-3 since no validation exists yet for
  either.

---

## AlertProcessingRule — 2026-09-04

Reviewer: `module-reviewer`. Static: validate pass, test 12/12. Verified vs azurerm
4.81.0 + registry 13498485 + MS Learn. Verdict: **sound; 3 IMPORTANT + 3 MINOR — all
fixed in the creation PR (#144, merged).**

- **A5-APR-1** condition operator enum too permissive (monitor_condition/monitor_service/
  severity/signal_type = Equals/NotEquals only) → split validation. **FIXED.**
- **A5-APR-2** empty `condition {}` rejected by ARM → require >=1 sub-block. **FIXED.**
- **A5-APR-3** `scopes` single-subscription not enforced → validate one sub. **FIXED.**
- **A5-APR-4** lock validator failed open on kind=null → try(...,"") . **FIXED.**
- **A5-APR-5** Naming README stale (apr-/sqr-) → rows added. **FIXED.**
- **A5-APR-6** `schedule` intentionally not exposed → README note. **FIXED.**

---

## ActivityLogAlerts — 2026-09-04

Reviewer: `module-reviewer`. Static: validate pass, test 10/10. Verified vs azurerm
4.81.0 (doc 13498482) + MS Learn. Verdict: **sound; 1 IMPORTANT + 1 MEDIUM + minors —
all fixed in the creation PR (#145, merged).**

- **A5-ALA-1** missing house time_static + CreatedOn → added (+ time>=0.9). **FIXED.**
- **A5-ALA-2** `location` hardcode correct but comment overstated (enum is global/
  westeurope/northeurope/eastus2euap; ServiceHealth MUST be global) → wording corrected,
  hardcode kept per spec; EU-region opt-in noted as future. **FIXED (wording).**
- **A5-ALA-3** nested service_health/resource_health values not enum-validated → documented
  allowed values (matches accepted pattern). **FIXED (doc).**
- **A5-ALA-4/5/6** output key naming / azurerm 5.x / webhook_properties — no action.

---

## SecurityCenterSubscription — 2026-09-04

Reviewer: `module-reviewer`. Static: validate pass, test 9/9. Verified vs azurerm (doc
13498964, latest 5.4.0) + MS Learn (securityContacts template + change-log). Verdict:
**sound — NO Critical/High/Medium; Low/Nit actioned in the creation PR (#146, merged).**

- **A5-SCS-1** email validator single-address only → loosened to accept ;/,-separated
  recipients. **FIXED.**
- **A5-SCS-4** README F-6 narrative → cross-references SecurityCenterPricing. **FIXED.**
- **A5-SCS-6** test toggles alerts_to_admins independently + multi-email. **FIXED.**
- **A5-SCS-2/3/5** azurerm 5.x pin / bare-GUID validator (correct) / curated outputs — no action.
- COMPLIANT: name="default" hardcode authoritative; alerts_to_admins/alert_notifications
  genuinely provider-required despite ARM-API deprecation; client_config precondition sound.

---

## ConsumptionBudget — 2026-09-04

Reviewer: `module-reviewer`. Static: validate pass, test 16/16. Context: EXTENDED from
RG-only to also support subscription scope (one module, two mutually-exclusive resources).
Verified vs azurerm 4.81.0 (docs 13497641/13497642) + MS Learn. Verdict: **sound — NO
Critical/High; 1 MEDIUM + Low/Nit — actioned in the extension PR.**

### MEDIUM
- **A5-CB-1 (docs) — README "Usage" example used a fabricated GitHub source**
  (an obsolete personal repository URL pinned to `v0.3.0`) — a pre-existing leftover; a copy-paste breaks.
  → replaced with the ADO `git::` coordinates. **FIXED.**

### LOW / NIT
- **A5-CB-2** `workload` missing `nullable = false` (has a default) → added. **FIXED.**
- **A5-CB-3** required vars (amount/start_date/notifications) missing `nullable = false`
  (cleaner "required" errors) → added. **FIXED.**
- **A5-CB-4** `end_date` had no format validation (asymmetric with start_date) → loose
  ISO-8601 regex added. **FIXED.**
- **A5-CB-6** `lock.name` gets a `-budget` suffix (unlike siblings) → documented in README
  (kept, to avoid churning existing locks). **FIXED (doc).**
- **A5-CB-7** dead `coalesce(...,"CanNotDelete")` in lock validation → simplified. **FIXED.**
- **A5-CB-9/10** "1–5 notifications" is a Portal limit + notification is a set (dedup) →
  wording softened + README footnote. **FIXED (doc).**
- **A5-CB-5** lock map key "budget" vs house-standard "this" — kept (changing the key
  would break `lock_ids` consumers; pre-existing).
- **A5-CB-8** notification/filter dynamic blocks duplicated across the two resources —
  unavoidable (HCL can't parametrize a resource type); keep in sync on future edits.

### COMPLIANT (verified)
Both resource schemas exact (RG + subscription); XOR `(rg != null) != (sub != null)` sound;
count-gating mutually exclusive; subscription_id normalization (bare GUID or path) correct
& ForceNew-safe; outputs safe under count=0 (coalesce(one(...)), resources backward-compat);
manual `bdg-` CAF slug justified (no upstream type); start_date/time_grain ForceNew +
past-within-timegrain caveat accurate; threshold (0,1000] + >=1-contact validators grounded;
10 original tests preserved ([0]-indexed) + 6 new (subscription bare/path, XOR both/neither,
sub lock, sub no-contact). 16 tests total.

---

## SecurityCenterSubscription — amendment (subscription_id guardrail normalization) — 2026-09-04

Reviewer: `module-reviewer`. **Amendment pass** (not a first review — see
[SecurityCenterSubscription — 2026-09-04](#securitycentersubscription--2026-09-04) above,
PR #146). Change: `subscription_id` validator broadened bare-GUID-only →
`^(/subscriptions/)?<guid>$`; `main.tf` now normalizes both `var.subscription_id` and
`data.azurerm_client_config.current.subscription_id` to the `/subscriptions/<guid>` form
before the `lifecycle.precondition` comparison (mirrors `SecurityCenterWorkspace/main.tf`
scope normalization); 1 new test run (`happy_subscription_id_path_form`); README gotcha #3
+ Inputs row updated. Static: fmt clean, validate Success, test 11/11 (LOW fix locked in
by a dedicated case-insensitive run). Verified vs azurerm
4.81.0 (`azurerm_security_center_contact` doc 12831468, `azurerm_client_config` doc
13496731; latest provider 5.4.0 confirmed — schemas identical at both versions, no
v5-breaking change) + MS Learn (Azure resource-ID case-insensitivity guidance). Verdict:
**sound — NO Critical/High/Medium; 1 LOW + 1 NIT.**

### LOW
- **A5-SCS-7** — the precondition comparison (`local.requested_subscription_id ==
  local.provider_subscription_id`, `main.tf:52`) was case-sensitive, but the widened
  validator (`variables.tf:19`, character class `[0-9a-fA-F]`) accepts mixed/upper-case
  GUIDs. Per MS Learn ("Naming rules and restrictions for Azure resources" —
  learn.microsoft.com/azure/azure-resource-manager/management/resource-name-rules:
  "Resource and resource group names are case-insensitive... Always perform a
  case-insensitive comparison of names"), Azure resource-ID segments are case-insensitive
  and APIs may not echo back the casing submitted. Real subscription IDs returned by
  `azurerm_client_config`/ARM are lowercase; a caller who supplied a semantically-identical
  but upper/mixed-case `subscription_id` would spuriously trip the precondition and block a
  valid plan. → precondition now compares `lower(local.requested_subscription_id) ==
  lower(local.provider_subscription_id)`; a dedicated test run
  (`happy_subscription_id_case_insensitive`, with a hex-letter GUID and per-run
  `override_data`) locks it in. **FIXED (in the amendment PR).**

### NIT
- **A5-SCS-8** — the new `provider_subscription_id` ternary's "already-prefixed" branch
  (`startswith(data.azurerm_client_config.current.subscription_id, "/subscriptions/")` ==
  true) is untested — all 10 runs pin `override_data` to a bare GUID. Per the registry doc
  for `azurerm_client_config` (13496731), `subscription_id` "is set to the Azure
  Subscription ID" (always bare), so this branch is defensive dead code by API contract,
  not a real gap — closing it is optional.

### COMPLIANT (verified)
- Validator and normalization are provably in sync: the regex's only two accepted shapes
  (`<guid>` / `/subscriptions/<guid>`) are exactly the two branches `startswith()`
  distinguishes — no double- or under-prefixing edge case exists.
- Validator broadening is a strict superset (backward compatible) — existing bare-GUID
  callers are unaffected.
- Validator regex is byte-for-byte identical to `SecurityCenterWorkspace/variables.tf:22` —
  cross-module consistency preserved; the "mirrors SecurityCenterWorkspace" claim in the
  code comments and README is accurate.
- `lifecycle.precondition` `error_message` (`main.tf:53`) cites both normalized values and
  both remediation options, as intended.
- New test `happy_subscription_id_path_form` genuinely exercises the amendment: pre-change
  the validator would have rejected the path-form input before the precondition was ever
  reached; post-change it reaches and satisfies the precondition — proving acceptance
  (validator) and normalization (locals) work together correctly.
- `azurerm_security_center_contact` resource block itself is unchanged by this amendment
  (only `locals`/precondition touched); re-verified anyway against the pinned 4.81.0 schema
  (doc 12831468): all 4 required arguments (`name`, `email`, `alert_notifications`,
  `alerts_to_admins`) present, no removed/deprecated/renamed arguments introduced.
  `azurerm_client_config` (doc 13496731) has no arguments and the `subscription_id`
  attribute used exists as documented.
- README gotcha #3 rewrite and Inputs row accurately reflect the new code; both the plain
  Terraform "Usage" example and the `SecurityCenterWorkspace` cross-reference checked and
  correct.
- Pre-existing PR #146 constants correctly left untouched, as instructed: `name = "default"`
  hardcode, `alerts_to_admins` required-despite-deprecated, no subscription/scope argument
  on the resource.

### Regression sweep (rest of module, lighter pass — no new defects from this amendment)
- `output.tf` still has no `output "resource"` (full object), unlike sibling
  `SecurityCenterWorkspace/output.tf` which exposes one. Pre-existing, unrelated to this
  amendment — noted for awareness only.
- azurerm pinned 4.81.0 vs latest 5.4.0 (repo-wide lag, already logged in memory); no
  v5-breaking schema change found for either resource/data source this module uses.

---

## SecurityCenterSubscription — azapi rewrite (notificationsSources) — 2026-09-09

Reviewer: `module-reviewer`. **MAJOR rewrite** (not an amendment — resource-TYPE migration:
`azurerm_security_center_contact` → `azapi_resource` targeting the PREVIEW
`Microsoft.Security/securityContacts@2023-12-01-preview`). Supersedes the azurerm-era
entries above ([2026-09-04](#securitycentersubscription--2026-09-04),
[amendment](#securitycentersubscription--amendment-subscription_id-guardrail-normalization--2026-09-04)),
which reviewed the OLD schema. Rationale: `azurerm_security_center_contact` has no
`notifications_sources` equivalent, so it cannot satisfy the ALZ policy
`Deploy-ASC-SecurityContacts` existence condition (needs `notificationsSources` with both
`Alert.minimalSeverity` and `AttackPath.minimalRiskLevel`). Static: fmt clean, validate
Success, test 12/12 (`mock_provider` azapi+azurerm). Verified vs the pinned/installed azapi
2.12.0 (registry doc 13163525 + guides 13162831/13162838/13162841/13162826) and azurerm
4.81.0 (installed-schema pull, not just doc lookup — see below), plus MS Learn (`securityContacts`
2023-12-01-preview ARM template reference + AVM `avm/ptn/security/security-center` usage
example + "Configure email notifications for alerts and attack paths" REST example).
**This is the module-reviewer's first review of an azapi-preview-API rewrite in this repo —
mock tests cannot prove real ARM acceptance; empirical `terraform console`/`jsonencode`
evaluation against the real (non-mocked) provider config was used as the strongest
available substitute.** Verdict: **sound in its core schema mapping — the #1 flagged risk
(null-leak in `notificationsSources`) is empirically DISPROVEN, not confirmed — but 1
MEDIUM (state-migration mechanism choice) and 1 LOW (dropped safety-net) are real,
grounded findings.**

### MEDIUM
- **A5-SCS2-1 (`main.tf:88-94`) — migration uses `removed{destroy=false}` + fresh
  `azapi_resource` Create; the officially-documented, purpose-built pattern for this exact
  azurerm→azapi scenario is a `moved` block, and it would remove the one real open question
  in this rewrite.** Per the azapi provider's own "Feature: Migrate from AzureRM" guide
  (registry doc 13162838), the canonical migration for "resource type is gone, replaced by
  an azapi equivalent" is:
  ```hcl
  moved {
    from = azurerm_security_center_contact.this
    to   = azapi_resource.this
  }
  ```
  The guide's own worked example (`azurerm_management_lock` → `azapi_resource`) shows this
  producing `Plan: 0 to add, 0 to change, 0 to destroy` — Terraform re-points the state
  address and the target provider's next Read/Update cycle reconciles the rest; the plan
  becomes an **in-place update**, not a **create**. The module's chosen path
  (`removed{destroy=false}`, then a plain `azapi_resource.this` Create against
  `securityContacts/default`, which already exists in Azure) leaves genuinely open whether
  azapi's Create will cleanly upsert an existing-but-untracked resource or error requiring
  the documented `state rm`/`import` fallback — **no official azapi doc confirms an
  azurerm-style "Requires Import" pre-existence guard exists for `azapi_resource`** (checked
  resource doc 13163525, guides 13162831/13162841/13162826 — none mention one; ARM PUT is
  natively idempotent create-or-update, so the likely outcome is a clean upsert, but this is
  inference from *absence* of a documented guard, not a positive confirmation). A `moved`
  block sidesteps the question entirely because Terraform treats the resource as
  already-tracked from the first plan — no Create is ever attempted.
  **Recommend:** replace (or precede) the `removed` block with a `moved` block as the
  primary migration path; keep the `state rm`/`import` instructions as the documented
  fallback only for edge cases (e.g. if a consumer already ran an apply mid-migration and
  landed in a mixed state). Validate the exact upgrade path (old module version applied,
  then new version applied) against one real non-prod subscription before wide rollout
  regardless of which mechanism is kept — this is a preview API and the module's own comment
  ("Net: automatic, non-destructive migration") states more certainty than either mechanism
  can fully back today.

  **RESOLUTION (actioned in the rewrite PR): A5-SCS2-1 FIXED.** Switched
  `removed{destroy=false}` → `moved { from = azurerm_security_center_contact.this  to =
  azapi_resource.this }`. Verified the azapi guide's requirements are met by this repo
  (Terraform >= 1.8 → pinned >= 1.12.0; azapi >= 2.1 → pinned ~> 2.4): the move is a state
  relabel (`0 to destroy`), next plan is an in-place update — removing the Create-upsert open
  question. Because the azapi guide caveats the move flow as root-module-oriented and this is
  a CHILD module, both main.tf and the README now REQUIRE validating the first upgrade on one
  non-prod subscription (plan must show `0 to destroy`) and keep the `state rm`/`import`
  fallback for the edge case. Its failure mode is plan-time-visible (a destroy/create would
  show), which is safer than a mid-apply Create failure.

### LOW
- **A5-SCS2-2 (`variables.tf:5-17`, README "Interface changes") — dropping the former
  `client_config` precondition (PR #148) removes a plan-time guard against a
  copy/paste-wrong `subscription_id`, not just a redundant assertion.** The reasoning for
  dropping it is sound (the old resource had no subscription argument at all, so the
  precondition only checked that `var.subscription_id` matched the ambient azurerm provider
  context; now `subscription_id` is the actual `parent_id`, so it's authoritative rather
  than decorative). Confirmed correct per azapi's own `parent_id` docs (registry doc
  13163525: "subscription scope: `parent_id` should be like
  `/subscriptions/00000000-0000-0000-0000-000000000000`") — the normalization in
  `main.tf:24` is exactly this shape. But there is now genuinely no cross-check preventing a
  Terragrunt unit from writing the contact to the *wrong* subscription if `var.subscription_id`
  is mistyped — previously that class of error was caught at plan time by the precondition
  failing loudly; today it will silently succeed against whatever subscription was typed (as
  long as the azapi provider's credentials have RBAC there). Optional, not blocking: consider
  a `lifecycle.precondition` comparing `var.subscription_id` against
  `data.azurerm_client_config.current.subscription_id` (mirroring the pattern from
  `SecurityCenterWorkspace`) if Terragrunt convention is "one provider alias per subscription."

### NIT
- **A5-SCS2-3** — MS Learn's own ARM-template-reference table for
  `notificationsByRole.state` lists `'Failed'|'Off'|'On'|'Passed'|'Skipped'|'Unsupported'`
  (looks like a docs-generation artifact bleeding in an unrelated Policy-compliance-state
  enum — every worked example, including Microsoft's own `avm/ptn/security/security-center`
  usage sample, only ever uses `'On'`/`'Off'`). The module's `contains(["On","Off"], ...)`
  validator is correct; flagging only so nobody "fixes" it to match the bad table.
- **A5-SCS2-4 (`output.tf`)** — still no `output "resource"` (full object), unlike sibling
  `SecurityCenterWorkspace/output.tf`. Pre-existing gap, already logged in the prior
  amendment's regression sweep, still open after the rewrite. Low priority — `azapi_resource.this`
  has no `response_export_values` set, so `.output` would be empty; would need one added to
  make a full-object output meaningful.
- **A5-SCS2-5** — no regression test asserts the *absence* of the cross-populated key in
  `notificationsSources` elements (see COMPLIANT note below on why none leaks today).
  Recommend a `jsonencode(local.contact_properties)` string-equality assertion in
  `tests/basic.tftest.hcl` to lock in the clean shape, in case a future 3rd notification
  source type with a non-string field changes Terraform's type-unification outcome.
- azapi `~> 2.4` locked at 2.12.0 = latest (`get_latest_provider_version` confirmed).
  azurerm `~> 4.0` locked at 4.81.0 vs latest 5.4.0 — house-wide deliberate pin
  (CLAUDE.md), not a module-specific defect; azurerm is retained *only* for the `removed`
  block's type resolution and can be dropped once no consumer state still holds the old
  address.

### COMPLIANT (verified)
- **Body field names/casing for `Microsoft.Security/securityContacts@2023-12-01-preview`
  are byte-for-byte correct**, cross-checked against the MS Learn ARM-template-reference
  property tables (`emails` — **string**, not array, despite the plural name; `phone`;
  `isEnabled`; `notificationsByRole{state,roles}`; `notificationsSources[]` discriminated by
  `sourceType` into `NotificationsSourceAlert{minimalSeverity}` /
  `NotificationsSourceAttackPath{minimalRiskLevel}`) and against Microsoft's own
  `avm/ptn/security/security-center` Bicep/Terraform usage example, which emits the
  identical shape. The `email` variable being declared `string` (not `list(string)`) despite
  the ARM field's plural name is the single easiest mistake a naive rewrite could have made
  here, and the module gets it right.
- **`email` accepting both `;`- and `,`-separated multi-recipients is grounded, not
  invented**: MS Learn's Portal instructions say "separated by commas"
  (`configure-email-notifications`), while MS Learn's own REST API worked example for this
  same resource shows `"emails": "admin@contoso.com;admin2@contoso.com"` (semicolon). The
  module's validator correctly accepts either delimiter, covering both documented
  conventions.
- **The #1 flagged risk — `concat()` of the Alert/AttackPath objects leaking a
  cross-populated `null` field into the request body — does NOT occur, empirically
  disproven** (not just theoretically reasoned about): ran `terraform console` directly
  against this module's real, non-mocked provider configuration (azapi 2.12.0 / azurerm
  4.81.0, as actually locked) and evaluated
  `jsonencode(local.contact_properties)` for the combined Alert+AttackPath case. Result:
  `"notificationsSources":[{"minimalSeverity":"High","sourceType":"Alert"},{"minimalRiskLevel":"Critical","sourceType":"AttackPath"}]`
  — clean, no `minimalRiskLevel:null` on the Alert element or vice versa. Reason: Terraform's
  cty type-unification for `concat()` of two object-typed lists, when the only divergent
  attributes (`minimalSeverity`/`minimalRiskLevel`) share the same *value* type (`string`),
  unifies the result to `list(map(string))` rather than a null-padded common object type —
  maps tolerate a variable key set per element; the classic "tuple of differently-shaped
  objects gets null-padded" gotcha only manifests when the divergent attributes have
  *different* value types. Since `azapi_resource`'s `ignore_null_property` defaults to
  `false` (confirmed in registry doc 13163525 / guide 13162831 — nulls in `body` ARE sent to
  the API by default, not stripped), this distinction is exactly the thing that matters here,
  and it comes out clean. Note: `terraform validate`'s "Success" alone would NOT have caught
  a regression here even if one existed — `notifications_sources` defaults to `null`, so
  `validate`'s no-tfvars pass never touches this code path; the `terraform console` check
  above is the only verification (in this pass or the static CI) that actually exercised it.
- **`parent_id` subscription-scope normalization is correct**: `local.subscription_scope`
  (`main.tf:24`) produces exactly `/subscriptions/<guid>`, matching azapi's own documented
  subscription-scope `parent_id` format (registry doc 13163525 and FAQ doc 13162841's scope
  table).
- **All enum validators are exact matches** against the MS Learn 2023-12-01-preview property
  tables: `notifications_sources.alert.minimal_severity` ∈ {High,Medium,Low};
  `notifications_sources.attack_path.minimal_risk_level` ∈ {Critical,High,Medium,Low};
  `notifications_by_role.roles` ⊆ {AccountAdmin,Contributor,Owner,ServiceAdmin}. No missing
  or extra values.
- **`azurerm_security_center_contact` genuinely has no `notifications_sources`/
  `notificationsByRole` equivalent** — re-confirmed directly against the module's own
  installed/pinned 4.81.0 schema via `terraform providers schema -json` (not just the
  registry doc): only `alert_notifications` (bool, required), `alerts_to_admins` (bool,
  required), `email` (required), `name` (required), `phone` (optional) exist. The rewrite's
  stated justification is not just plausible, it's directly verified against the exact
  provider binary this module locks.
- No `tags`/`location`/naming-submodule/lock/role_assignments — correctly absent, matching
  the MS Learn property table (no `tags` field on `SecurityContactProperties`) and the
  established house pattern for this subscription-scoped-singleton family
  (`SecurityCenterWorkspace`, `SecurityCenterPricing`, `SecurityCenterAutoProvisioning`).
- `subscription_id` GUID-or-path regex, `notifications_by_role` optional-attribute defaults
  (`{}` → `{state="On", roles=["Owner"]}`), and the `notifications_sources` "at least one of
  alert/attack_path" validator all independently re-verified via `terraform console` against
  the real config — all behave exactly as the README and tests claim.

---

## DiagnosticSettings — amendment (subscription-scope Activity Log) — 2026-09-09

Reviewer: `module-reviewer`. **Amendment pass** (per the launcher, an existing sound module —
no prior formal entry found filed under this name in REVIEW/, noted for the record). Change:
`azurerm_monitor_diagnostic_setting.target_resource_id` validator widened to also accept a
bare `/subscriptions/<guid>` (subscription-scope Activity Log routing), plus a new guard
requiring `metrics == []` when `target_resource_id` is a bare subscription; README +
`variables.tf` docs updated; 2 new test runs (10/11, total 11/11 passing, mock_provider).
Static: fmt clean, validate Success, azurerm 4.81.0. Verified vs azurerm provider registry
doc 13498532 (latest 5.4.0 — confirmed byte-identical schema back to 4.71.0, no drift) +
provider Go source (`monitor_diagnostic_setting_resource.go`, `helpers/azure/resourceid.go`)
+ MS Learn (diagnostic-settings docs, ARM template change-log, `Get-AzEventCategory`) +
Microsoft's official AVM Bicep module `avm/res/insights/diagnostic-setting`. Verdict:
**mostly sound — the target_resource_id widening and its regex/boolean logic are correct
and well grounded; 1 IMPORTANT finding on the new metrics-guard's factual premise.**

### IMPORTANT
- **A5-DS-1 (`variables.tf:51-60`, README.md:106-124, tests:276-296) — the new "`metrics`
  must be empty at subscription scope" guard is not well grounded; likely factually
  incorrect for the current API version.** The code comment, `error_message`, and README
  all assert "Azure rejects metric categories at this scope," sourced (per the amendment
  rationale) from the intuition that subscription/Activity-Log diagnostic settings only
  carry logs. That was true of the ARM `SubscriptionDiagnosticSettings` properties type —
  but per the MS Learn ARM template change log for `microsoft.insights/diagnosticSettings`
  (`learn.microsoft.com/azure/templates/microsoft.insights/change-log/diagnosticsettings`),
  that scope-specific type was **removed** at API version 2020-01-01-preview and replaced by
  a single **unified** `DiagnosticSettings` properties type as of **2021-05-01-preview** —
  the exact API version `azurerm_monitor_diagnostic_setting` pins (confirmed in its own
  registry doc footer: "API Providers: Microsoft.Insights - 2021-05-01-preview"). Empirical
  confirmation: Microsoft's own official AVM Bicep module
  `Azure/bicep-registry-modules` `avm/res/insights/diagnostic-setting` — titled "Diagnostic
  Settings (Activity Logs) for Azure Subscriptions," `targetScope = 'subscription'`,
  deploying `Microsoft.Insights/diagnosticSettings@2021-05-01-preview` with real e2e Azure
  deployment tests (`/tests/e2e/max`, `/tests/e2e/waf-aligned`) — exposes `metricCategories`
  and **defaults it to `[{ category: 'AllMetrics' }]`**, i.e. Microsoft's own reference
  subscription-Activity-Log module enables AllMetrics by default. It also exposes
  `marketplacePartnerResourceId` and `logAnalyticsDestinationType` unconditionally at that
  scope. This directly contradicts "Azure rejects metric categories there." Metrics may
  still be a functional no-op at subscription scope (there's no `Microsoft.Resources/
  subscriptions` metrics namespace), but a no-op is not an ARM-level rejection, and a hard
  Terraform `validation` block that blocks a Microsoft-recommended default configuration
  with an inaccurate error message is a regression in the module's own "grounded guard"
  design ethos (matches the house F-1/F-2 guard pattern, which *are* well grounded).
  **Recommend:** either (a) drop the new metrics-guard validation entirely (let ARM accept
  it, possibly as a no-op) — the AVM evidence suggests this is safe — or (b) if the team
  still wants to steer callers away from a likely-no-op, downgrade the wording (comment +
  error_message + README) to something honest ("no known Azure platform-metrics namespace
  exists at subscription scope; `metrics` here would have no effect") rather than an
  assertion of API rejection, and confirm with one real `terraform apply` against a test
  subscription before deciding whether to keep it as a hard block — `mock_provider` tests
  (as used in runs 10/11) cannot prove or disprove real ARM acceptance either way.

  **RESOLUTION (actioned in the amendment PR): took option (a) — dropped the hard
  metrics-guard validation entirely.** The comment/error_message/README claim of "Azure
  rejects metrics at subscription scope" was factually wrong (Microsoft's own AVM
  subscription-Activity-Log module defaults `metricCategories = AllMetrics` on the same
  2021-05-01-preview API). `metrics` docs (variables + README) now say honestly: "no
  platform-metrics namespace at subscription scope, so metrics have no effect — leave it
  empty" (guidance kept, false-rejection claim removed). Test 11 flipped from an
  `expect_failures` guard to `happy_subscription_scope_with_metrics` (subscription target +
  `AllMetrics` now PLANS, locking in that the module does not block Microsoft's default).
  A real `terraform apply` (not possible from this modules repo) would be the final proof of
  ARM acceptance, but the AVM evidence makes dropping the block the safe, grounded choice.
  **FIXED.**

### MINOR
- **A5-DS-2 (`variables.tf:86-93`, F-1 log_groups enum)** — pre-existing validator restricts
  `log_groups` to `["allLogs", "audit"]` for every entry, including the new subscription-scope
  ones. `allLogs` is confirmed valid at subscription scope (it's the AVM module's own default
  `logCategoriesAndGroups` value). Whether `audit` is a meaningful category-group for the
  Activity Log specifically (as opposed to resource logs) was not confirmed one way or the
  other via MS Learn — not blocking (tests correctly use `allLogs`), but flag for a future
  pass if a caller ever sets `log_groups = ["audit"]` on a subscription-scope target.

### COMPLIANT (verified)
- **`target_resource_id` genuinely accepts a bare subscription ID** — confirmed via
  `hashicorp/terraform-provider-azurerm` source: the schema `ValidateFunc` is
  `validation.Any(azure.ValidateResourceID, commonids.ValidateManagementGroupID)`;
  `azure.ValidateResourceID` wraps `ParseAzureResourceID` (`helpers/azure/resourceid.go`),
  which only requires an even path-segment count — `/subscriptions/<guid>` (2 segments)
  parses with no error, no `resourceGroups`/`providers` requirement. The resource then
  builds the REST call as `{target_resource_id}/providers/Microsoft.Insights/
  diagnosticSettings/{name}` — exactly the subscription-scope diagnostic-settings path. Not
  an invented pattern.
  Both regexes (`variables.tf:45-46`) are correctly anchored: the subscription branch is
  `^/subscriptions/<8-4-4-4-12 hex>$` (full-string anchor — rejects trailing garbage after a
  valid-looking GUID, rejects malformed GUIDs, doesn't accidentally swallow resource-scope
  IDs), the resource-scope branch is unchanged from before the amendment. No regression for
  existing resource-scoped callers.
- **New guard boolean logic is correct** (`variables.tf:54-59`) — `!is_subscription ||
  metrics_empty` is a correct implication: trivially true (no restriction) for any
  resource-scoped target regardless of metrics; only evaluates false (validation failure)
  for a bare-subscription target with non-empty `metrics`. Matches the task's requirement
  exactly — independent of the factual-premise concern in A5-DS-1 above.
- README's Activity Log category list (`Administrative, Security, ServiceHealth, Alert,
  Recommendation, Policy, Autoscale, ResourceHealth`) confirmed accurate and current per MS
  Learn `Get-AzEventCategory` / `az monitor activity-log list-categories` docs, which
  explicitly annotate these as "also supported diagnostic setting categories for
  subscription."
- README fabricated-source fix (an obsolete personal repository URL →
  the ADO `git::` coordinates) is the same pre-existing-leftover pattern already caught and
  fixed in `ConsumptionBudget` (A5-CB-1) — correct fix, consistent house pattern.
- No schema drift for `azurerm_monitor_diagnostic_setting` across 4.71.0 (prior repo
  verification) → 4.81.0 (pinned/installed) → 5.4.0 (latest, re-checked this pass, registry
  doc 13498532) — `name`/`target_resource_id` required args present, no deprecated/removed
  arguments used by the module (module doesn't author the deprecated `metric`/
  `retention_policy` blocks — the pre-existing `retention_policy` deprecation warning noted
  by the requester originates from the provider's own computed schema surfaced via
  `output.tf`'s `resources` passthrough, not from anything the module writes — confirmed
  unrelated to this amendment).
- azurerm pinned `~> 4.0` (4.81.0 installed) vs latest 5.4.0 — pre-existing repo-wide lag,
  unrelated to this amendment, no action required here.
- `main.tf`/`output.tf` untouched by this amendment; all 9 pre-existing test runs preserved
  ([0]-indexed unaffected); no naming/tags/lock/role_assignment composition gaps introduced
  (this module type has none, by design — diagnostic settings aren't taggable and attach to
  arbitrary existing resources, not something this amendment changed).

---

## EventGridSystemTopic — 2026-09-09

Reviewer: `module-reviewer`. **First review — new module** (unblocks Key Vault
SecretNearExpiry/CertificateNearExpiry/KeyNearExpiry notifications). Static: fmt clean,
validate Success, test 9/9. Verified vs the pinned azurerm 4.81.0 — both the registry docs
(`azurerm_eventgrid_system_topic` doc 13498013, `azurerm_eventgrid_system_topic_event_subscription`
doc 13498016) AND a local `terraform providers schema -json` pull (Terraform MCP always
resolves to the latest published docs — 5.4.0 — regardless of the pinned major; the schema
pull was needed to confirm what's actually installed) — plus MS Learn for every numeric
limit and the Key Vault event-type list. Verdict: **sound; deliberate design decisions
(hardcoded `topic_type`, webhook-only destination, 3-event default) are correct and
grounded — no action needed there. 3 MEDIUM + 2 LOW + 1 NIT, none blocking.**

### MEDIUM
- **A5-EGST-1 (`variables.tf:18-21`, `main.tf:19-32`) — naming validation doesn't cover
  the `event_subscription_name`-only-null case.** The `for_each` guard on `module.naming`
  (`main.tf:21`, `(var.name == null || var.event_subscription_name == null) ? ... `) is
  itself correct — it instantiates `../Naming` whenever *either* escape hatch is unset.
  But `var.name`'s validation (`variables.tf:18-21`) only requires the 4 naming components
  when `var.name` itself is null; it does not also require them when `var.name` is
  provided but `var.event_subscription_name` is left null. In that combination, Terraform
  will still instantiate `module.naming["this"]` and try to pass `null`
  `subscription_acronym`/`environment`/`region_code` into `../Naming`'s `nullable = false`
  variables (`Naming/variables.tf:17-48`, no defaults), producing an opaque
  "value must not be null" error from inside the Naming submodule instead of this module's
  own clear `error_message`. Fix: broaden the condition to
  `(var.name != null && var.event_subscription_name != null) || (subscription_acronym != null
  && environment != null && region_code != null && workload != null)`, or add a mirrored
  validation block on `var.event_subscription_name`.
- **A5-EGST-2 (`variables.tf:102-119`, `main.tf:49-55`) — `identity` variable description
  overstates what's wired.** The description says identity is "used for identity-based
  dead-letter / delivery," but `main.tf` only attaches `identity` to
  `azurerm_eventgrid_system_topic` — it never sets `delivery_identity` or
  `dead_letter_identity` on `azurerm_eventgrid_system_topic_event_subscription` (both exist
  as real block types in the pinned 4.81.0 schema). Per MS Learn ["Authenticate event
  delivery to event handlers"](https://learn.microsoft.com/azure/event-grid/security-authentication):
  without those blocks, Storage Blob dead-lettering authenticates via "Event Grid service
  principal credentials" (access key), not the topic's managed identity — so today,
  setting `var.identity` creates a system/user-assigned identity that is exposed via
  `identity_principal_id` but has **no effect** on delivery or dead-letter auth. Not a
  security hole (the access-key path already works), but the doc string over-promises a
  capability the module doesn't implement. Fix: either wire `dead_letter_identity`/
  `delivery_identity` dynamic blocks keyed off `var.identity`, or correct the description.
- **A5-EGST-3 (`variables.tf:12-29`) — `name`/`event_subscription_name` overrides have no
  ARM charset/length validation**, unlike the sibling manually-slugged module `ServiceBus`
  (`ServiceBus/variables.tf:21-25`, which validates its `name` override against
  `^[a-zA-Z][a-zA-Z0-9-]{4,48}[a-zA-Z0-9]$`). Per MS Learn ["Troubleshoot Azure Event Grid
  errors"](https://learn.microsoft.com/azure/event-grid/troubleshoot-errors) (custom topic
  names: 3-50 chars, alphanumeric + `-`, must not start with `Microsoft-`/`EventGrid-`/
  `System-`) and ["Event Grid subscription
  schema"](https://learn.microsoft.com/azure/event-grid/subscription-creation-schema)
  (event subscription names: 3-64 chars, `a-z`/`A-Z`/`0-9`/`-`), an out-of-range or
  invalid-charset override on either name is only caught by the Azure API at apply time,
  not by `terraform validate`/`plan`. Recommend adding matching regex validations.

### LOW
- **A5-EGST-4** the manually-built `egst-`/`evgs-` slug (no Azure/naming type exists for
  this resource, same situation as `ServiceBus`) has no length ceiling: `workload` alone
  allows up to 31 chars, so worst-case `egst-{acr:5}-{env:4}-{region:5}-{workload:31}` can
  reach ~53 chars — inside the 64-char event-subscription limit but potentially over a
  50-char system-topic ceiling (documented for the sibling custom-topic resource type;
  MS Learn doesn't give a system-topic-specific number, so treat this as a caution, not a
  confirmed defect). Not urgent — same gap exists in `ServiceBus`/`ApplicationInsights`.
- **A5-EGST-5** `output.tf`'s `metric_arm_resource_id` is valid against the pinned 4.81.0
  (confirmed present in the installed schema, alongside `metric_resource_id`), but the
  latest azurerm docs (5.4.0, doc 13498013) only document `metric_resource_id` —
  `metric_arm_resource_id` will need renaming at the eventual v5 migration, same family of
  change as `source_arm_resource_id` -> `source_resource_id` (which this module already
  correctly avoided). The `azurerm ~> 4.0` pin is the house-wide standard (CLAUDE.md), not
  a module-specific defect — noted for the future migration only, no action needed today.
  Latest provider per `get_latest_provider_version`: 5.4.0.

### NIT
- **A5-EGST-6** README "Usage" example pins `?ref=v0.3.0`, a plausible-but-unconfirmed
  future tag (repo versioning is a single global SemVer per CLAUDE.md); worth a glance at
  release time to make sure the ref matches whatever tag actually ships this module.

### Resolution (actioned in the creation PR)
- **A5-EGST-1 FIXED** — `var.name` validation broadened to
  `(name != null && event_subscription_name != null) || (all 4 naming components)`; a clear
  module-level error now replaces the opaque `../Naming` null error.
- **A5-EGST-2 FIXED (removed the half-feature)** — the inert `identity` variable/block and
  its `identity_principal_id` output were removed. This module is webhook-only; default
  access-key dead-lettering works without an identity, so an unwired identity was a footgun.
- **A5-EGST-3 FIXED** — added `^[a-zA-Z0-9-]{3,128}$` validation on `name` and
  `^[a-zA-Z0-9-]{3,64}$` on `event_subscription_name` (grounded in the MS Learn
  resource-name-rules EventGrid table: eventSubscriptions 3-64, alphanumerics + hyphens).
- **A5-EGST-5 ADDRESSED** — output switched `metric_arm_resource_id` → `metric_resource_id`
  (present in 4.81.0, v5-ready), matching the `source_resource_id` choice already made.
- **A5-EGST-4 (LOW) — no change, provably safe**: the naming-component regexes cap the
  derived `evgs-` name at `4+1+5+1+4+1+5+1+31 = 53` chars ≤ the 64 limit; explicit overrides
  are now length-validated (A5-EGST-3). **A5-EGST-6 (NIT)** — `?ref=v0.3.0` kept for
  consistency with sibling module READMEs (repo has 0 tags; consumers pin SHA/main).
- Re-tested after fixes: **10/10** (identity assertion replaced by a dead-letter assertion).

### COMPLIANT (verified)
- Every argument/nested-block used (`source_resource_id`, `topic_type`, `identity`/
  `identity_ids`/`type` on the topic; `webhook_endpoint.{url,max_events_per_batch,
  preferred_batch_size_in_kilobytes,active_directory_tenant_id,
  active_directory_app_id_or_uri}`, `subject_filter.{subject_begins_with,subject_ends_with,
  case_sensitive}`, `retry_policy.{max_delivery_attempts,event_time_to_live}`,
  `storage_blob_dead_letter_destination.{storage_account_id,storage_blob_container_name}`,
  `included_event_types`, `event_delivery_schema`, `advanced_filtering_on_arrays_enabled`
  on the subscription) matches the pinned 4.81.0 schema exactly — no deprecated, removed,
  or renamed arguments in use. `source_resource_id` (not the deprecated
  `source_arm_resource_id`) and webhook-only destination (no `action_group`/Azure-Monitor-
  Alert endpoint type exists on `azurerm_eventgrid_system_topic_event_subscription` in
  either the 4.81.0 installed schema's `block_types` or the 5.4.0 docs) are correct by
  design, as instructed.
- Numeric ranges all correct per MS Learn: `retry_policy.max_delivery_attempts` 1-30
  (default 30) and `event_time_to_live` 1-1440 minutes (default 1440) per ["Event Grid
  message delivery and retry"](https://learn.microsoft.com/azure/event-grid/delivery-and-retry#retry-policy);
  `webhook.max_events_per_batch` 1-5000 and `preferred_batch_size_in_kilobytes` 1-1024 per
  the same article's "Output batching" section.
- `included_event_types` default + validator list is the exact, complete 10-item
  `Microsoft.KeyVault.*` event set per MS Learn ["Azure Key Vault as Event Grid
  source"](https://learn.microsoft.com/azure/event-grid/event-schema-key-vault) — no
  missing or extra values.
- `key_vault_id` and `dead_letter.storage_account_id` ARM-ID regexes are correctly shaped
  (`/subscriptions/<guid>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<name>`
  and `.../Microsoft.Storage/storageAccounts/<name>`).
- Location/RG guidance ("must be the Key Vault's region/RG") is accurate per MS Learn
  ["System topics in Azure Event Grid" — Location and resource group for a system
  topic](https://learn.microsoft.com/azure/event-grid/system-topics#location-and-resource-group-for-a-system-topic):
  regional sources get a system topic in the same region AND (in general) the same
  resource group as the source.
- 4-file pattern, `../Naming` + `../ResourceLock` delegation, `lock`/`lock_ids` shape, and
  `tags = var.tags` passthrough all match house convention and sibling modules
  (`ServiceBus`'s lock wiring is byte-for-byte the same pattern).
- Test suite (9 runs, `mock_provider "azurerm"`, plan-time) covers derived/overridden
  naming, KV topic type, default event set, full-config wiring, optional lock, and 5
  distinct validator-failure paths — solid coverage for a first version, though it doesn't
  yet exercise A5-EGST-1's edge case (no test to catch it, since no validation exists yet).


## FoundryProjectCapabilityHost - 2026-12-10

Scope: new Basic Agents project capability-host leaf on base
9fb4a51221cd3867c277e0a754ec0124d495630a. Existing modules and consumers unchanged.
Independent architecture and module reviews found no blocking source defect.
The only managed resource is azapi_resource.this with project_id, explicit name
and the requested Microsoft.CognitiveServices/accounts/projects/capabilityHosts
2026-09-01 contract. No account, data store, network, identity or RBAC ownership
is introduced. Terraform prevent_destroy is retained with its documented limits.

| Finding | Severity | Evidence and impact | Resolution |
| --- | --- | --- | --- |
| FOUNDRY-HOST-F1 | MINOR | AzAPI 2.14.0 ImportState/flattenBody/GetWriteOnly filters capabilityHostKind because the exact-version embedded schema omits it. An import can therefore propose the field and an initial PUT; disabling validation does not disable the import filter. | README explicitly describes this mechanism and prohibits assuming no-op import. Consumer must compare actual ARM settings and the complete plan before any write; leaving an existing host Microsoft-managed remains supported by not instantiating the module. |

Schema evidence: the exact 2026-09-01 type exists in AzAPI 2.14.0, but the
published and embedded ProjectCapabilityHostProperties omit capabilityHostKind.
Microsoft's private Basic example supplies Agents on 2025-04-01-preview, not on
this requested version. A resource-only schema exception plus an exact-body test
implements the requested contract without claiming that source/schema or consumer
What-If establishes successful PUT behavior. API and provider are not upgraded.

Validation executed: Terraform 1.12.2 fmt/init-backend-false/validate; 27 mocked
Terraform tests passed, including one creation, one unchanged plan, name/parent
validation and an unknown parent ID. Native validate-only probes reproduce the
omitted-field rejection, accept the exception and accept an empty-properties
schema control. Three isolated mocked negative checks confirm required null-input
rejection and prevent_destroy blocking an explicit replacement in the tested run.
TFLint 0.64.0 and Terragrunt 0.99.5 example formatting passed. No credentials,
production state, unmocked plan/apply, live import or Azure deployment were used.

Verdict: reviewed source contract; F1 documentation resolved. Consumer acceptance
must verify singleton inventory, account-host prerequisite, target PUT/Succeeded,
explicit import when desired, actual idempotence and agent/Toolbox/APIM behavior.
The module is a testable configuration difference, not an established MCP fix.
References and the read-only verification procedure are maintained in the module
README; delivery PR records the remote CI results and published commit.

## GrafanaDashboards provider v5 (PR 641) - 2026-12-17

Reviewed Renovate revision `b220e24` against `main` at `ff433e9`.
The module tree on main is unchanged since the PR merge base. The only change
in the PR is `modules/GrafanaDashboards/version.tf:6`, from `~> 4.47` to
`~> 5.0`. No other Terraform module in this repository calls GrafanaDashboards
or declares the Grafana provider.

| Finding | Severity | Evidence and impact | Proposed correction |
| --- | --- | --- | --- |
| GD-V5-001 | MEDIUM | At `b220e24`, `modules/GrafanaDashboards/README.md:6` still required `~> 4.47`. A root module following that instruction had no matching provider version when used with the PR. Lines 58 and 70 also cited the previous major. | Document the v5 requirement and import format, and update the versioned link. Tell callers to align their root constraint, refresh and review their provider lockfile, and inspect the plan. Include the discontinued v4 compatibility in the release notes for the adopting version. |

With the CI version of Terraform (1.12.2), formatting, backend-disabled init,
validate and all 12 mocked plan tests passed independently with Grafana 4.57.0
and 5.3.0. Resource changes and output changes matched for every test.
The two provider binaries expose identical structural resource schemas for
`grafana_dashboard` (schema version 1) and `grafana_folder` (schema version 0).
Both still support `orgID:uid` imports. No state-address change or new server
requirement was identified for these resources. Live refresh, import and apply
against a Grafana instance were outside the review.

The v5.0 protocol minimum is satisfied by Terraform 1.12.2. The receiver changes
affect alerting resources outside this module. At review time, the three
successful PR checks had tested an earlier main commit.

GD-V5-001 was resolved after PR 641 merged at `40f9be9`. The module README
now documents the 5.x constraint, root lockfile update, plan review and the
v5 import format for both resources.

PR 641 · Terraform CI 3067 · [Grafana provider v5.0 changes](https://github.com/grafana/terraform-provider-grafana/releases/tag/v5.0.0) · [Dashboard imports](https://github.com/grafana/terraform-provider-grafana/blob/v5.3.0/docs/resources/dashboard.md#import) · [Folder imports](https://github.com/grafana/terraform-provider-grafana/blob/v5.3.0/docs/resources/folder.md#import)
