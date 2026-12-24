# Azure DevOps pipelines

CI/CD for this modules repo, migrated from the former GitHub Actions
workflows (`.github/workflows/`). The examples use an Azure DevOps project
and repository called **Modules**.

See [validation and reliability](validation.md) for CI dependency selection,
offline regression tests, composition checks and operational failure semantics.

| Pipeline | File | Trigger | Replaces |
|----------|------|---------|----------|
| **CI Modules** | [`ci-modules.yml`](./ci-modules.yml) | PR (branch policy) + weekly schedule | `ci-modules.yml` |
| **Drift Lint** | [`drift-lint.yml`](./drift-lint.yml) | PR (branch policy) | `drift-lint.yml` |
| **Release** | [`release.yml`](./release.yml) | `v*` tag push | `release.yml` |
| **Renovate** | [`renovate.yml`](./renovate.yml) | weekly schedule (Mon 06:00 UTC) | — (new; replaces the never-activated GitHub Renovate App) |
| **Advisor Retirement Watch** | [`advisor-retirement.yml`](./advisor-retirement.yml) | weekly schedule (Mon 07:00 UTC) | — (new) |
| **GitHub Publication** | [`publish-github.yml`](./publish-github.yml) | push or merge to `main` | — |
| **IaC Security Scan** | [`iac-security.yml`](./iac-security.yml) | PR (required regression policy) + weekly (Mon 05:00 UTC) | — (Checkov + Trivy + TFLint advisory scans; strict regression/parsing gate) |

All run on Microsoft-hosted `ubuntu-latest` agents and install Terraform
via [`templates/install-terraform.yml`](./templates/install-terraform.yml)
(curl, no Marketplace extension required).

The IaC Security Scan includes an enforced FinOps network-profile check using
Terraform mock plans and Checkov, independent of the source baseline. It proves
the Management profile passes `CKV_AZURE_35/36` and that permissive/missing-bypass
controls fail. Only the generic FinOps Storage source resource has a targeted
baseline exception for these two unresolved dynamic-block checks. See the
[FinOpsHub scan contract](../modules/FinOpsHub/README.md#network-security-scan-coverage).

To reproduce locally with Terraform and Checkov installed:

```console
python scripts/check-finops-network.py --work-dir <new-directory-outside-the-repository>
```

Optional `--terraform`, `--checkov`, `--provider-lockfile` and `--provider-cache`
arguments select reviewed local tools/dependencies. Plans, logs and the profile
report are written only to that external directory; no live backend is used.
CI publishes its `reports/` subdirectory as `finops-network-<buildId>` so both
successful profiles and failure diagnostics can be inspected without uploading
provider caches or module working directories.

## One-time setup

### 1. Create the pipelines

For each YAML, in the ADO UI: **Pipelines → New pipeline → Azure Repos Git
→ Modules → Existing Azure Pipelines YAML file →** select the file. Save
(don't run). Suggested names: `CI Modules`, `Drift Lint`, `Release`,
`Renovate`, `Advisor Retirement Watch`.

### 2. Wire PR validation (branch policies)

> ⚠️ Azure Repos **ignores** the YAML `pr:` trigger. PR builds only run if
> a *Build Validation* branch policy points at the pipeline. This is the
> ADO equivalent of the GitHub `on: pull_request` + `paths:` filter.

**Project Settings → Repositories → Modules → Policies → `main` branch →
Build Validation → + Add:**

| Pipeline | Path filter |
|----------|-------------|
| CI Modules | Leave empty (all PRs, including pipeline and helper changes) |
| Drift Lint | Leave empty (including moved source files and composition helpers) |
| IaC Security Scan | Leave empty (including scanner configuration and baseline changes) |

Set the policies to **Required** (CI Modules and IaC Security Scan) — Drift Lint can stay
**Optional** since it is advisory by design. Use automatic triggers and expire
CI and security validation when the target branch changes. YAML edits do not update these
server-side policies; verify them in ADO after adopting the changes.

### 3. Release tags

`release.yml` triggers itself on any `v*` tag push — no policy needed.
The first time, confirm the pipeline has **"Override the YAML trigger from
here"** disabled so the tag trigger stays active. Checkout explicitly fetches
tags. The metadata check accepts only stable global `vX.Y.Z` tags matching HEAD,
and selects the highest lower reachable global version for the release notes.

### 4. Renovate (dependency watcher)

Repo-level rules live in [`/renovate.json`](../renovate.json) (PR-only,
never auto-merge; provider `~>` floors stay permissive — a Renovate PR is
a *signal*, merge only when a module actually needs the newer provider).
One-time: grant the project Build Service account **Contribute / Create
branch / Contribute to pull requests** on the Modules repo (Project
Settings → Repositories → Modules → Security). Auth uses
`$(System.AccessToken)` — no PAT. The companion `freshness` job warns
about *in-range* provider releases that Renovate can't PR (no committed
lock files) — e.g. a new azapi minor that may unlock a newer subnet API
version.

Each Renovate run publishes `provider-inventory/provider-requirements.jsonl`. Each
line contains the module name, provider source address and declared constraint from
its `required_providers` block. A missing version is JSON `null`. The inventory
covers HCL files directly in each library module. For example:

```json
{"module": "ApplicationGatewayManaged", "provider": "hashicorp/azurerm", "constraint": "~> 4.81"}
```

The freshness job compares the registry releases for AzureRM, AzAPI and Time with
their own inventory rows. It opens one review ticket per provider and older major
explicitly bounded by a `~>` clause.

The scan checks Renovate's per-branch results and fails if a branch update or
PR publication fails, even if the CLI exits zero. Deferred updates (approval,
schedule or concurrency limits) remain eligible for a later run. A missing or
unreadable report fails validation. Check the named branch in the scan log for
the Azure Repos error and the identity that attempted the write.

To assign reviewers automatically, set the optional **`RENOVATE_REVIEWERS`**
variable in the Renovate pipeline under **Edit → Variables**. Use a non-secret
JSON array of Azure DevOps reviewers. For example,
`["reviewer@contoso.example"]` illustrates the format. Enter an account from
your organization to enable assignment. Branch review policies still apply
when the variable is unset.

**Optional — `githubComToken` (GitHub rate limits).** Renovate resolves the
**Terraform CLI** version (and any github-hosted deps) via the GitHub API,
which is rate-limited without a token (you'll see `GitHub token is required for
some dependencies` in the log). To enable it: create a **GitHub PAT with
public read only** (classic token, no scopes needed for public rate-limit
relief — or a fine-grained token with public read), then add it as a **secret**
pipeline variable **`githubComToken`** on the *Renovate* pipeline (Edit →
Variables → New → tick *Keep this value secret*). The run reads it as
`GITHUB_COM_TOKEN`; when unset, the step runs token-less (advisory, no failure).

### 5. Advisor Retirement Watch

Needs an ARM **service connection with Reader** on the LZ
subscription(s) — default name `sc-alz-advisor-reader` (edit the
`azureServiceConnection` variable in the YAML). Read-only `az rest` GET
against `Microsoft.Advisor/recommendations` filtered on
`ServiceUpgradeAndRetirement`; findings surface as run warnings.
Advisory — never fails. All ARM response pages are collected before use.
A failed continuation warns about incomplete coverage and contributes no
partial subscription or recommendation list.

### 6. Auto-ticketing to the board (both watcher pipelines)

Both watchers turn high-signal findings into deduplicated **work items**
via [`scripts/ado-upsert-workitem.sh`](../scripts/ado-upsert-workitem.sh)
(idempotent: dedups by exact **title + tag** against **all** work-item states —
including Done/Removed — so a finding ticketed once and then closed or dismissed
is **never recreated** on later weekly scans):

- **Advisor** → one PBI per *hard retirement* finding, tag `retirement`
  (soft VM-upgrade recos stay as warnings only — low noise). **Scoped by
  an allow-list** — see below.
- **Renovate** → an Issue (the Modules project's backlog type) when a provider
  has a new **major** outside the detected range, tag `dependency`. An existing
  ticket satisfies the check. A failed lookup or creation fails the job.

> ⚠️ **Advisor ticketing scope (required to create any ticket).** The
> `spn-alz-advisor-reader` SPN reads **MG-Root (the whole tenant)**, so without
> a scope it would flood this project's board with retirements from unrelated
> subscriptions. Set **one** pipeline variable on the *Advisor Retirement Watch*
> pipeline (Edit → Variables → New):
>
> - **`ticketManagementGroup`** *(preferred)* — one or more management-group
>   names/ids (comma-separated); each is expanded **live** to all subscriptions
>   beneath it (recurse), so new subs under them are auto-covered. Set this as
>   a **pipeline variable** (Edit → Variables → New). Suggested value for the
>   Landing Zone roots: `mg-lzr-nprd,mg-lzr-prod`.
> - **`ticketSubscriptions`** *(optional/extra)* — comma-separated subscription
>   **IDs or name substrings**, merged on top of the MG expansion.
>
> **Both empty/unset ⇒ no tickets are created** (tenant-wide visibility via
> pipeline warnings is unaffected). Tickets are deduplicated by
> title+tag, so weekly re-runs never pile up.

**Placement (Epic + Area Path).** For Renovate, set `ticketParentEpic` on the
pipeline definition to link tickets to an existing readable Epic. When unset,
Renovate creates standalone Issues. Advisor uses its YAML parent setting.

> ⚠️ **`ticketAreaPath` must be set as a pipeline UI variable, not a YAML
> default.** The YAML deliberately does **not** define a default for it: an ADO
> YAML-level variable default *silently overrides* a pipeline UI variable of the
> same name, which would make the UI value impossible to set. On **each** watcher
> pipeline: Edit → Variables → + New → `ticketAreaPath` = e.g.
> `Modules\Watch`. First create the area node once (the MCP
> can't create classification nodes — Project Settings → Project configuration →
> Areas). An unset `ticketAreaPath` uses the default area.

Both also tag `auto-generated`. Setup: the pipeline **Build Service** account
needs **work-item write** — Project Settings → Boards isn't it; grant via
**Project Settings → Permissions → `<Project> Build Service (<org>)`** (or
*Project Collection Build Service*) → ensure *Area Path* permissions allow
**Edit work items in this node**. The scripts auth with `$(System.AccessToken)`
(mapped into the step env). Boards errors include the HTTP status and Azure
DevOps error type. Advisor logs a warning; Renovate fails the required ticket.

### 7. Public GitHub module library

[`publish-github.yml`](./publish-github.yml) publishes the tracked tree after a push or merge to Azure Repos `main`. GitHub receives a snapshot commit on its own `main` when the exported content changes. The existing GitHub reading guide links to the exported repository README at `MODULES.md`. The modules retain their `modules/<Name>` paths. GitHub consumers can pin the public commit SHA.

Publication requires successful **CI Modules**, **Drift Lint** and **IaC Security Scan** builds. After a merge the publisher reuses successful PR policy builds when their tested Git tree matches the merged tree. For a direct push or missing validation it queues the missing pipelines on the exact `main` commit. Completion of a validation on `main` triggers another check. Pending, failed, canceled or partially successful builds block the GitHub push. A newer `main` build for the same commit takes precedence over a PR result. To recover from a failed check, rerun that validation on the current commit. A manual run of the publisher follows the same checks.

Create an Azure Pipelines definition from this YAML with `main` as the default branch. Its build identity needs read access to Git, build results and PR policies, and **Queue builds** on the three validation pipelines for direct pushes. Configure the following pipeline variables with queue-time overrides disabled.

| Variable | Value |
| --- | --- |
| `GITHUB_PUBLISH_REPO` | Public owner/repository, with an existing `main` branch and a README for first publication |
| `GITHUB_PUBLISH_NAME` | Personal GitHub login used for both Git author and committer |
| `GITHUB_PUBLISH_EMAIL` | Public commit address verified on that GitHub account |
| `GITHUB_PUBLISH_BLOCKED_TERMS` | Private, pipe-separated organization identifiers, internal domains and other strings excluded from filenames and file contents |
| `GITHUB_PUBLISH_TOKEN` | Secret variable containing a fine-grained personal access token from the publishing account, limited to the destination repository with **Contents: Read and write** |

The pipeline scans every tracked source file for private identifiers and uses a checksum-verified Gitleaks release. Its baseline allows reviewed findings only for the recorded file, rule and line digest. Binary files, symlinks, state, key files and unreviewed variable files require a publication decision. Update the baseline only after inspecting the underlying example. The public commit has a fixed message and the public repository as its only parent history. Destination-only files are preserved. Overlapping edits and non-fast-forward pushes fail for reconciliation. To recover after a failed publication or token rotation, rerun the current `main` revision.

### 8. IaC Security Scan (Checkov + Trivy + TFLint)

[`iac-security.yml`](./iac-security.yml) runs **pre-deployment IaC posture
scanning** on the Terraform modules with free, open-source scanners run
**directly** — no wrapper extension to install.

**Why direct tools, not the Microsoft Security DevOps (MSDO) extension?** MSDO is
only a Microsoft-maintained *wrapper* around these same OSS scanners: it lags
their upstream versions, re-installs its CLI every run (slow), and its ADO
extension is Preview/thinly-rated. Running Checkov + Trivy directly gives current
versions, speed and full control — **and still feeds Defender for Cloud**, because
Defender ingests the SARIF from the `CodeAnalysisLogs` artifact regardless of
which tool produced it (MS Learn: *configure-azure-devops-extension* →
"Uploading findings from third-party security tools").

**Why in this repo?** The `.tf` source lives here; the downstream Terragrunt
repos only reference it by git source. Scanning at the source catches
misconfigurations **once**, before any consumer deploys them.

**What it scans**
- **Checkov** (Prisma/Bridgecrew) — the de-facto Terraform posture scanner.
  Emits **SARIF** → `CodeAnalysisLogs` artifact (Defender + Scans tab). A
  documented **baseline** lives in [`/.checkov.yaml`](../.checkov.yaml): it
  suppresses ONLY the by-design false-positives of a *parameterized modules*
  repo (controls exposed via variables, the external `naming` wrapper) with a
  per-item rationale. Genuine secure-by-default gaps are NOT baselined — they
  stay listed and are fixed in the module code with a version bump.
- **Trivy config** (Aqua Security) — IaC misconfiguration scanner; absorbed the
  now-deprecated tfsec. Emits **SARIF** → `CodeAnalysisLogs`.
- **TFLint** — idiomatic Terraform lint (deprecated syntax, invalid Azure
  SKUs/types, unused vars) that security scanners don't cover. Output → step log
  + raw artifact. Config committed at [`/.tflint.hcl`](../.tflint.hcl).

> **No "Tests" tab / no red X's.** Findings are **advisory**, not pass/fail
> tests — so they are **not** published as JUnit (that made them show up as red
> "failed tests", which reads as bugs). They surface only in the **Scans** tab
> (SARIF) + artifacts. The final regression/parsing gate controls success. The `CodeAnalysisLogs`
> artifact name is what Defender for Cloud ingests and what the **SARIF SAST
> Scans Tab** ADO extension reads — install that extension to view findings in
> the **Scans** tab.

**One-time setup** *(no Marketplace extension needed to run the scan)*
1. **Create the pipeline** from the YAML (Pipelines → New → Azure Repos Git →
   Modules → Existing YAML → `pipelines/iac-security.yml`). Name it
   `IaC Security Scan`.
2. **Wire an automatic Required Build Validation policy** on `main` after
   validating the remediation PR. Leave the path filter empty so pipeline,
   helper, baseline and fixture changes are covered.
3. **Agent egress**: the scanners are downloaded at runtime (pip / release
   binaries), so the job runs on Microsoft-hosted `ubuntu-latest` (has egress).
   Do **not** move it to the self-hosted managed pool
   (`mdp-dvc-prod-gwc-forge`) unless its egress is confirmed.
4. *(Optional free bonus)* **Connect the org to Defender for Cloud**
   (Foundational CSPM — free) so the SARIF findings also surface in the portal
   **DevOps security** blade, no pipeline change needed. Only the **paid Defender
   CSPM** plan adds PR annotations + code-to-cloud IaC mapping.

**Advisory scan output plus a strict regression gate.** The initial scans use
soft-fail output (Checkov `--soft-fail`, Trivy `--exit-code 0`, TFLint `exit 0`).
The final Checkov JSON gate fails on new findings or incomplete parsing. Findings surface in the **Scans** tab (SARIF), never
as JUnit "failed tests" — so nobody mistakes an advisory finding for a build bug.

### How findings are handled (posture)

A **4-layer** approach, in priority order:
1. **Fix it in the module — secure-by-default.** The primary answer: flip
   insecure variable defaults to secure and/or add the missing control (kept
   configurable). This is where the real security lives (see the batch-A/B
   hardening: network Deny, disk/host encryption, HTTPS listeners, firewall
   threat-intel Deny, key/secret expiry, `local_user_enabled=false`, …).
2. **Per-resource `# checkov:skip=CKV_…: <reason>`** for a control that is
   legitimately *not* forced by default — because it is destructive-if-forced
   (ForceNew recreation, irreversible), needs an operator prerequisite
   (e.g. `Microsoft.Compute/EncryptionAtHost`), needs an LZ-supplied destination
   (SQL auditing target), or is deprecated/preview (ACR content-trust/quarantine).
   The secure option stays exposed + tested; the skip documents *why* it is opt-in.
3. **`.checkov.yaml` baseline** for repo-wide false-positives: controls a
   *parameterized* module exposes via `dynamic` blocks / variables that static
   analysis can't resolve, the external `naming` wrapper, and Checkov
   nested-module **attribution artifacts** (see caveat below). Each with a rationale.
4. **Advisory scan output** remains visible; the final Checkov regression and
   parsing gate blocks alongside **CI Modules** validation.

### ⚠️ Reading the raw "Failed checks" count

On a heavily **composed** modules repo, Checkov's *Failed checks* number is
structurally **inflated and unstable**: it re-attributes the same finding across
every module that transitively nests the resource (e.g. a Key-Vault or SQL check
counted once per module that consumes the `naming`/KV/SQL submodule), and the
attribution **shifts between runs** — baseline one code and another surfaces at
the same volume. So the raw count is **not** a reliable drift signal, and driving
it to zero with skips is *baseline-gaming, not security*. Judge posture by:
(a) real controls fixed in module code, (b) **CI Modules green**, (c) no genuinely
**new** insecure resource — not by the Checkov total.

### Regression gate (new findings and complete parsing)

The pipeline fails on **new findings, parsing errors or scanner failures**,
while preserving the accepted baseline. A final **Checkov regression gate** step
re-runs Checkov with `--baseline /.checkov.baseline` (the accepted snapshot) and
without `--soft-fail`, so only findings **not** in the baseline fail the build —
the advisory scan + Scans-tab SARIF still show everything.

- **Accept new findings on purpose / refresh the snapshot:** regenerate it with
  `checkov -d modules/ --config-file .checkov.yaml --create-baseline` and commit
  the updated `.checkov.baseline`.
- **Caveat:** nested-module attribution can shift between scanner versions.
  Checkov is pinned and runs in an isolated environment with verified parser
  compatibility. Investigate any new attribution difference; do not regenerate
  the baseline automatically. See [validation details](validation.md).

## Notes / differences from GitHub Actions

- **Dynamic matrix.** `ci-modules.yml` reproduces the detect-then-matrix
  fan-out using ADO's `strategy: matrix: $[ dependencies.detect.outputs… ]`
  runtime expression. Capped at `maxParallel: 10`.
- **Weekly sweep.** The `schedules:` block validates *every* module
  (the `detect` job treats a non-PR run as "everything changed"), reusing
  the same jobs instead of a separate `validate-all` job.
- **Releases.** ADO has no GitHub Releases object — the terraform-docs
  tarball and generated release notes are published as a **pipeline
  artifact** and attached to the run summary.
