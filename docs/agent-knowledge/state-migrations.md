# State and upgrade decisions

Checked 2026-11-05 against Terraform 1.12.2, official documentation and the linked source. Prepare migrations here; execute them only in the explicitly authorized downstream configuration and workspace.

## Separate three changes

| Change | Required analysis |
| --- | --- |
| Input/output name, shape or default | Identify callers and effects; a variable rename alone does not rename a state address. |
| Terraform resource/module address | Compare exact old/new addresses, keys and remote identity; prefer a valid declarative move. |
| Provider/API/property or ownership | Inspect provider, plan action and lifecycle: update, replacement, detachment and transfer are different operations. |

## Moved blocks support collections

Terraform supports whole-resource collection moves retaining instance keys, and explicit instance moves. [NetworkStack](../../modules/NetworkStack/main.tf) contains collection and indexed moves; [Ampls](../../modules/Ampls/main.tf) moves a singleton endpoint into an explicitly keyed child resource.

A flat resource collection does not automatically become a collection of child modules with arbitrary new keys. Account for every module-instance index in the destination. `moved` declarations are static mappings, not loops over caller data. [ResourceGroup's note](../../modules/ResourceGroup/README.md#breaking-changes) explains its specific missing module-instance mapping.

Keep historical move chains for supported upgrade paths. Removing them can break consumers that skipped intermediate releases.

Source: [module refactoring](https://developer.hashicorp.com/terraform/language/modules/develop/refactoring). A Terraform 1.12.2 test seeded two mocked objects and verified that a collection move into a child retained both IDs.

## Detachment is not transfer

`removed` with `lifecycle { destroy = false }` forgets selected objects without deleting them. It does not import them into a new owner. [AksStack](../../modules/AksStack/README.md#breaking-changes-v0266) documents its RG ownership transition.

Identify every object under the old address, including child-created roles and locks, and its intended destination. Record exact old/new paths, keys, backend, workspace and remote IDs in the downstream plan. Prevent concurrent applies during transfer, preserve a recoverable state snapshot through that environment's controls, and review the resulting plan.

Use supported declarative transfer/import when appropriate. Manual `state mv`, `state rm` or import requires the same verified mapping; never execute a placeholder recipe blindly. Two states must not retain management of the same object.

Sources: [state refactoring](https://developer.hashicorp.com/terraform/language/state/refactor) and [state mv](https://developer.hashicorp.com/terraform/cli/commands/state/mv).

## Version-specific provider evidence

A schema listing is not a complete account of replacement behavior. Check provider plan modifiers, migration support and the actual consumer plan.

Do not classify every AzAPI API-version suffix change as ForceNew. In [AzAPI 2.13.0 source](https://github.com/Azure/terraform-provider-azapi/blob/v2.13.0/internal/services/azapi_resource.go), top-level `type` has no unconditional replacement modifier; the provider includes API-version change handling. This neither guarantees a no-op nor rules out replacement caused by other changes. [NetworkStack's historical notes](../../modules/NetworkStack/README.md) require a plan-based decision instead of automatic state removal.

Report selected Terraform/provider versions, old/new module refs, changed addresses/properties, expected remote identity, plan evidence and unresolved items. Mocked address tests cannot prove Azure API acceptance or application availability.
