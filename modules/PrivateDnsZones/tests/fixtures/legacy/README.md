# Legacy comparison fixture

`main.tf`, `output.tf`, `variables.tf` and `version.tf` are copied unchanged from PrivateDnsZones at
`ba864abaca05cc773c909907c57b778c6d5125e9`. They represent the published module
before zone-specific links. `avm_override.tf` selects the last 0.23 release,
`0.23.3`. The original `~> 0.23` constraint also accepts 0.24.0. Renovate
excludes the historical AVM declaration and its override so that CI always
compares distinct catalogues.

The offline gate seeds a mock state from this fixture and plans the current
wrapper against it. It checks existing zones, links and outputs as well as the
new partitioned zones. Use this fixture only with the mocked providers.

`azurerm_override.tf` allows the test runner to compare the frozen resource
definitions and outputs using the same AzureRM major as the module under test.
