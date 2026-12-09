terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.14"
    }
    # Installs Argo CD into the AKS cluster
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    # App publisher identity (Entra app + federated credential)
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
    # Publishes ACR/AKS identifiers to the app repo's environment variables
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
}

# Authentication:
#   - locally : Azure CLI (az login) + export ARM_SUBSCRIPTION_ID
#   - in CI   : GitHub OIDC. The workflow sets ARM_USE_OIDC=true, ARM_CLIENT_ID,
#               ARM_TENANT_ID and ARM_SUBSCRIPTION_ID (no secrets stored).
# The subscription always comes from ARM_SUBSCRIPTION_ID (required by azurerm),
# so nothing in this repo is tied to one subscription.
provider "azurerm" {
  features {}
  use_oidc = true

  # Providers are registered manually; the pipeline identity has no
  # subscription-scope rights to register them.
  resource_provider_registrations = "none"
}

# Same OIDC login as azurerm (reads ARM_CLIENT_ID / ARM_TENANT_ID).
# Needs Microsoft Graph Application.ReadWrite.OwnedBy on the pipeline app.
provider "azuread" {
  use_oidc = true
}

# Token: fine-grained PAT for the app repo only
# (Variables + Environments read/write), passed as TF_VAR_github_token.
provider "github" {
  owner = var.github_owner
  token = var.github_token
}

# Talks to the AKS cluster created by module.aks (client-certificate auth).
# Values are unknown until the cluster exists, so Terraform configures this
# provider only after AKS is created in the same apply.
provider "helm" {
  kubernetes = {
    host                   = module.aks.host
    client_certificate     = base64decode(module.aks.kube_client_certificate)
    client_key             = base64decode(module.aks.kube_client_key)
    cluster_ca_certificate = base64decode(module.aks.kube_cluster_ca_certificate)
  }
}
