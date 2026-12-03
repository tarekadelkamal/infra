environment     = "prod"
subscription_id = "bab79429-6d4a-482f-9cb9-e76d165fd4ae"

# resource_group_name, location, acr_name, aks_name, image_repository,
# app_namespace, github_owner, app_repo_name, github_token come from the
# GitHub `production` environment as TF_VAR_<name> (see terraform.tfvars.example).
# Do not set them here: terraform.tfvars overrides TF_VAR_ environment variables.

# Network
vnet_name          = "vnet-app-prod"
vnet_address_space = ["10.30.0.0/16"]
nsg_name           = "nsg-app-prod"
# allowed_ssh_cidr = "10.0.0.0/8" # [DISABLED] SSH was only for the VM

subnets = {
  # [DISABLED] vm / app subnets are not used by the AKS + Argo CD deployment
  # vm = {
  #   address_prefix = "10.30.1.0/24"
  # }
  # app = {
  #   address_prefix = "10.30.2.0/24"
  # }
  aks = {
    address_prefix = "10.30.3.0/24"
  }
}

# [DISABLED - not needed for AKS + Argo CD]
# Storage Account
# storage_account_name             = "stappprodtf2026"
# storage_account_tier             = "Standard"
# storage_account_replication_type = "GRS"
# storage_container_name           = "prod-data"

# Azure Container Registry (acr_name: TF_VAR_acr_name)
acr_sku           = "Basic" # smallest tier (10 GB); Standard/Premium only add storage and throughput
acr_admin_enabled = false   # OIDC/AcrPull are used; no shared admin credential needed

# [DISABLED - not needed for AKS + Argo CD]
# Virtual Machine
# vm_name             = "vm-app-prod"
# vm_size             = "Standard_D4as_v4"
# vm_enable_public_ip = false
# vm_admin_username   = "azureuser"
# vm_admin_password   = "ProdP@ssw0rd2026!Secure"
# vm_os_disk_type     = "Premium_LRS"
# vm_os_disk_size_gb  = 64

# AKS Cluster (aks_name: TF_VAR_aks_name)
aks_dns_prefix         = "aks-app-prod"
aks_kubernetes_version = "1.35.9"
# Smallest size this subscription accepts in eastus (validated 2026-12-03):
# 1 node x 2 vCPU / 4 GB, workloads run on the system pool, 64 GB OS disk.
# Quota there is 10 vCPUs; D4as_v4 3+3 (24 vCPUs) was rejected, B-series not allowed for AKS.
aks_system_node_count     = 1
aks_system_vm_size        = "Standard_D2als_v6"
aks_os_disk_size_gb       = 64
aks_enable_user_node_pool = false
aks_user_node_count       = 1 # used only if the user pool is enabled
aks_user_vm_size          = "Standard_D2als_v6"
aks_service_cidr          = "10.250.0.0/16"
aks_dns_service_ip        = "10.250.0.10"

# [DISABLED] Bootstrap layer app identity. AcrPush now goes to github-app-publisher
# (main.tf), and the production pipeline identity cannot read this state account.
# bootstrap_state = {
#   resource_group_name  = "tfstate-rg"
#   storage_account_name = "tfstatedj0qlo"
#   container_name       = "tfstate"
#   key                  = "terraform.bootstrap.tfstate"
# }

# Extra principals that need AcrPush (optional)
acr_push_principal_ids = []

# Argo CD
enable_argocd              = true
argocd_chart_version       = "10.20.0"
argocd_server_service_type = "ClusterIP" # kubectl port-forward svc/argocd-server -n argocd 8080:443

# App deployed by Argo CD (Git repo with the Kubernetes manifests / Helm chart).
# Leave argocd_app_repo_url empty to install Argo CD only.
argocd_app_name            = "gamezone"
argocd_app_repo_url        = ""  # TODO: e.g. "https://github.com/<org>/<gitops-or-app-repo>.git"
argocd_app_repo_path       = "." # TODO: folder with the manifests, e.g. "k8s/prod"
argocd_app_target_revision = "main"
argocd_app_namespace       = "gamezone"
# Private repo: set TF_VAR_argocd_app_repo_username / TF_VAR_argocd_app_repo_password (CI secret)

# Tags
tags = {
  Environment = "prod"
  ManagedBy   = "Terraform"
  Project     = "Reusability"
  Criticality = "High"
}
