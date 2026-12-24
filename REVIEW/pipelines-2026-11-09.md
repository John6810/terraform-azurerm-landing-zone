# Pipeline review — 2026-11-09

Revision: `a44d5dfaf068c174a22e6e92840b72eeabbb64b5` (`main`, local checkout).
Scope: all eight pipelines, the shared Terraform installer, their orchestration
helpers and relevant scanner configuration. The current catalogue contains
100 module directories, each with `main.tf`.

Initial verdict: **changes recommended — 4 IMPORTANT and 3 MINOR findings**.
All findings were **OPEN** at review time. Severity follows the repository review rubric:
IMPORTANT denotes material coverage/outcome defects; MINOR denotes bounded
reporting/reliability defects. This tooling review is outside the A1–A5 module
domains. It does not certify all module tests or an Azure deployment.

## Remediation — 2026-11-09

This section records the initial local remediation. The later delivery and
policy-activation sections supersede its operational status; original findings
and evidence are retained as history.

The user authorized implementation after the review. All seven source findings
have been addressed locally; no commit, push, remote policy change or pipeline
run was performed. The original findings and evidence below remain historical.

| Finding | Current status | Resolution |
| --- | --- | --- |
| PIPE-001 | FIXED LOCALLY | `scripts/ci_modules.py` parses HCL module calls and selects reverse transitive consumers, including callers of deleted modules. WAF composition coverage is retained. |
| PIPE-002 | SOURCE FIXED; LIVE POLICY FILTERS REQUIRE UPDATE | Shared pipeline/script changes select the full catalogue; orchestration regressions run in the detect job; management graph assertions run after existing module validation/tests. Target fetch errors stop detection. Live verification subsequently confirmed that ADO policy 7 still excludes pipeline/helper changes. No remote policy was changed. |
| PIPE-003 | RETIRED AT USER REQUEST | The initial local launch fix was superseded by removal of the obsolete AVD image-build pipeline, its test and active documentation references. Original review evidence is retained below. |
| PIPE-004 | FIXED LOCALLY | ARM collection follows same-origin continuation URLs and rejects partial/malformed/cyclic results. Advisor reports incomplete coverage and totals from completed subscription scans. |
| PIPE-005 | FIXED LOCALLY | Obsolete body comparisons are replaced by parsed composition/ownership contracts. Current source produces zero false findings. |
| PIPE-006 | FIXED LOCALLY | Composition warnings and groups use Azure Pipelines logging commands. Advisory and strict modes are tested separately. |
| PIPE-007 | FIXED LOCALLY | Checkout explicitly fetches tags. Metadata validates a stable global release tag against HEAD and chooses the highest lower reachable stable global version. |

Architecture decisions and adoption steps are in
[pipeline validation and reliability](../pipelines/validation.md).
Existing pipeline setup documentation, schedules, scanner baselines and
Renovate/mirror behavior are preserved. The obsolete root Terraform job and
root documentation artifact were removed because this repository has no root
module. No module implementation or public Terraform interface changed.

Validation after initial remediation (before AVD pipeline retirement):

- **PASSED:** 23 offline regression tests via
  `python -m unittest discover -s scripts/tests -v`.
- **PASSED:** all nine pipeline/template YAML files parse; all embedded Bash
  blocks pass `bash -n`; changed/new Python files parse; `git diff --check`.
- **PASSED:** strict composition check on the actual checkout: zero findings.
- **PASSED:** actual `PrivateEndpoint` selection expands to 15 modules including
  the historical WAF gate; a shared connectivity-checker edit selects all 100.
- **PASSED:** rejected AVD launches, incomplete continuation pages, missing or
  invalid release refs, dependency deletion/cycles, and missing management graph
  prerequisites are exercised with synthetic failures.
- **NOT RUN:** full provider-dependent Terraform/scanner suites and ADO server
  compilation/executions. Module source was unchanged; these local tests do not
  claim live Azure readiness or activate an ADO branch policy.

Remediation tools: Python 3.14.10, Git Bash 5.3.15, PyYAML 6.0.3 and
python-hcl2 8.1.4. The parser version was checked against the current module
syntax. Parser uncertainty falls back to a full matrix instead of silently
omitting consumers. Dependencies for local verification were installed only in
an external temporary directory; CI installs the declared requirements.

## Findings

### Live Azure DevOps verification — 2026-11-09 10:53 UTC

Authenticated access now succeeds. This supersedes the earlier inability to
inspect ADO, without changing the historical local test results. All remote
operations in this follow-up were reads; no build, PR, commit or policy change
was created.

**Branch policies on `main`, repository Modules:**

| Policy | Observed configuration | Assessment |
| --- | --- | --- |
| 7 — CI Modules (definition 2) | Enabled, blocking, automatic (`manualQueueOnly=false`); filters: `modules/*.tf`, `modules/*/tests/*.tftest.hcl`, `*.tf`, `examples/*.tf`; `queueOnSourceUpdateOnly=true`, `validDuration=720` minutes | Required/automatic is confirmed. The filters still omit `pipelines/` and `scripts/`, so PIPE-002 is not operationally closed. Expiration is not the recommended immediate target-update configuration. |
| 8 — Drift Lint (definition 3) | Enabled, optional, automatic; seven legacy file-specific filters | Advisory intent is preserved, but new `check_composition.py` changes are not in its filters. |
| 11 — IaC Security Scan (definition 9) | Enabled, optional, automatic; Terraform, `.checkov.yaml`, `.checkov.baseline`, `.tflint.hcl` filters | Confirmed advisory at merge: a failed security build does not itself prevent completion. Pipeline/helper changes are not covered by these filters. |

Source: Azure DevOps policy configurations recorded for this review.
For blocking security regressions, make the security policy required only with
an explicit governance decision and after resolving incomplete scan coverage.
Do not erase the accepted baseline to obtain a green result.

**Actual PR validation:** PR 551 on 2026-11-05 has successful
CI build 1662
and security build 1663,
both against merge commit `54edf1777d4738c297b2c8ce44aade82cf90eaf2`.
Checkout, Terraform 1.12.2 installation, init and validation succeeded for
ApplicationGateway, ApplicationGatewayManaged, KeyVaultStack and WafStack.
ApplicationGateway has 13 passing tests; KeyVaultStack has 5; the two WAF
composition/native gates passed. This proves the existing checkout permissions
and tested execution path, not the new local explicit-fetch/parser/graph path.
The definitions declare collection-level job authorization scope; effective
organization/project overrides were not audited.

**Latest full sweep:**
CI build 1782
finished **failed** on 2026-11-09 at 07:24 UTC, on
`a44d5dfaf068c174a22e6e92840b72eeabbb64b5`. There were 98 successful jobs
(detection plus 97 module jobs) and three failed module jobs:

| Module | Failed step / log | Observed cause |
| --- | --- | --- |
| AksStack | Terraform Init, log 54 | GitHub 504 while retrieving AzAPI 2.13.0 authentication checksums. |
| AlzArchitecture | Terraform Init, log 74 | GitHub 504 while retrieving ALZ 0.22.1, AzAPI 2.13.0 and ModTM 0.4.0 provider assets/signatures. |
| Ampls | Terraform Init, log 85 | GitHub 504 while retrieving the AzAPI 2.13.0 signature. |

These are upstream download failures observed before module validation, not
evidence of an Azure authorization failure or Terraform schema defect. A
bounded init retry could improve resilience; the three modules still require
a successful execution before a fully green sweep can be claimed.

**Local changes remain untested in ADO:** live `main` still resolves to
`a44d5dfaf068c174a22e6e92840b72eeabbb64b5`, and the remediation remains uncommitted
in this checkout. Existing PR builds do not contain these changes. Publishing
a branch/PR and executing its validation remains a separate delivery step.

### PIPE-008 — IMPORTANT — Checkov succeeds with incomplete parsing coverage

- **Location:** `pipelines/iac-security.yml:217–232`, Checkov regression step.
- **Evidence:** security build 1779
  on 2026-11-09 passes, but Checkov 3.4.3 reports four parsing errors in both
  the advisory scan (log 19) and regression step (log 24):
  `PolicyDefinition/tests/basic.tftest.hcl`, `PrometheusAlertRules/main.tf`,
  `PrometheusAlertRules/variables.tf`, `SecurityCenterPricing/output.tf`.
  The regression step prints `No NEW findings vs baseline — GREEN.` afterward.
  The advisory scan did perform checks (200 passed, 54 failed, 52 skipped);
  the regression report's zero counts are filtered by the baseline and must
  not be interpreted as evidence that no scanning occurred.
- **Impact:** three production Terraform files and one test fixture lack
  complete Checkov parsing coverage even when the pipeline is green. A
  successful result cannot certify that all changed source was analyzed.
- **Fix:** investigate parser compatibility for the named files and explicitly
  reject unaccepted parsing errors in the regression gate. A deliberate test
  fixture exclusion may be appropriate; blanket exclusion of production
  modules or baseline regeneration is not a remedy.
- **Status:** FIXED LOCALLY; the subsequent authorized remediation uses the
  verified parser compatibility correction and a strict JSON coverage gate.
  See delivery verification below. The original observation was reproduced.

### Delivery preparation — 2026-11-09

The user authorized completing all remaining corrections and validation while
protecting production. Changes are prepared on
`codex/pipeline-validation-reliability`; no merge, release, tag or deployment is
part of this delivery.

- Checkov is pinned to 3.4.3 in a disposable virtual environment. Two grammar
  corrections for bc-python-hcl2 0.4.3 repair the four parsing failures without
  modifying module Terraform. The compatibility check verifies **581 identical
  existing parse results and four repaired files**, and still rejects invalid HCL.
- A JSON regression gate rejects new findings, parsing errors, scanner errors
  and malformed output, including Checkov's summary-only empty-baseline format.
  The accepted `.checkov.baseline` and `.checkov.yaml` remain unchanged.
- Backend-disabled Terraform init has two bounded task retries for transient
  registry/GitHub failures. No retry is added to deployment operations.
- **26 offline pipeline regression tests pass.** The local corrected Checkov
  scan reports zero new findings and zero parsing errors.
- All module test suites were checked for infrastructure isolation before
  scheduling full CI: the only apply phases belong to mocked PrivateDnsZones
  and SubscriptionFeatures tests; Naming uses plan-only tests without Azure
  operations. Aks provisioners are not executed by its plan-only tests.
- Live policy updates and PR validation results will be recorded after the
  branch checks succeed. Existing source/state addresses, provider constraints,
  names, defaults and resource ownership are unchanged.

### PR delivery and policy coverage — 2026-11-09

PR 559
contains the remediation. The existing path filters prevented its first
validation from being queued, so coverage was restored before the validation
run while preserving each policy's existing blocking setting:

- CI policy 7 revision 2: required and automatic, no path filter, immediate
  expiration on target updates (`queueOnSourceUpdateOnly=false`, duration 0).
- Drift policy 8 revision 2: automatic, no path filter, remains advisory.
- Security policy 11 revision 2: automatic, no path filter; remains optional
  until the new regression/parsing gate passes in ADO.

All scopes remain restricted to `main` in this repository. Original policy
configurations are retained outside the checkout for recovery. Reviewer rules,
credentials, service connections and infrastructure were not changed.
The final local Checkov command succeeds with zero new findings and zero
parsing errors. PR build results and the final security policy state are tracked
in the PR description so publishing this evidence does not repeatedly restart
the full matrix.

### Policy activation and final validation — 2026-11-09

Security build 1796 on PR 559 passed with zero new findings and zero parsing
errors. Drift build 1795 also passed. Security policy 11 revision 3 is now
required and automatic, without a path filter, and expires immediately on
target updates. CI policy 7 and Drift policy 8 retain the coverage above.

The first full matrix exposed historical hyphenated module names that Azure
Pipelines rejects as matrix keys. The detector now generates valid stable keys
while preserving the original module directory in `MODULE`. All **28 offline
regression tests pass**. Complete CI and subsequent scan results are recorded
in the description of PR 559.
No merge, tag, release, module Terraform change or infrastructure operation is
part of this delivery.

### Follow-up: AVD pipeline retirement — 2026-11-09

The user confirmed that the AVD image-build pipeline is obsolete and requested
its removal. `pipelines/avd-image-build.yml` and its dedicated regression test
were deleted; pipeline setup/validation documentation and the AvdImageTemplate
README no longer link to it. The Terraform module itself remains unchanged.
The repository now contains seven pipelines plus one shared YAML template.
All 22 remaining offline regression tests pass, including the YAML/Bash syntax
checks; `git diff --check` passes. No remote pipeline definition was modified.
The original PIPE-003 evidence below describes the removed pipeline only.

### PIPE-001 — IMPORTANT — CI omits consumers of changed primitives

- **Location:** `pipelines/ci-modules.yml:64–75`.
- **Evidence:** the actual detection Bash, given a synthetic PR diff containing
  only `modules/PrivateEndpoint/main.tf`, selects only `PrivateEndpoint`.
  Current module sources contain 10 direct and 12 transitive consumers,
  including `KeyVaultStack`, `StorageAccountStack` and `WafStack`. A `Naming`
  change similarly selects only `Naming`, despite 54 direct and 62 transitive
  consumers. The WAF-specific expansion does not cover these dependencies.
- **Impact:** a primitive's own checks can pass while a caller fails validation
  or composition tests. The weekly sweep may detect this only after merging.
- **Fix:** include the transitive reverse dependency closure of relative module
  sources. A conservative full matrix for shared primitives is also valid.
  Retain the specialized composition gates.
- **Status:** OPEN; reproduced offline against the current detection script.

### PIPE-002 — IMPORTANT — Shared CI/checker changes can skip all validation

- **Location:** `pipelines/ci-modules.yml:64–87`; documented policy filter at
  `pipelines/ci-modules.yml:14–16`.
- **Evidence:** the actual detection script returns an empty matrix and
  `rootChanged=false` for changes confined to `pipelines/ci-modules.yml`,
  `scripts/test-connectivity-private-access.py`,
  `scripts/test-finops-contracts.py` or `scripts/test-management-modules.py`.
  Only the WAF helpers receive explicit coverage. There is also no dispatch to
  `test-management-modules.py` in the YAML; its graph assertions are not covered
  by the generic `terraform test` step.
- **Impact:** even if the branch policy queues CI, both validation jobs can be
  skipped and the run can succeed without testing the changed machinery. The
  documented policy filter excludes pipelines/helpers, so following it may
  prevent these PR builds altogether.
- **Fix:** select the full matrix for changes to CI/shared installation code;
  map checker changes to affected modules and invoke required graph gates.
  Include these paths in ADO build-validation policies. Inspect the live policy
  before asserting whether it already contains them.
- **Status:** OPEN; matrix behavior reproduced. Server policies were inaccessible.

### PIPE-003 — IMPORTANT — AVD asynchronous launch errors report success

- **Location:** `pipelines/avd-image-build.yml:83–86`, `105–107`.
- **Evidence:** with `waitForBuild=false`, a rejected `az image builder run
  --no-wait` does not stop the script: it omits `set -e` and assigns
  `outcome="started"` unconditionally. A fake `az` function returned 42 for run
  and an empty object for show. The original control flow printed
  `Outcome: started (runState=Unknown, subState=)` and exited 0.
- **Impact:** permission, missing-template or service errors can leave the image
  unbuilt while the pipeline says the request was started.
- **Fix:** explicitly check the asynchronous launch exit status and fail on
  rejection. Distinguish an accepted launch from a completed build. Keep
  environment-specific instantiation in the downstream repository.
- **Status:** OPEN; reproduced with a fake CLI. No Azure operation was executed.

### PIPE-004 — IMPORTANT — Advisor ignores pagination and misses coverage

- **Location:** `pipelines/advisor-retirement.yml:89–94`, `120–122`.
- **Evidence:** the management-group request consumes only `.value` from one
  response; the Advisor request discards the response envelope using
  `--query "value"`. Neither follows `nextLink`. Management Groups `2020-05-01`
  and Advisor `2025-01-01` explicitly define pagination (references below).
- **Impact:** for paginated responses, later subscriptions are absent from the
  ticket allow-list, or later retirement recommendations are absent from both
  warnings and tickets. The displayed total is incomplete.
- **Fix:** follow each `nextLink` until absent before computing coverage and
  totals. Report incomplete collection if a later page fails.
- **Status:** OPEN; source and version-specific API contract evidence. Actual
  tenant pagination was not queried.

### PIPE-005 — MINOR — Drift compares resources that no longer exist

- **Location:** `scripts/check-drift.sh:76–98`, called by
  `pipelines/drift-lint.yml:31`.
- **Evidence:** running the helper on the unchanged checkout produces five
  drift reports. Every compared stack-side resource block is absent:
  `KeyVaultStack` calls `../KeyVault` and `../PrivateEndpoint`, and
  `PaloCluster/diskencryption.tf` calls `../KeyVault` with a recorded migration.
  Neither checked stack declares the compared resource-group block.
  `extract_block` returns an empty body for each missing resource.
- **Impact:** permanent false drift obscures useful signals. Enabling `--strict`
  as suggested in the comments would fail the current checkout on obsolete
  comparisons.
- **Fix:** remove retired inline-copy comparisons. For composed resources, check
  inputs or evaluated mock plans. Classify a missing expected block explicitly.
- **Status:** OPEN; all five false comparisons reproduced locally.

### PIPE-006 — MINOR — Drift uses GitHub annotations in Azure Pipelines

- **Location:** `scripts/check-drift.sh:48–49`.
- **Evidence:** warnings use `::warning file=...::`; grouping uses
  `::group::`/`::endgroup::`. Azure Pipelines documents
  `##vso[task.logissue type=warning;sourcepath=...]...` and
  `##[group]`/`##[endgroup]` instead.
- **Impact:** advisory findings remain plain log text instead of structured
  pipeline warnings. Exit 0 provides no equivalent warning signal in the run
  summary.
- **Fix:** emit Azure Pipelines logging commands, or choose the format by CI
  provider if both systems are still supported.
- **Status:** OPEN; emitted text reproduced and checked against the official
  logging contract. ADO UI rendering was not tested live.

### PIPE-007 — MINOR — Release notes depend on tags not requested by checkout

- **Location:** `pipelines/release.yml:30–31`, `71–79`.
- **Evidence:** checkout specifies `fetchDepth: 0` without `fetchTags: true`.
  New Azure DevOps Services pipelines default to tag synchronization disabled;
  full history does not override that separate setting. Notes require local
  tags for `git describe --tags` and the `$(TAG)` revision argument.
- **Impact:** with Sync tags disabled, the previous release may be unavailable,
  causing a full-history changelog; if the triggering tag ref is unavailable
  too, `git log` fails. A UI setting determines whether the YAML works correctly.
- **Fix:** explicitly enable `fetchTags: true`, verify the triggering tag resolves
  to the checked-out revision, and deliberately select previous global SemVer
  tags rather than arbitrary historical module tags.
- **Status:** OPEN; conditional on the documented checkout default. The actual
  Sync tags setting was inaccessible; no production failure is claimed.

## Verification

| Check | Result | Evidence / limitation |
| --- | --- | --- |
| Initial repository status | PASSED | Clean checkout; origin verified as the Azure DevOps repository. |
| YAML parsing | PASSED | 9 files parsed with PyYAML 6.0.3; not server-side Azure YAML compilation. |
| Embedded Bash syntax | PASSED | `bash -n` passed for 28 blocks, substituting the compile-time boolean for parsing; no operational command executed. |
| PR matrix | DEFECTS REPRODUCED | Primitive-only diffs omit consumers; four shared-file-only diffs select nothing. WAF-helper control selects the intended four modules. |
| Weekly matrix | PASSED | Selects all 100 current modules; their test execution was not performed. |
| Rejected asynchronous AVD launch | DEFECT REPRODUCED | Fake CLI exit 42 becomes script exit 0 and `Outcome: started`. |
| Drift helper | DEFECTS REPRODUCED | Five comparisons with absent stack-side blocks; GitHub warnings emitted. |
| Official contracts | CHECKED | Version-specific API pagination and Azure Pipelines checkout/logging references consulted. |
| Live ADO definitions, runs, policies | NOT PERFORMED | Definition listing failed with `ChainedTokenCredential authentication failed`; connector reported cached credential decryption failure. |
| Terraform and scanner suites | NOT RUN | Review targets orchestration; no module implementation changed. No resolved provider schema or readiness claim is made. |
| Remote mutation / infrastructure | NOT RUN | No pipeline queued, commit, push, work item, mirror, release or deployment. |

Local verification: Python 3.14.10, PyYAML 6.0.3, Git Bash 5.3.15.
PyYAML and the reproduction harness were placed in a dedicated temporary
directory outside the repository. The harness executed extracted detector/AVD
Bash with synthetic input, replacing AVD's `az` with a Bash function.

Versions declared in YAML, not executed here: Terraform 1.12.2, TFLint 0.64.0,
AzureRM TFLint ruleset 0.29.0, Trivy 0.72.0, terraform-docs 0.18.0,
Checkov `>=3.3,<4`, and Renovate via unpinned `npx`.

## Remaining configuration questions

Authenticated ADO access is needed to inspect required/optional policies, actual
path filters, YAML paths/default branches, schedule overrides, release tag
synchronization and recent runs. Also inspect repository permission scoping for
Renovate/mirror scripted clones without reading secret values. These are
unverified configuration questions, not additional confirmed findings.

The intentionally advisory security scanners and accepted Checkov baseline were
not classified as defects merely for being advisory. The strict Checkov
regression step and separate FinOps mock-plan checks are present in source.
Mirror and Renovate remote operations were not exercised. Only this review and
the review index were added/updated.

## References

- [Shared review rubric](../.agents/skills/module-review-rubric/SKILL.md)
- [Agent workflows](../docs/agent-workflows.md)
- [Azure Pipelines checkout and tag defaults](https://learn.microsoft.com/en-us/azure/devops/pipelines/yaml-schema/steps-checkout?view=azure-pipelines)
- [Azure Pipelines logging commands](https://learn.microsoft.com/en-us/azure/devops/pipelines/scripts/logging-commands?view=azure-devops)
- [Management Groups descendants, API 2020-05-01](https://learn.microsoft.com/en-us/rest/api/managementgroups/management-groups/get-descendants?view=rest-managementgroups-2020-05-01)
- [Advisor recommendations, API 2025-01-01](https://learn.microsoft.com/en-us/rest/api/advisor/recommendations/list?view=rest-advisor-2025-01-01)
