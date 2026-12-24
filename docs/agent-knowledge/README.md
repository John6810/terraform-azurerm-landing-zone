# Maintained engineering references

Read only the reference relevant to the task:

| Reference | When to read it |
| --- | --- |
| [Terraform tests](terraform-tests.md) | Mocks, computed values, null inputs and expected failures |
| [Composition contracts](composition-contracts.md) | Child-module interfaces, stable keys, naming and sensitive outputs |
| [State migrations](state-migrations.md) | Address changes, ownership transfer and provider upgrades |

Checked on **2026-11-05** against repository source at `07e563c67387f920b4e4e800ae944ed3098ca639`, the linked module contracts/tests and official documentation. These are scoped engineering references, not a cache of Azure limits or provider schemas.

Language checks used the CI version, **Terraform 1.12.2**, in isolated temporary fixtures: eight successful test runs and three deliberately failing cases whose diagnostics were verified. Fixtures used expressions and the mocked built-in Terraform provider only. No Azure resources, credentials or consumer state were used; this does not certify the module suites or a deployment.

## Maintenance

Keep a lesson here only when it is reusable and affects an engineering decision. Link its source and concrete repository example. Put module-specific behavior, prerequisites and upgrade instructions in that module's README/CONTRACT and meaningful regression tests.

Recheck when the CI Terraform version, relevant provider or example contract changes. Resolve schemas on demand for the selected version; do not maintain another hand-copied schema catalogue or supposedly latest AVM version table.

## Historical material

The previous 49 notes were retired: 35 release/fix diaries, nine troubleshooting notes, three provider/pattern snapshots and two indexes. Useful lessons are consolidated above; old finding statuses and unverified universal rules are not carried forward.

Their originals remain in Git at `07e563c67387f920b4e4e800ae944ed3098ca639:.claude/agent-memory/`. Consult that revision only for historical investigation, not as current operating instructions.
