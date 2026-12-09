# ==============================================================================
# GLOBAL: one-time prerequisites, applied locally by a subscription Owner
#   1. Remote state storage (account + container) for every layer
#   2. Production and dev resource groups (read by environments/prod and
#      environments/dev, never managed there)
#   3. Roles for the pipeline identities (production: github-terraform-infra;
#      dev: the same one unless dev_pipeline_principal_object_id is set):
#        - Storage Blob Data Contributor on the state container
#        - Contributor on its resource group
#        - RBAC Administrator on its resource group, limited to
#          assigning/removing AcrPush and AcrPull
# After this apply, .github/workflows/infra.yml runs end to end.
# ==============================================================================

locals {
  # Built-in role definition IDs (identical in every tenant)
  role_ids = {
    acr_pull = "7f951dda-4ed3-4680-a7ca-43fe172d538d"
    acr_push = "8311e382-0749-4cb8-b61a-304f252e45ec"
  }

  pipeline_rbac_condition = trimspace(templatefile("${path.module}/templates/rbac-condition.tftpl", {
    role_ids = [local.role_ids.acr_push, local.role_ids.acr_pull]
  }))

  # Dev pipeline identity: its own principal if given, otherwise the production one
  dev_pipeline_principal_object_id = coalesce(var.dev_pipeline_principal_object_id, var.pipeline_principal_object_id)
}

resource "azurerm_resource_group" "tfstate" {
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

resource "azurerm_storage_account" "tfstate" {
  name                            = var.storage_account_name
  resource_group_name             = azurerm_resource_group.tfstate.name
  location                        = azurerm_resource_group.tfstate.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  tags                            = var.tags

  # Holds the state of every layer: deleting it orphans all infrastructure.
  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_storage_container" "tfstate" {
  name                  = var.container_name
  storage_account_name  = azurerm_storage_account.tfstate.name
  container_access_type = "private"
}

# ------------------------------------------------------------------------------
# Data-plane access to the state.
# All other layers use `use_azuread_auth = true` (Entra ID instead of account
# keys). Owner/Contributor do NOT include blob data access, so whoever runs this
# layer (az login identity), plus any extra admins, gets
# Storage Blob Data Contributor on the account.
# Pipeline identities (github-terraform-infra) get it on the container only.
# Note: new role assignments can take a few minutes to take effect.
# ------------------------------------------------------------------------------
data "azurerm_client_config" "current" {}

resource "azurerm_role_assignment" "tfstate_data_contributor" {
  for_each = merge(
    { deployer = data.azurerm_client_config.current.object_id },
    { for id in var.state_data_contributor_object_ids : id => id }
  )

  scope                = azurerm_storage_account.tfstate.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "tfstate_container_data_contributor" {
  for_each = toset(concat(
    var.state_container_data_contributor_object_ids,
    [var.pipeline_principal_object_id, local.dev_pipeline_principal_object_id]
  ))

  scope                = azurerm_storage_container.tfstate.resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}

# ------------------------------------------------------------------------------
# Production resource group + pipeline roles (resource group scope only;
# no subscription-scope Contributor, Owner or User Access Administrator)
# ------------------------------------------------------------------------------
resource "azurerm_resource_group" "production" {
  name     = var.production_resource_group_name
  location = var.production_location
  tags     = var.production_tags

  # Contains all production resources: `terraform destroy` here must not remove it.
  # Use the infra workflow's destroy option to tear down what is inside.
  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_role_assignment" "pipeline_rg_contributor" {
  scope                = azurerm_resource_group.production.id
  role_definition_name = "Contributor"
  principal_id         = var.pipeline_principal_object_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "pipeline_rg_rbac_admin" {
  scope                = azurerm_resource_group.production.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = var.pipeline_principal_object_id
  principal_type       = "ServicePrincipal"
  condition            = local.pipeline_rbac_condition
  condition_version    = "2.0"
}

# ------------------------------------------------------------------------------
# Dev resource group + pipeline roles (same as production, resource group scope only)
# ------------------------------------------------------------------------------
resource "azurerm_resource_group" "dev" {
  name     = var.dev_resource_group_name
  location = var.dev_location
  tags     = var.dev_tags

  # Contains all dev resources: tear down what is inside with a Terraform
  # destroy of environments/dev, not by deleting the group.
  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_role_assignment" "dev_pipeline_rg_contributor" {
  scope                = azurerm_resource_group.dev.id
  role_definition_name = "Contributor"
  principal_id         = local.dev_pipeline_principal_object_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "dev_pipeline_rg_rbac_admin" {
  scope                = azurerm_resource_group.dev.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = local.dev_pipeline_principal_object_id
  principal_type       = "ServicePrincipal"
  condition            = local.pipeline_rbac_condition
  condition_version    = "2.0"
}
