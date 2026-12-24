# A4 - Data, storage and cryptography

## ManagedHsmKeys - 2026-12-16

- Base: `c40445def09628ba775e1be2cf1b578f78cd873c`, branch `codex/managed-hsm-keys`.
- Scope: new module, provider contract, offline tests, example and adoption guide.
  No existing module, provider constraint, consumer or Azure resource changed.
- Evidence: Terraform 1.12.2; resolved AzureRM **4.80.0** schema and versioned
  resource source; Microsoft Power Platform RSA-HSM and Key Vault identifier docs.
- Review: focused independent `module-reviewer`, report only; parent owns this
  record and the fixes. Verdict: **COMPLIANT within reviewed source/contract
  scope**. Real key adoption remains a consumer acceptance check.

| Finding | Severity | Location / evidence | Impact and resolution |
| --- | --- | --- | --- |
| HSMKEY-F1 | MINOR | `modules/ManagedHsmKeys/README.md`, adoption limitations; AzureRM 4.80.0 `key_vault_managed_hardware_security_module_key_resource.go` CustomizeDiff | An existing nonempty `not_before_date` would be removed by omitted configuration, forcing replacement. Resolved: explicitly document that the destruction guard blocks adoption in this case and require a separate contract extension, never a key replacement. |
| HSMKEY-F2 | MINOR | Same README, enabled-state limitation; 4.80.0 schema and Update request | `enabled` is absent from Terraform schema/readback but an update sets it true. Resolved: require independent consumer verification of enabled state; do not imply a no-op Terraform plan proves it. |

Verified contracts: required case-preserving ARM HSM ID compatible with
ManagedHsmRoleAssignments; empty-default map and stable `this[map-key]`
addresses; explicit names unique ignoring case; RSA-HSM 2048/3072; deterministic
requested operations; explicit canonical UTC expiry; `prevent_destroy`; output
`id` is versionless and `versioned_id` versioned. No provider/backend blocks,
HSM lifecycle, network or RBAC ownership is introduced. No relative-source
consumers exist yet.

Validation executed locally:

- PASS: backend-disabled init locked to AzureRM 4.80.0, provider schema inspection,
  recursive Terraform format, validate, Terragrunt example format, TFLint with
  repository configuration and its tracked synthetic fixture, `git diff --check`.
- PASS: **30 plan-only Terraform tests**, all infrastructure providers mocked.
- PASS: `tests/check_contract.py` checks zero/two resource plans and identical
  resource attributes when operation order changes. Separate scratch mock apply
  produces two no-ops on the second plan; removing either key is blocked by
  `prevent_destroy`. The intentional guard/teardown failures refer only to mock
  bindings and are asserted by the checker. No production state was read.
- NOT APPLICABLE: management graph checker reports no graph contract for this
  independent primitive. No existing composition is modified.
- Azure import/refresh, global existing-name inventory, enabled state, real
  before/after versioned URIs and a zero-change adoption plan: **not run**.
  Platform owns these checks with existing network and local HSM permissions.

Limits retained explicitly: 4.80.0 reads and updates the latest key version;
fixed expiry can be reapplied after external rotation. The guard cannot protect
resources after removal of the entire declaration or out-of-band deletion.
Versionless import and same-state versus cross-state ownership transfer are
documented without running migration operations.
