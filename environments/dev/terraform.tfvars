# Subscription: ARM_SUBSCRIPTION_ID (GitHub variable in CI, exported locally).
# resource_group_name, location, acr_name, aks_name, image_repository,
# app_namespace, github_owner, app_repo_name, github_token and
# argocd_app_repo_url / _repo_path / _values_file (GitHub variables GITOPS_REPO_URL,
# GITOPS_REPO_PATH, GITOPS_VALUES_FILE) come from the
# GitHub `dev` environment as TF_VAR_<name> (see terraform.tfvars.example).
# Do not set them here: terraform.tfvars overrides TF_VAR_ environment variables.

# Network
vnet_name          = "vnet-app-dev"
vnet_address_space = ["10.10.0.0/16"]
nsg_name           = "nsg-app-dev"

subnets = {
  aks = {
    address_prefix = "10.10.3.0/24"
  }
}

# Azure Container Registry (acr_name: TF_VAR_acr_name)
acr_sku           = "Basic" # smallest tier (10 GB)
acr_admin_enabled = false   # OIDC/AcrPull are used; no shared admin credential needed

# AKS Cluster (aks_name: TF_VAR_aks_name)
aks_dns_prefix         = "aks-app-dev"
aks_kubernetes_version = "1.35.9"
# 1 node x 2 vCPU, workloads run on the system pool. Unlike prod's Standard_D2als_v6,
# Standard_D2as_v4 has not been validated against this subscription's eastus quota (10 vCPUs).
aks_system_node_count     = 1
aks_system_vm_size        = "Standard_D2as_v4"
aks_os_disk_size_gb       = 128
aks_enable_user_node_pool = false
aks_user_node_count       = 1 # used only if the user pool is enabled
aks_user_vm_size          = "Standard_D2as_v4"
aks_service_cidr          = "10.100.0.0/16"
aks_dns_service_ip        = "10.100.0.10"

# App publisher: Entra app the app repo's `dev` environment logs in as (gets AcrPush)
app_publisher_name = "github-app-publisher-dev"

# Extra principals that need AcrPush (optional; the app publisher gets it in main.tf)
acr_push_principal_ids = []

# Argo CD
enable_argocd              = true
argocd_chart_version       = "10.20.0"
argocd_server_service_type = "ClusterIP" # kubectl port-forward svc/argocd-server -n argocd 8080:443

# App deployed by Argo CD (Git repo with the Kubernetes manifests / Helm chart).
# Repo URL, folder and values file: GitHub variables GITOPS_REPO_URL (unset = install
# Argo CD only), GITOPS_REPO_PATH (unset = repo root) and GITOPS_VALUES_FILE (unset =
# the chart's values.yaml). Terraform also writes them, with the branch below, into
# the app repo, whose workflow commits each new image to that file.
argocd_app_name            = "gamezone"
argocd_app_target_revision = "main"
argocd_app_namespace       = "gamezone"
# Private repo: set TF_VAR_argocd_app_repo_username / TF_VAR_argocd_app_repo_password (CI secret)

# Tags
tags = {
  Environment = "dev"
  ManagedBy   = "Terraform"
  Project     = "Reusability"
}
