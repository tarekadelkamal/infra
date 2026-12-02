# ==============================================================================
# BOOTSTRAP: CI/CD identities (GitHub Actions -> Azure via OIDC)
#
#   global/       -> state storage         (local state, run once by a human)
#   bootstrap/    -> identities + RBAC     (THIS LAYER, state: terraform.bootstrap.tfstate)
#   environments/ -> ACR, AKS, Argo CD     (state: terraform.<env>.tfstate)
#
# Identities created (user-assigned managed identities, no secrets):
#   id-gh-bootstrap    infra repo, bootstrap workflow -> manages this layer
#   id-gh-infra-<env>  infra repo, environment <env>  -> deploys environments/<env>
#   id-gh-app-<env>    app repo,   environment <env>  -> pushes images to the <env> ACR
#                      (AcrPush is granted by environments/<env>, where the ACR lives)
# ==============================================================================

data "azurerm_subscription" "current" {}

data "azurerm_client_config" "current" {}

locals {
  # Single source of truth for the state storage account: backend.tf.
  # (Terraform cannot reference backend settings, and tfvars cannot hold
  # expressions, so the value is read from the file itself.)
  tfstate_storage_account_name = regex(
    "storage_account_name\\s*=\\s*\"([^\"]+)\"",
    file("${path.module}/backend.tf")
  )[0]

  infra_repo = "${var.github_owner}/${var.infra_repo_name}"
  app_repo   = "${var.github_owner}/${var.app_repo_name}"

  # Built-in role definition IDs (identical in every tenant)
  role_ids = {
    acr_pull                      = "7f951dda-4ed3-4680-a7ca-43fe172d538d"
    acr_push                      = "8311e382-0749-4cb8-b61a-304f252e45ec"
    contributor                   = "b24988ac-6180-42a0-ab88-20f7382dd24c"
    rbac_administrator            = "f58310d9-a9f6-439a-9e8d-f62e7b41a168"
    storage_blob_data_contributor = "ba92f5b4-2d11-453d-a403-e96b0029c9fe"
  }

  # Infra identities may only create/delete AcrPull + AcrPush assignments
  # (AKS kubelet -> ACR, app identity -> ACR). Nothing else.
  infra_rbac_condition = trimspace(templatefile("${path.module}/templates/rbac-condition.tftpl", {
    role_ids = [local.role_ids.acr_pull, local.role_ids.acr_push]
  }))

  # The bootstrap identity may only hand out the roles this layer uses.
  # It can never grant Owner / User Access Administrator.
  bootstrap_rbac_condition = trimspace(templatefile("${path.module}/templates/rbac-condition.tftpl", {
    role_ids = [
      local.role_ids.contributor,
      local.role_ids.rbac_administrator,
      local.role_ids.storage_blob_data_contributor,
    ]
  }))

  # State container: read/write state with Entra ID auth (no account keys)
  tfstate_container_id = join("/", [
    data.azurerm_subscription.current.id,
    "resourceGroups", var.tfstate_resource_group_name,
    "providers/Microsoft.Storage/storageAccounts", local.tfstate_storage_account_name,
    "blobServices/default/containers", var.tfstate_container_name,
  ])
}

#############################
# Resource group for the identities
#############################
module "resource_group" {
  source   = "../modules/resource-group"
  name     = var.identity_resource_group_name
  location = var.location
  tags     = var.tags
}

#############################
# Bootstrap identity: runs the bootstrap workflow (this layer)
#   LEGACY (dev/stg only): the bootstrap workflow was removed; this layer is
#   applied locally by a subscription Owner. The federated subjects below are
#   unused until a workflow logs in with them again.
#
# WARNING: this identity manages its own role assignments. Changes to the
# role_assignments below must be applied locally by a subscription Owner,
# otherwise the identity can remove its own access mid-apply.
#############################
module "bootstrap_identity" {
  source = "../modules/github-oidc-identity"

  name                = "${var.name_prefix}-bootstrap"
  resource_group_name = module.resource_group.name
  location            = module.resource_group.location

  federated_subjects = {
    "infra-main"      = "repo:${local.infra_repo}:ref:refs/heads/main"
    "infra-bootstrap" = "repo:${local.infra_repo}:environment:${var.bootstrap_github_environment}"
  }

  role_assignments = {
    # create/update the identities and their federated credentials
    identities = {
      scope                = module.resource_group.id
      role_definition_name = "Contributor"
    }
    # grant the roles used below to the other identities (restricted by condition)
    rbac = {
      scope                = data.azurerm_subscription.current.id
      role_definition_name = "Role Based Access Control Administrator"
      condition            = local.bootstrap_rbac_condition
    }
    tfstate = {
      scope                = local.tfstate_container_id
      role_definition_name = "Storage Blob Data Contributor"
    }
  }

  tags = var.tags
}

#############################
# Infra identities: one per environment (infra repo -> environments/<env>)
#############################
module "infra_identity" {
  source   = "../modules/github-oidc-identity"
  for_each = toset(var.environments)

  name                = "${var.name_prefix}-infra-${each.key}"
  resource_group_name = module.resource_group.name
  location            = module.resource_group.location

  federated_subjects = {
    "infra-${each.key}" = "repo:${local.infra_repo}:environment:${each.key}"
  }

  role_assignments = {
    # create RG, VNet, ACR, AKS (the RG does not exist before the first apply)
    contributor = {
      scope                = data.azurerm_subscription.current.id
      role_definition_name = "Contributor"
    }
    # AcrPull (AKS kubelet) and AcrPush (app identity) assignments only
    acr_rbac = {
      scope                = data.azurerm_subscription.current.id
      role_definition_name = "Role Based Access Control Administrator"
      condition            = local.infra_rbac_condition
    }
    # environment state + read the bootstrap state (app identity IDs)
    tfstate = {
      scope                = local.tfstate_container_id
      role_definition_name = "Storage Blob Data Contributor"
    }
  }

  tags = merge(var.tags, { Environment = each.key })
}

#############################
# App identities: one per environment (app repo)
# No role here: environments/<env> grants AcrPush on its own ACR.
#############################
module "app_identity" {
  source   = "../modules/github-oidc-identity"
  for_each = toset(var.environments)

  name                = "${var.name_prefix}-app-${each.key}"
  resource_group_name = module.resource_group.name
  location            = module.resource_group.location

  federated_subjects = {
    "app-${each.key}" = "repo:${local.app_repo}:environment:${each.key}"
  }

  tags = merge(var.tags, { Environment = each.key })
}
