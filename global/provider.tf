terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.0"
    }
    # Reads LOCATION and RESOURCE_GROUP_NAME from the infra repo's GitHub environments
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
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

# Reads the infra repo's GitHub environment variables; never writes.
# Token: export GITHUB_TOKEN, a fine-grained PAT for the infra repo only with
# "Environments: Read-only". Provider settings are never stored in state.
provider "github" {
  owner = split("/", var.infra_repo)[0]
}
