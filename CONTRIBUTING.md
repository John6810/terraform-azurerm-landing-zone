# Contributing

Thank you for your interest in contributing to this project!

## Getting Started

For Codex-assisted work, read [AGENTS.md](AGENTS.md) and [agent workflows](docs/agent-workflows.md). Azure module design decisions follow [the architecture guide](docs/azure-module-architecture.md).

1. Fork the repository
2. Clone your fork locally
3. Create a feature branch: `git checkout -b feature/my-module-improvement`
4. Make your changes
5. Submit a pull request

## Module Structure

The conventional module structure is below; justified topic-specific files and provider-only helpers may differ:

```
modules/{ModuleName}/
├── version.tf      # Required providers and versions
├── variables.tf    # Input variables with descriptions and types
├── main.tf         # Resource definitions
└── output.tf       # Output values
```

### Naming logic

Use the current [`Naming`](modules/Naming/) module through a relative sibling source when its contract fits. It wraps `Azure/naming/azurerm`; inspect its supported resource types and the existing caller before adding custom naming logic.

Preserve explicit-name overrides, stable names and state addresses. Some modules require explicit names or manage subscription-scoped objects and do not need the standard naming inputs. Do not impose a naming refactor on an unrelated fix.

## Testing

Modules may carry tests under `modules/<Module>/tests/*.tftest.hcl`. The [`CI Modules`](pipelines/ci-modules.yml) Azure DevOps pipeline selects either a module-specific checker or `terraform test`; follow that selection and working directory.

Inspect test helpers and every infrastructure provider/alias before running tests. Tests must be isolated from real Azure; an apply phase is acceptable only with the relevant providers mocked or safely overridden. Backend-disabled initialization still downloads dependencies and writes a local cache. Mock tests validate contracts, not live deployment readiness.

The minimum useful test surface for a new or refactored module:

- A smoke test with minimum valid inputs that checks the module's core contract (including naming where applicable)
- One `expect_failures` test per non-trivial validator (e.g. name length, enum values, cross-field constraints)

See [`KeyVault/tests/`](modules/KeyVault/tests/) and the target module's current tests for examples. Adapt checks to the actual contract, including legitimate unknown values and affected compositions.

Use the [maintained test reference](docs/agent-knowledge/terraform-tests.md) for mock timing, null inputs and expected failures. For address or ownership changes, follow [state-migration guidance](docs/agent-knowledge/state-migrations.md) and document reusable address patterns in the module README. Keep the actual consumer-specific mapping in its environment repository.

## Documentation and example data

Use fictional names, synthetic GUIDs, reserved domains such as `example.com` and
representative private address ranges in documentation, examples and tests.
Private ranges alone do not make a real address plan anonymous: do not copy
deployed values or inventories into the library. Azure service endpoint suffixes
and published built-in role, policy and application IDs may remain unchanged.
Keep fixture inputs and expected results consistent when replacing example data.

Target-specific deployment reports, tenant/subscription IDs, domains and state
mappings belong in the consumer repository. Document module behavior and
compatibility here without presenting past deployments as current evidence.
Keep input tables truthful; an environment-specific active default needs an
explicitly scoped compatibility change, not a documentation cleanup.

## Drift lint (composition strategy)

The existing [drift checker](scripts/check-drift.sh) compares selected orchestrator resource blocks with canonical primitives. Inspect the current implementations before propagating a change: ownership and composition may have evolved since the comparison was introduced.

`scripts/check-drift.sh` diffs the inline copies against their canonical counterparts and emits CI warnings on any divergence. Run via the [`Drift Lint`](pipelines/drift-lint.yml) Azure DevOps pipeline on every PR that touches one of the relevant files. **When you update a canonical module, propagate the change to the orchestrator inline copies — or document the intentional divergence in a comment.**

## Code Standards

- **Terraform version:** >= 1.12.0; check the target module's requirement and CI's selected version
- **AzureRM provider:** ~> 4.0
- Run `terraform fmt -recursive` before committing
- Run `terraform validate` on your module
- All variables must have `description` and explicit `type`
- All outputs must have `description`

### Role assignment shapes

Two canonical shapes exist for `role_assignments` / `identity_role_assignments`. Pick the one matching the module's RBAC pattern:

**Shape A — principal_id-based** (the module's primary resource is the *receiver* of the role; principal is external).

Used by: `KeyVault`, `KeyVaultStack`, `ContainerRegistry`, `StorageAccount`, `ResourceGroup`.

```hcl
type = map(object({
  role_definition_id_or_name             = string
  principal_id                           = string
  principal_type                         = optional(string)            # User | Group | ServicePrincipal
  condition                              = optional(string)
  condition_version                      = optional(string)
  description                            = optional(string)
  skip_service_principal_aad_check       = optional(bool, false)
  delegated_managed_identity_resource_id = optional(string)
}))
```

**Shape B — scope-based** (the module's primary resource is a *managed identity*; the MI is the principal, caller specifies target scopes).

Used by: `ManagedIdentity`, `Grafana` (`identity_role_assignments`).

```hcl
type = map(object({
  role_definition_id_or_name             = string
  scope                                  = string
  condition                              = optional(string)
  condition_version                      = optional(string)
  description                            = optional(string)
  skip_service_principal_aad_check       = optional(bool, false)
  delegated_managed_identity_resource_id = optional(string)
}))
# principal_id is hardcoded in main.tf to the MI's principal_id
# principal_type is hardcoded to "ServicePrincipal" (MIs are SPNs)
```

Both shapes carry the same 5 optional fields; `principal_type` is only relevant in Shape A (Shape B's principal is by construction always a managed identity / SP). Do not invent a third shape — extend Shape A or B as needed.

`RbacAssignments` is a special bulk-assignment module with its own `group_assignments` / `identity_assignments` split (resolves principals by display_name vs object_id) and is not subject to this convention.

## Commit Messages

Use [Conventional Commits](https://www.conventionalcommits.org/):

```
feat(Aks): add support for confidential nodes
fix(KeyVault): correct soft delete retention default
docs(PaloCluster): add HA deployment example
```

## Releasing

Modules are released individually via Git tags:

```
{ModuleName}/v{MAJOR}.{MINOR}.{PATCH}
```

Example: `Aks/v1.2.0`, `KeyVault/v2.0.1`

Only maintainers can create release tags.

## Questions?

Open an issue for discussion before starting large changes.
