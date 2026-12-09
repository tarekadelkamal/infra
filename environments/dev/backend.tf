# Dev state: same storage as production (created by global/), its own key.
# Entra ID auth with GitHub OIDC in CI, Azure CLI locally: no storage account keys are used.
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-portfolio-prod" # where global/ created the state account
    storage_account_name = "tfstateouf2a8"
    container_name       = "tfstate"
    key                  = "infra/terraform.dev.tfstate"
    use_oidc             = true
    use_azuread_auth     = true
  }
}
