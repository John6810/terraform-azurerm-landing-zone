# Composition contracts

Checked against repository source on 2026-11-05. Read the child's inputs, outputs, tests and ownership before composing it; field names and collection keys are part of the interface.

## Concrete contracts

| Concern | Current evidence | Consequence |
| --- | --- | --- |
| Locks | [ResourceLock outputs](../../modules/ResourceLock/output.tf) | `ids` and `resources` are maps. A caller using key `this` reads `ids["this"]`; there is no universal scalar `id`. |
| Private endpoints | [Outputs](../../modules/PrivateEndpoint/output.tf), [README](../../modules/PrivateEndpoint/README.md) | Outputs retain endpoint keys. DNS-group output covers Terraform-owned groups, not every policy/legacy endpoint. |
| RBAC | [RoleAssignment inputs](../../modules/RoleAssignment/variables.tf), [ResourceGroup](../../modules/ResourceGroup/main.tf) | Inspect flat arguments, iteration and composite keys; single-grant and bulk-resolver interfaces differ. |
| Naming | [README](../../modules/Naming/README.md), [tests](../../modules/Naming/tests/basic.tftest.hcl) | Recheck the pinned upstream key and truncation behavior. Preserve explicit names and compatibility prefixes. |
| Ownership | [WafStack](../../modules/WafStack/README.md), [SubscriptionFeatures](../../modules/SubscriptionFeatures/README.md) | Regional composition and subscription registration have separate owners/lifecycles. |
| Bootstrap | [ArgoCDBootstrap](../../modules/ArgoCDBootstrap/README.md) | CRD availability at plan time is a prerequisite; a dependency edge alone cannot supply a missing schema. |

These examples do not require every module to have naming, tags, locks or an RG. Discover current consumers; do not recreate a removed sibling from an old synchronization note.

## Stable keys and unknowns

Resource/module `for_each` keys must be known before remote operations and cannot be sensitive. Prefer explicit caller keys over computed IDs. Preserve keys across upgrades even when display names change.

Map keys can be known while values are not. Test that valid unknown IDs flow through composition without controlling instance existence. Adding an output does not make its value known earlier.

Source: [for_each](https://developer.hashicorp.com/terraform/language/meta-arguments/for_each).

## Sensitive values

`nonsensitive()` removes the sensitive marking from its result; a declassified map's payload is not automatically protected. If keys are explicitly nonsecret, derive and declassify **only the key set**, then obtain values from the original sensitive map. If keys are secret, redesign public instance identifiers.

Review sensitivity through child outputs and expressions, not only schema flags. Mark secret-bearing outputs accordingly. Prefer a smaller output contract for new interfaces when sufficient; existing consumers need a compatibility plan before outputs change.

Sources: [nonsensitive](https://developer.hashicorp.com/terraform/language/functions/nonsensitive) and [sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data). Terraform 1.12.2 probes verified that the original synthetic map remains sensitive while its declassified copy does not.

## Keep decisions near their owner

Preserve names, DNS ownership, policy/controller-managed fields and state addresses when introducing a shared module or AVM dependency. Compare capability and lifecycle, not just resource type.

[AksStack](../../modules/AksStack/README.md) documents child test prerequisites; [AlzArchitecture](../../modules/AlzArchitecture/README.md) documents library-key assumptions. Keep such details there and link them instead of duplicating them. Use [state-migration guidance](state-migrations.md) when ownership or addresses change.
