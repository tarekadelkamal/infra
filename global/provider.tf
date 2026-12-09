terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
  }
}

# Authenticates via Azure CLI (az login). The subscription comes from
# ARM_SUBSCRIPTION_ID; export it before running so the CLI's current
# subscription is never used by accident:
#   export ARM_SUBSCRIPTION_ID=<subscription-id>
provider "azurerm" {
  features {}
}
