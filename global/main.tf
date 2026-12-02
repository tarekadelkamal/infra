# ==============================================================================
# Terraform Remote State Storage Bootstrap (GLOBAL)
# This module is strictly and exclusively for provisioning the shared
# Azure Storage Account and Blob Container used to store Terraform remote states
# for all environments (DEV, STG, PROD).
# ==============================================================================

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_resource_group" "tfstate" {
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

resource "azurerm_storage_account" "tfstate" {
  name                            = coalesce(var.storage_account_name, "${var.storage_account_name_prefix}${random_string.suffix.result}")
  resource_group_name             = azurerm_resource_group.tfstate.name
  location                        = azurerm_resource_group.tfstate.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  allow_nested_items_to_be_public = false
  min_tls_version                 = "TLS1_2"
  tags                            = var.tags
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
  for_each = toset(var.state_container_data_contributor_object_ids)

  scope                = azurerm_storage_container.tfstate.resource_manager_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value
}
