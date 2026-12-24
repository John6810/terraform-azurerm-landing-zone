# Pipeline validation and reliability

The contribution target is the Azure DevOps Modules repository. YAML in this
directory does not configure Azure Repos branch policies: those settings live
in Azure DevOps. No infrastructure is deployed by the module validation jobs.

## Branch-policy setup

On the repository's `main` branch, configure automatic Build Validation:

| Pipeline YAML | Policy | Path filter |
| --- | --- | --- |
| `pipelines/ci-modules.yml` | Required | Leave empty: all PRs must validate the orchestration helpers. |
| `pipelines/drift-lint.yml` | Optional, advisory | Leave empty to include helpers and moved Terraform source files. |
| `pipelines/iac-security.yml` | Required | Leave empty to cover source, scanner configuration, baselines, fixtures and pipeline/helper changes. |

Set CI and security build expiration to invalidate a successful result when `main` changes.
Verify these settings and the selected YAML path/default branch before treating
local changes as an active server-side gate. On 2026-11-09 the authorized
remediation applied these settings to policies 7, 8 and 11. Security became
required after PR 559's corrected scan passed in build 1796. Subsequent PR
validation results are recorded in the PR description.

## CI selection and execution

1. Install the pinned parser/test dependencies in `scripts/requirements-ci.txt`
   and run the offline pipeline regression suite.
2. For a PR, explicitly fetch the target branch with the job token and fail if
   that fetch fails. Compare the fetched target's merge base with the checked-out
   PR revision. Rename detection is disabled so deleted paths remain visible.
3. Parse local module calls with `python-hcl2`. Select changed modules and all
   direct/transitive consumers, including callers of deleted modules. Expand
   the WAF composition gate whenever its modules are selected.
4. Changes anywhere under `scripts/` or `pipelines/` select the full catalogue.
   Scheduled/manual runs also select all modules. This deliberately trades
   extra work on infrequent tooling edits for simpler, complete coverage.
   An unsupported dependency graph falls back to full validation with a warning.
   Root documentation-only changes run orchestration tests without module jobs.
5. Each selected module runs format/init/validate and its existing offline test
   dispatcher. Backend-disabled init has at most two task retries for transient
   registry/GitHub download failures. FinOps asset checks remain separate. Management graph contracts
   run against the already initialized module via `--graph-only`; they do not
   repeat init or the Terraform tests.

No deployable root module exists here, so CI has no root Terraform job.
The detector reads module `.tf` configuration, not provider caches, state,
consumer variable files or credentials. The graph follows production local
module calls; tests and templates changed under a module select that module.

## Operational helpers

- **Drift:** the historical YAML/script names remain compatible. The check now
  verifies composed KeyVault/PrivateEndpoint ownership and caller-owned resource
  groups, not retired inline resource bodies. Findings use Azure Pipelines
  warnings. The job is advisory; `--strict` is available for local checks.
  Parse/install failures remain execution errors rather than successful scans.
- **Advisor:** ARM list operations follow `nextLink` on the same public ARM
  origin. No partial result is returned on a later-page failure. The advisory
  sweep warns about incomplete coverage and counts only completed subscription
  scans. Ticket scope and deduplication semantics remain unchanged.
- **Release:** checkout explicitly fetches tags. Only stable global `vX.Y.Z`
  refs matching HEAD are accepted. The previous version is the highest lower
  stable global SemVer tag reachable from HEAD, excluding historical module
  tags and prereleases. This also handles a first release or multiple tags on
  one commit. The pipeline does not create tags.
- **Security:** Checkov 3.4.3 runs in an isolated virtual environment. Its pinned
  bc-python-hcl2 0.4.3 parser receives two narrow grammar compatibility fixes:
  keyword-shaped attribute names and comments after object-comprehension intros.
  Installation verifies identical parsed output for previously accepted source
  and successful parsing of every tracked Terraform source/test. Unexpected
  parser versions or independent modifications fail installation. The original
  grammar is retained in that disposable environment. Terraform code and the
  accepted scanner baseline are unchanged.
  The regression gate parses Checkov JSON and rejects new findings, parsing
  errors, malformed reports and scanner failures. Its JSON report is published
  even on failure. Other scanners retain their advisory output.
- **Renovate and mirror:** their existing behavior is preserved.

## Local verification

Use an isolated Python environment with Python 3.10 or newer, Bash and `jq`.
From the repository root:

```sh
python3 -m pip install -r scripts/requirements-ci.txt
python3 -m unittest discover -s scripts/tests -v
bash scripts/check-drift.sh --strict
```

The suite uses temporary synthetic HCL, fake Azure/Git operations, paginated
JSON fixtures, and syntax checks of the actual YAML/Bash. It never starts an
image build, creates a work item, fetches a remote repository, or deploys
infrastructure. It is not Azure Pipelines server compilation or proof that all
100 Terraform modules pass their provider-dependent tests.

Official behavior references:

- [Azure Repos PR validation policies](https://learn.microsoft.com/en-us/azure/devops/pipelines/repos/azure-repos-git?view=azure-devops#pr-triggers)
- [Checkout and tag synchronization](https://learn.microsoft.com/en-us/azure/devops/pipelines/yaml-schema/steps-checkout?view=azure-pipelines)
- [Azure Pipelines logging commands](https://learn.microsoft.com/en-us/azure/devops/pipelines/scripts/logging-commands?view=azure-devops)
- [Management Group descendants, 2020-05-01](https://learn.microsoft.com/en-us/rest/api/managementgroups/management-groups/get-descendants?view=rest-managementgroups-2020-05-01)
- [Advisor recommendation pagination, 2025-01-01](https://learn.microsoft.com/en-us/rest/api/advisor/recommendations/list?view=rest-advisor-2025-01-01)
