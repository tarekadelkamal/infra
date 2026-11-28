# Separate state file for the identity layer (same storage as the environments,
# created by global/). Entra ID auth: no storage account keys are used.
terraform {
  backend "azurerm" {
    resource_group_name  = "tfstate-rg"
    storage_account_name = "tfstatewckwbe"
    container_name       = "tfstate"
    key                  = "terraform.bootstrap.tfstate"
    use_azuread_auth     = true
  }
}
