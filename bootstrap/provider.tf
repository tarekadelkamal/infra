terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.14"
    }
  }
}

# Authentication:
#   - first run : Azure CLI (az login) as a subscription Owner
#   - in CI     : GitHub OIDC as the bootstrap identity this layer creates
#                 (ARM_USE_OIDC=true, ARM_CLIENT_ID, ARM_TENANT_ID, ARM_SUBSCRIPTION_ID)
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}
