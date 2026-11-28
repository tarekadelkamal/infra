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
  }
}

# Authentication:
#   - locally : Azure CLI (az login)
#   - in CI   : GitHub OIDC. The workflow sets ARM_USE_OIDC=true, ARM_CLIENT_ID,
#               ARM_TENANT_ID and ARM_SUBSCRIPTION_ID (no secrets stored).
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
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
