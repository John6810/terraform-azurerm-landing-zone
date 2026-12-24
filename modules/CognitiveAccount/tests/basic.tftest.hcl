# Plan-time tests for CognitiveAccount (Microsoft Foundry account, AIServices).
#
# Run: cd modules/CognitiveAccount && terraform init -backend=false && terraform test

mock_provider "azurerm" {}
mock_provider "time" {}

# Shared inputs. identity_type defaults to UserAssigned → a UAMI id is required.
variables {
  subscription_acronym = "app"
  environment          = "prod"
  region_code          = "gwc"
  workload             = "foundry"
  location             = "germanywestcentral"
  resource_group_name  = "rg-app-prod-gwc-ai"
  identity_ids         = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-app-prod-gwc-ai/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ai-cmk"]
}

# 1. Secure-by-default: every hardened default is the policy-compliant value.
run "happy_default_secure" {
  command = plan

  assert {
    condition     = azurerm_cognitive_account.this.kind == "AIServices"
    error_message = "kind must be AIServices."
  }
  assert {
    condition     = azurerm_cognitive_account.this.project_management_enabled == true
    error_message = "project_management_enabled must be true (Foundry projects)."
  }
  assert {
    condition     = azurerm_cognitive_account.this.local_auth_enabled == false
    error_message = "local_auth_enabled must default false (Deny-Cognitive-Services-Local-Auth)."
  }
  assert {
    condition     = azurerm_cognitive_account.this.public_network_access_enabled == false
    error_message = "public_network_access_enabled must default false (Modify-…-Public-Network-Access)."
  }
  assert {
    condition     = azurerm_cognitive_account.this.outbound_network_access_restricted == true
    error_message = "outbound_network_access_restricted must default true (Deny-OpenAi-OutboundNetworkAccess)."
  }
  assert {
    condition     = azurerm_cognitive_account.this.network_acls[0].default_action == "Deny"
    error_message = "network_acls.default_action must default Deny (Deny-OpenAi-NetworkAcls)."
  }
  assert {
    condition     = one(azurerm_cognitive_account.this.identity).type == "UserAssigned"
    error_message = "identity must be present (Deny-Cognitive-Services-Managed-Identity) and default UserAssigned."
  }
  # custom_subdomain defaults to the account name (ForceNew — derived once).
  assert {
    condition     = azurerm_cognitive_account.this.custom_subdomain_name == azurerm_cognitive_account.this.name
    error_message = "custom_subdomain_name must default to the account name."
  }
}

# 2. Explicit name override → subdomain follows it.
run "happy_name_override" {
  command = plan

  variables {
    name = "cogcontosoexample"
  }

  assert {
    condition     = azurerm_cognitive_account.this.name == "cogcontosoexample"
    error_message = "name override must win."
  }
  assert {
    condition     = azurerm_cognitive_account.this.custom_subdomain_name == "cogcontosoexample"
    error_message = "custom_subdomain_name must default to the (overridden) name."
  }
}

# 3. CMK via UAMI — customer_managed_key block emitted with identity_client_id.
#    Outbound restriction is on by default, so a CMK account needs the vault host in fqdns.
run "happy_with_cmk_uami" {
  command = plan

  variables {
    customer_managed_key = {
      key_vault_key_id   = "https://kv-app-prod-gwc-ai.vault.azure.net/keys/ai-cmk/abcdef1234567890abcdef1234567890"
      identity_client_id = "11111111-1111-1111-1111-111111111111"
    }
    fqdns = ["kv-app-prod-gwc-ai.vault.azure.net"]
  }

  assert {
    condition     = azurerm_cognitive_account.this.customer_managed_key[0].key_vault_key_id == "https://kv-app-prod-gwc-ai.vault.azure.net/keys/ai-cmk/abcdef1234567890abcdef1234567890"
    error_message = "CMK key_vault_key_id must wire through."
  }
  assert {
    condition     = azurerm_cognitive_account.this.customer_managed_key[0].identity_client_id == "11111111-1111-1111-1111-111111111111"
    error_message = "CMK identity_client_id (UAMI path) must wire through."
  }
  assert {
    condition     = azurerm_cognitive_account.this.fqdns == tolist(["kv-app-prod-gwc-ai.vault.azure.net"])
    error_message = "fqdns allowlist must wire through to the account."
  }
}

# 4. Projects + deployments — counts + the safe version_upgrade_option default.
run "happy_projects_and_deployments" {
  command = plan

  variables {
    projects = {
      review = { display_name = "Code Review" }
      codex  = {}
    }
    deployments = {
      gpt = {
        name         = "gpt-5"
        model_name   = "gpt-5"
        sku_capacity = 100 # = 100,000 TPM (thousands), NOT raw tokens
      }
    }
  }

  assert {
    condition     = length(azurerm_cognitive_account_project.this) == 2
    error_message = "two projects must be planned."
  }
  assert {
    condition     = azurerm_cognitive_account_project.this["codex"].name == "codex"
    error_message = "project name must default to the map key."
  }
  assert {
    condition     = azurerm_cognitive_deployment.this["gpt"].version_upgrade_option == "NoAutoUpgrade"
    error_message = "version_upgrade_option must default NoAutoUpgrade (no silent model swaps)."
  }
  assert {
    condition     = azurerm_cognitive_deployment.this["gpt"].sku[0].capacity == 100
    error_message = "sku.capacity must wire through."
  }
}

# 5. Private endpoint — sub-resource "account", three DNS zones wired.
run "happy_private_endpoint" {
  command = plan

  variables {
    private_endpoints = {
      pe = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-net/providers/Microsoft.Network/virtualNetworks/vnet-1/subnets/snet-pe"
        private_dns_zone_ids = [
          "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.openai.azure.com",
          "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.cognitiveservices.azure.com",
          "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-dns/providers/Microsoft.Network/privateDnsZones/privatelink.services.ai.azure.com",
        ]
      }
    }
  }

  assert {
    condition     = module.private_endpoint["pe"].resources["pe"].private_service_connection[0].subresource_names == tolist(["account"])
    error_message = "PE must target the 'account' sub-resource."
  }
}

# 6. UserAssigned identity with no ids → precondition failure.
run "validator_useridentity_requires_ids" {
  command = plan

  variables {
    identity_ids = []
  }

  expect_failures = [azurerm_cognitive_account.this]
}

# 7. UAMI CMK but identity is SystemAssigned-only → precondition failure.
run "validator_cmk_uami_requires_useridentity" {
  command = plan

  variables {
    identity_type = "SystemAssigned"
    identity_ids  = []
    customer_managed_key = {
      key_vault_key_id   = "https://kv/keys/ai-cmk/v1"
      identity_client_id = "11111111-1111-1111-1111-111111111111"
    }
    fqdns = ["kv.vault.azure.net"] # isolate the identity precondition, not the outbound one
  }

  expect_failures = [azurerm_cognitive_account.this]
}

# 7b. Combined identity + CMK without identity_client_id → precondition failure (disambiguation).
run "validator_combined_identity_cmk_needs_client_id" {
  command = plan

  variables {
    identity_type = "SystemAssigned, UserAssigned"
    customer_managed_key = {
      key_vault_key_id = "https://kv-app-prod-gwc-ai.vault.azure.net/keys/ai-cmk/abcdef1234567890abcdef1234567890"
      # identity_client_id omitted on purpose → ambiguous which identity unwraps the key
    }
    fqdns = ["kv-app-prod-gwc-ai.vault.azure.net"] # isolate the disambiguation precondition
  }

  expect_failures = [azurerm_cognitive_account.this]
}

# 7c. Outbound restriction (default true) + CMK + EMPTY fqdns → precondition failure at PLAN
#     (rather than a misleading 401 NetworkSecurityPerimeterTrafficDenied minutes into apply).
run "validator_cmk_outbound_needs_fqdns" {
  command = plan

  variables {
    customer_managed_key = {
      key_vault_key_id   = "https://kv-app-prod-gwc-ai.vault.azure.net/keys/ai-cmk/abcdef1234567890abcdef1234567890"
      identity_client_id = "11111111-1111-1111-1111-111111111111"
    }
    fqdns = [] # empty allowlist + outbound restriction on + CMK = cannot reach the vault
  }

  expect_failures = [azurerm_cognitive_account.this]
}

# 7d. Same, but outbound restriction OFF → the combination is allowed (no precondition trip).
run "happy_cmk_without_outbound_restriction" {
  command = plan

  variables {
    outbound_network_access_restricted = false
    customer_managed_key = {
      key_vault_key_id   = "https://kv-app-prod-gwc-ai.vault.azure.net/keys/ai-cmk/abcdef1234567890abcdef1234567890"
      identity_client_id = "11111111-1111-1111-1111-111111111111"
    }
    # fqdns intentionally empty — restriction is off, so no allowlist is required.
  }

  assert {
    condition     = azurerm_cognitive_account.this.outbound_network_access_restricted == false
    error_message = "outbound restriction must be off in this run."
  }
}

# 8. Invalid network_acls.default_action → var validation failure.
run "validator_bad_network_acls_default_action" {
  command = plan

  variables {
    network_acls = { default_action = "Block" }
  }

  expect_failures = [var.network_acls]
}

# 9. Invalid deployment version_upgrade_option → var validation failure.
run "validator_bad_version_upgrade_option" {
  command = plan

  variables {
    deployments = {
      bad = { name = "x", model_name = "gpt-5", version_upgrade_option = "Whenever" }
    }
  }

  expect_failures = [var.deployments]
}
