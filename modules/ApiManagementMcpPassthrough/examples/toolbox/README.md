# Private Toolbox adoption and acceptance

Run this procedure in the consumer repository with its approved private agents.
The module repository runs offline tests only. The example uses fictional names;
set the existing APIM ID, actual project/Toolbox path and backend origin there.

## Preserve the current route

1. Pin the published module SHA and review the complete plan for each publication.
   An existing FinOps publication with no new inputs must have an empty plan:
   the default remains application roles, Entra v2 and no query policy.
   Do not import, move or remove its five existing resource addresses.
2. Keep the direct Foundry agent v2 route and connection as the fallback. Create
   a separate APIM publication, candidate `UserEntraToken` connection and candidate
   agent version; do not overwrite/promote the working agent while testing.
3. Before configuring the candidate, attest the actual caller's tenant, audience,
   token version, client application (`appid` v1 / `azp` v2) and delegated `scp`
   through the approved consumer procedure. Do not print/store the Bearer or put
   it in Terraform, URLs, traces or logs. Azure CLI's observed client identity is
   not evidence for Foundry. Dataverse's OAuth client belongs to the next hop.
4. Use the returned `mcp_url` as-is (`/<prefix>/mcp`), with audience
   `https://ai.azure.com` where attested. No APIM subscription key is required.
   Keep Foundry's existing Dataverse OAuth connection, consent and tool approvals.

## Verify private routing and security

- Check private client DNS/network access to APIM, APIM access to the private
  Foundry backend, and outbound Entra metadata/signing-key reachability. Confirm
  the independent ARM reads: backend name and exact HTTPS origin/TLS, exact
  endpoint path, `subscriptionRequired=false`, expected policy and safe diagnostic.
- Verify `initialize`, `tools/list` and a read-only tool call on the candidate.
  Confirm the backend receives exactly the configured absolute path (one final
  `/mcp`) and **one** `api-version=v1`. Test client queries with no version, a
  contradictory version and duplicate versions. Do not use token/body capture to
  observe routing. If native MCP does not apply the query policy, stop promotion;
  an ARM policy PUT or the offline model alone does not establish this behavior.
- Test anonymous rejection and real signed-token rejection for wrong client,
  audience, tenant, issuer/version, expired token, missing/partial scope and an
  app-only token without `scp`. Use the authorized test identities; never bypass
  consent or expand the production allowlist to make a test pass. Valid delegated
  access must preserve the same end-user Bearer at the backend.
- Inspect every independent collector for no credential/body logging, including
  service-level diagnostics and backend logs. Module-owned API diagnostics have
  zero body bytes, no collected headers, masked credential headers and hidden
  known token query parameters. Avoid query tokens altogether.

## Compare the two routes before promotion

Use the **same user**, destination, filter and current data on the direct route
and candidate. Compare discovery of `code_interpreter`, `dataverse___describe`,
`dataverse___read_query` and `dataverse___invoke_api`, then perform only the
approved read/count operation filtered to the pilot project. Require the normal
read approvals on both routes. Compare results on the data at test time; a count
reported in an earlier acceptance run is not a fixed expected value. No Planner
write or Dataverse write is needed, even if an invoke tool is discoverable.

Check denial for a user without destination rights, compare a second complete
Terraform plan (empty expected), and record runtime results separately from the
module's mocked checks. Only then promote the candidate through the consumer's
workflow. On failure, retain/reselect the original direct agent v2 connection;
do not weaken APIM's claims, diagnostic guards or the Toolbox's consent controls.
