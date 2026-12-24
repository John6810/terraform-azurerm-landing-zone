---
name: review-module
description: Review a Terraform module in this repository, verify its contracts and schema, and record actionable findings in REVIEW. Use for an explicit module audit; does not fix module code.
---

# Review one module

Resolve the requested module to an existing directory directly under `modules/`. If the target is genuinely unclear, ask for the module name. Do not interpret arbitrary argument text as a shell command or path outside that directory.

Read [AGENTS.md](../../../AGENTS.md), [the rubric](../module-review-rubric/SKILL.md) and the review-record conventions in [agent workflows](../../../docs/agent-workflows.md). Use the current module contract, not only its archived review.

1. Inspect the module and its latest review. Establish revision, resolved provider versions if available, requested scope and existing finding IDs.
2. Delegate the bounded review to `module-reviewer` when that role is available. Pass the target, scope and relevant existing findings; request a report only. If unavailable, perform that same workflow directly.
3. Collect source/schema evidence and safe local checks. Do not silently omit missing checks or initialize dependencies in a strict no-write review. No live deployment.
4. Return actionable findings with stable IDs, severity, exact file/line, impact, evidence and a proposed fix. Include unverified items and check status separately from confirmed defects.
5. Unless the user requested chat-only/read-only output, append the review to the existing domain file and update `REVIEW/INDEX.md`. Create the appropriate domain file if missing, following the conventions above. Preserve prior history and findings.
6. Report the overall verdict and the scope actually examined. A passing static review is not a claim of successful Azure deployment.

The caller owns writes to REVIEW and any explicitly useful knowledge entry; the reviewer itself does not write files. Do not launch the fixer or change module code merely because the review found an issue.
