# Terraform test decisions

Checked 2026-11-05 with Terraform **1.12.2**, matching [CI](../../pipelines/ci-modules.yml). Use the target module's current checker and working directory from [agent workflows](../agent-workflows.md).

## Isolate providers before running

A test defaults to apply unless its run selects `command = plan`. A plan can still read data through real providers. Inspect the provider graph, aliases, explicit child mappings, overrides and helper scripts.

Mocking one provider does **not** automatically mock every provider used by a child. A child may inherit the matching mock configuration; a different provider or alias needs separate review. Keep remote APIs and side-effecting helpers out of library tests.

Use synthetic data with the right shape. [AksStack tests](../../modules/AksStack/tests/basic.tftest.hcl) override client-configuration data at the root and inside AKS and vault children. [AlzManagement tests](../../modules/AlzManagement/tests/basic.tftest.hcl) override the existing resource-group lookup. Follow the actual address, including any instance key.

Sources: [Terraform 1.12 tests](https://developer.hashicorp.com/terraform/language/v1.12.x/tests) and [mocking](https://developer.hashicorp.com/terraform/language/v1.12.x/tests/mocking).

## Assert the right value

- Assert configured names, settings and known keys during plan. Outputs are testable when their values are known; output assertions are not universally forbidden.
- Computed IDs normally remain unknown during plan with default mock timing. If an ID matters, supply `override_resource` with `override_during = plan`; otherwise assert the configured contract.
- Overriding child outputs isolates the caller but does not test child internals. Include child coverage where the integration matters.
- Generated strings may not satisfy UUID, ARM-ID, JSON or password constraints in surrounding configuration. Supply deterministic synthetic data for values the test uses.
- Compare sets as sets or check membership; do not assume provider collections preserve list order.

## Null and failure semantics

| Case | Expected behavior |
| --- | --- |
| `nullable = false`, no default, valid value supplied | Valid required input |
| Same declaration, value omitted | Missing-input error, not a custom validation failure |
| `nullable = false`, non-null default, explicit null | Default is used |
| `nullable = true`, default null | Expressions must support a possible null |
| `coalesce(null, "")` | Function error: no nonempty value |

`expect_failures` targets custom conditions, not missing variables, wrong types or arbitrary provider errors. A regex test does not prove an XOR condition is covered. Use validly typed input that reaches the intended condition, or report the coverage gap.

Sources: [expected failures](https://developer.hashicorp.com/terraform/language/v1.12.x/tests#expecting-failures), [variables](https://developer.hashicorp.com/terraform/language/v1.12.x/values/variables) and [coalesce](https://developer.hashicorp.com/terraform/language/functions/coalesce).

## Fixtures and optional modules

Use supported test `variables` blocks and run-specific overrides. A top-level `locals` block is not accepted in a Terraform 1.12 test file; consult the versioned syntax rather than a hand-maintained list of permitted blocks.

When an optional module has zero instances, test explicit-name and generated-name paths separately. Guard access to missing instances where it is needed. Diagnose the failing reference; do not treat every split local expression as a bug or mandatory refactor.

Local probes covered required/default-null inputs, `coalesce`, known plan values, computed-ID diagnostics, plan overrides and unsupported test-local syntax. These establish language behavior, not real provider acceptance.
