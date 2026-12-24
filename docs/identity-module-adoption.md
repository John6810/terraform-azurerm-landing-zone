# Identity module adoption

This guide covers reusable identity composition contracts. Keep real domains,
tenant IDs, resource inventories, state addresses and deployment reports in the
consumer repository. Library examples and fixtures use synthetic data.

## Domain Services

[`DomainServices`](../modules/DomainServices/README.md) exposes optional LDAP
signing and channel-binding settings. Review client compatibility before opting
in. A null setting stops managing the property; it does not restore a previous
value. Use the module's documented canonical resource ID when composing ARM
resources rather than assuming every provider ID has the same format.

## Managed HSM identities and access

[`ManagedHsmStack`](../modules/ManagedHsmStack/README.md) separates creation of
the backup identity from the opt-in management of its HSM attachment. Inspect
`enable_backup_identity` and `manage_backup_identity_attachment` together.
The attachment is an ARM operation; it does not activate an HSM, execute a
backup, manage keys or grant local HSM permissions.

When adopting an existing attachment, preserve other identities and the exact
spelling of the existing identity dictionary key. ARM resource IDs can compare
case-insensitively while JSON map keys remain case-sensitive. Avoid concurrent
identity writers and verify the merged result in the consumer's authorized plan
and acceptance checks. Removing the update tracker does not detach the identity.

[`ManagedHsmRoleAssignments`](../modules/ManagedHsmRoleAssignments/README.md)
can own local HSM assignments separately. Preserve assignment names, map keys,
ID casing, principal IDs, role IDs and scopes during migration. There must be
one state owner per assignment. Local HSM RBAC and access to the activated
data-plane endpoint are prerequisites; Azure RBAC on the ARM resource alone
does not supply those permissions.

## Storage resource-instance access

[`StorageAccount`](../modules/StorageAccount/README.md) and
[`StorageAccountStack`](../modules/StorageAccountStack/README.md) accept
`network_rules.private_link_access` entries containing `endpoint_resource_id`
and optional `endpoint_tenant_id`. These inputs describe access rules; they do
not create the referenced service or grant it RBAC.

Declare every intended resource-instance rule in the consuming configuration.
Check the tenant explicitly when adopting an existing rule and preserve the
consumer's other network, Queue and retention settings. Test fixtures demonstrate
forwarding without providing identifiers for a real target.

## Verify before adoption

Read each module's README, current provider constraints and offline tests at the
chosen revision. Provider-mocked tests verify configured bodies and composition,
not live ARM merge behavior or a no-change deployment. Recheck relevant provider
semantics when updating the lockfile.

Prepare migrations using the [state migration reference](agent-knowledge/state-migrations.md).
A `moved` block applies within one state and cannot transfer ownership between
independent states. Keep target-specific plans and operational evidence in the
consumer repository.
