# Assignment input contract shared by the AVM call and offline assertions.
locals {
  policy_assignments_to_modify = {
    # NOTE: MG names are environment-agnostic (single platform, CAF-aligned) — clean ids
    # without env suffix. The key must match the management group id created by the
    # architecture definition. If the ALZ library renames the LZ MG (e.g. between major AVM
    # releases), this modification silently no-ops (key not found = no change). Re-verify
    # after AVM bumps.
    "mg-lzr" = {
      policy_assignments = {
        # Deploy-AMBA-Notification retiré : AMBA n'est plus déployé (archétypes
        # amba_* retirés de core.json). À remettre quand AMBA sera rebranché.
        Deploy-MDFC-Config-H224 = {
          parameters = {
            emailSecurityContact = jsonencode({ value = var.email_security_contact })
            # ${default_location} n'est PAS résolu par le provider alz dans les VALEURS de
            # params (seulement pour la location de la ressource assignation). Sans override,
            # la remédiation DINE crée le RG d'export MDFC en "${default_location}" littéral →
            # InvalidLocation → deploymentId = null. On force la région explicitement.
            ascExportResourceGroupLocation = jsonencode({ value = var.location })
            # Defender plans — activated everywhere under mg-lzr. Most plans
            # are pay-per-use on actual resources: zero resources ≈ zero
            # cost, but coverage is automatic as soon as a workload of that
            # type arrives. Cleaner than maintaining exemptions + missing
            # coverage on first deployment.
            #
            # Note: Deploy-MDFC-Config_20240319 policySet does NOT expose
            # an enableAscForApis parameter — Defender for APIs must be
            # managed separately (out-of-band or via another assignment).
            enableAscForAppServices                     = jsonencode({ value = var.defender_plans.app_services })
            enableAscForArm                             = jsonencode({ value = var.defender_plans.arm })
            enableAscForContainers                      = jsonencode({ value = var.defender_plans.containers })
            enableAscForCosmosDbs                       = jsonencode({ value = var.defender_plans.cosmos_dbs })
            enableAscForCspm                            = jsonencode({ value = var.defender_plans.cspm })
            enableAscForKeyVault                        = jsonencode({ value = var.defender_plans.key_vault })
            enableAscForOssDb                           = jsonencode({ value = var.defender_plans.oss_db })
            enableAscForServers                         = jsonencode({ value = var.defender_plans.servers })
            enableAscForServersVulnerabilityAssessments = jsonencode({ value = var.defender_plans.servers_vulnerability_assessments })
            enableAscForSql                             = jsonencode({ value = var.defender_plans.sql })
            enableAscForSqlOnVm                         = jsonencode({ value = var.defender_plans.sql_on_vm })
            enableAscForStorage                         = jsonencode({ value = var.defender_plans.storage })
          }
        }
        # Même souci de placeholder : Deploy-SvcHealth-BuiltIn crée son RG d'alertes
        # en "${default_location}" littéral → InvalidLocation. On force la région.
        # Hérité de mg-lzr → couvre security-prod et toute la landing zone (un seul override).
        Deploy-SvcHealth-BuiltIn = {
          parameters = {
            resourceGroupLocation = jsonencode({ value = var.location })
          }
        }
        # MCSB (Deploy-ASC-Monitoring) → règle ensureAllowedContainerImagesInKubernetesCluster.
        # Le défaut ALZ du regex est ^(.+){0}$ : il ne matche QUE la chaîne vide, donc AUCUNE
        # image ne peut jamais s'y conformer. On déclare explicitement les
        # registres autorisés (MCR + tout *.azurecr.io — via var, mg-lzr = TOUTES
        # les LZ, donc aucun nom d'ACR en dur). Voir la variable pour la valeur + le durcissement
        # au motif maison le jour du passage en deny.
        #   ⚠️ On NE TOUCHE PAS à l'effet (allowedContainerImagesInKubernetesClusterEffect) :
        #   il reste au défaut ALZ (Audit). Le passer en deny bloquerait des déploiements prod
        #   tant que des violations subsistent — à faire séparément, violations à zéro.
        #   ⚠️ On NE TOUCHE PAS non plus à allowedContainerImagesNamespaceExclusion (kube-system,
        #   gatekeeper-system, azure-arc, azuredefender, mdc, azure-extensions-usage-system).
        Deploy-ASC-Monitoring = {
          parameters = {
            allowedContainerImagesInKubernetesClusterRegex = jsonencode({ value = var.aks_allowed_container_images_regex })
          }
        }
      }
    }
    # DDoS (défaut ALZ) : la lib pose Enable-DDoS-VNET — avec un ddosPlan
    # placeholder — sur connectivity ET landing_zones, donc le hub ET toute la
    # landing zone sont protégés. On y injecte le vrai plan aux deux scopes.
    "mg-con" = {
      policy_assignments = {
        Enable-DDoS-VNET = {
          parameters = {
            ddosPlan = jsonencode({ value = var.ddos_protection_plan_id })
          }
        }
      }
    }
    "mg-lz" = {
      policy_assignments = {
        Enable-DDoS-VNET = {
          parameters = {
            ddosPlan = jsonencode({ value = var.ddos_protection_plan_id })
          }
        }
        # Workaround bug lib AMBA 2026.06.1 : Deploy-AMBA-VMSS a perdu son mapping
        # default-value amba_alz_management_subscription_id → ALZManagementSubscriptionId
        # reste vide → role assignment arg-reader en /subscriptions// → InvalidSubscriptionId.
        # On set la sub explicitement. À retirer quand la lib AMBA re-mappe VMSS.
        Deploy-AMBA-VMSS = {
          parameters = {
            ALZManagementSubscriptionId              = jsonencode({ value = var.management_subscription_id })
            BYOUserAssignedManagedIdentityResourceId = jsonencode({ value = var.ama_identity_id })
            # + même bug lib 2026.06.1 : VMSS aussi absent du mapping
            #   amba_alz_resource_group_* → reste sur rg-amba-alz-prod-001/eastus en
            #   dur. On aligne explicitement sur ses frères (rg-amba-monitoring-001/gwc).
            #   À retirer quand la lib AMBA re-mappe VMSS.
            ALZMonitorResourceGroupName     = jsonencode({ value = var.amba_resource_group_name })
            ALZMonitorResourceGroupLocation = jsonencode({ value = var.location })
            ALZMonitorResourceGroupTags     = jsonencode({ value = var.amba_resource_group_tags })
          }
        }
        # VMSS Monitoring + Change Tracking : exclure des scopes indésirables (RG
        # nodes AKS, dont les VMSS sont pilotés par AKS) via not_scopes. Supporté
        # par avm-ptn-alz 0.21.0 (policy_assignments_to_modify → not_scopes,
        # variables.tf l.399). Défaut [] = notScopes vide = état actuel (non-breaking).
        # Avant ce correctif l'input vmss_policy_not_scopes passé par l'unit ALZ
        # n'était PAS déclaré ici → Terraform le jetait en silence, notScopes restait vide.
        Deploy-VMSS-Monitoring = {
          not_scopes = var.vmss_policy_not_scopes
        }
        Deploy-VMSS-ChangeTrack = {
          not_scopes = var.vmss_policy_not_scopes
        }
        # Enforce-GR-KeyVault : l'initiative Enforce-Guardrails-KeyVault_20260203 a
        # deux règles mutuellement insatisfiables à leurs défauts —
        #   secretsValidityInDays = 90        (Deny via secretsValidPeriod : expiration − création ≤ 90 j)
        #   minimumSecretsLifeDaysBeforeExpiry = 90   (KvSecretsLifetime : expiration − aujourd'hui > 90 j)
        # impossible puisque aujourd'hui ≥ création ⇒ (exp − aujourd'hui) ≤ (exp − création) ≤ 90.
        # On abaisse le seuil "life days" à 30 : la règle devient satisfiable ET utile
        # (elle passe non conforme 30 j avant expiration = alarme de rotation, pour toutes
        # les landing zones, sans infra nouvelle). Casse du paramètre vérifiée dans
        # l'initiative _20260203 (feeds [parameters('minimumSecretsLifeDaysBeforeExpiry')]).
        Enforce-GR-KeyVault = {
          parameters = {
            minimumSecretsLifeDaysBeforeExpiry = jsonencode({ value = 30 })
          }
        }
      }
    }
    # Même correctif VMSS sur le MG platform (amba_platform y assigne aussi Deploy-AMBA-VMSS).
    "mg-plat" = {
      policy_assignments = merge({
        Deploy-AMBA-VMSS = {
          parameters = {
            ALZManagementSubscriptionId              = jsonencode({ value = var.management_subscription_id })
            BYOUserAssignedManagedIdentityResourceId = jsonencode({ value = var.ama_identity_id })
            # + même bug lib 2026.06.1 : VMSS aussi absent du mapping
            #   amba_alz_resource_group_* → reste sur rg-amba-alz-prod-001/eastus en
            #   dur. On aligne explicitement sur ses frères (rg-amba-monitoring-001/gwc).
            #   À retirer quand la lib AMBA re-mappe VMSS.
            ALZMonitorResourceGroupName     = jsonencode({ value = var.amba_resource_group_name })
            ALZMonitorResourceGroupLocation = jsonencode({ value = var.location })
            ALZMonitorResourceGroupTags     = jsonencode({ value = var.amba_resource_group_tags })
          }
        }
        }, var.platform_key_vault_expiry_warning_days == null ? {} : {
        # Modify the existing assignment, without changing validity/effects.
        Enforce-GR-KeyVault = {
          parameters = {
            minimumKeysLifeDaysBeforeExpiry    = jsonencode({ value = var.platform_key_vault_expiry_warning_days })
            minimumSecretsLifeDaysBeforeExpiry = jsonencode({ value = var.platform_key_vault_expiry_warning_days })
          }
        }
      })
    }
    "mg-idt" = {
      policy_assignments = {
        Deploy-VM-Backup = {
          parameters = {
            exclusionTagValue = jsonencode({ value = var.backup_exclusion_tags })
          }
        }
      }
    }
  }
}
