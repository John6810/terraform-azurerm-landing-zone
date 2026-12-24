Synthetic partial-deployment fixture for mocked Terraform tests only. It seeds
the same API/policy addresses as the published module, with the policy's old
`xml` read representation and no diagnostic or subscription updater. IDs and
claims are fictional. `policy-observed.xml` is parsed/reindented module output;
The test overrides alter one security/forwarding value each. No production
state, token or environment configuration was used.
