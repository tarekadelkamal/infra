#############################
# Resource Group
#############################
variable "resource_group_name" {
  type        = string
  description = "Existing resource group (created by global/; read, not managed). GitHub variable RESOURCE_GROUP_NAME."
}

variable "location" {
  type        = string
  description = "Azure region. GitHub variable LOCATION (also read by global/ for the resource group's region). No default: the GitHub environment is the only source."

  # In CI an unset GitHub variable arrives as an empty string, not as a missing value
  validation {
    condition     = trimspace(var.location) != ""
    error_message = "location is empty: set the LOCATION variable in the infra repo's GitHub environment (locally: export TF_VAR_location)."
  }
}

#############################
# Network
#############################
variable "vnet_name" {
  type        = string
  description = "Name of the Virtual Network"
}

variable "vnet_address_space" {
  type        = list(string)
  description = "Address space for the Virtual Network"
}

variable "subnets" {
  type = map(object({
    address_prefix = string
    associate_nsg  = optional(bool, true)
  }))
  description = "Map of subnets to create"
}

variable "nsg_name" {
  type        = string
  description = "Name of the Network Security Group"
  default     = "nsg-default"
}

#############################
# Azure Container Registry (ACR)
#############################
variable "acr_name" {
  type        = string
  description = "Globally unique name for the Azure Container Registry. GitHub variable ACR_NAME."
}

variable "acr_sku" {
  type        = string
  description = "ACR SKU (Basic, Standard, Premium)"
  default     = "Standard"
}

variable "acr_admin_enabled" {
  type        = bool
  description = "Enable admin user on ACR"
  default     = false
}

#############################
# AKS Variables
#############################
variable "aks_name" {
  type        = string
  description = "Name of the AKS cluster. GitHub variable AKS_NAME."
}

variable "aks_dns_prefix" {
  type        = string
  description = "DNS prefix for the AKS cluster"
}

variable "aks_kubernetes_version" {
  type        = string
  description = "Kubernetes version"
  default     = "1.35.9"
}

variable "aks_system_node_count" {
  type        = number
  description = "System node pool count"
  default     = 2
}

variable "aks_system_vm_size" {
  type        = string
  description = "VM size for system node pool"
  default     = "Standard_D2s_v3"
}

variable "aks_enable_user_node_pool" {
  type        = bool
  description = "Enable separate user node pool"
  default     = false
}

variable "aks_user_node_count" {
  type        = number
  description = "User node pool count"
  default     = 2
}

variable "aks_user_vm_size" {
  type        = string
  description = "VM size for user node pool"
  default     = "Standard_D4s_v3"
}

variable "aks_os_disk_size_gb" {
  type        = number
  description = "Node OS disk size in GB"
  default     = 128
}

variable "aks_network_plugin" {
  type        = string
  description = "Network plugin ('azure' or 'kubenet')"
  default     = "azure"
}

variable "aks_network_policy" {
  type        = string
  description = "Network policy ('azure' or 'calico')"
  default     = "azure"
}

variable "aks_service_cidr" {
  type        = string
  description = "CIDR range for Kubernetes services"
  default     = "10.100.0.0/16"
}

variable "aks_dns_service_ip" {
  type        = string
  description = "IP for the Kubernetes DNS service"
  default     = "10.100.0.10"
}

variable "aks_log_analytics_workspace_id" {
  type        = string
  description = "Log Analytics Workspace ID for AKS monitoring"
  default     = null
}

#############################
# Tags
#############################
variable "tags" {
  type        = map(string)
  description = "Resource tags"
  default     = {}
}

#############################
# Extra ACR push access
#############################
variable "acr_push_principal_ids" {
  type        = list(string)
  description = "Extra object IDs granted AcrPush on the ACR (the app publisher identity gets it separately)."
  default     = []
}

#############################
# App repo: publisher identity + GitHub environment variables
# Values come from the infra repo's GitHub environment (production / dev) as TF_VAR_<name>.
#############################
variable "app_publisher_name" {
  type        = string
  description = "Display name of the Entra app the app repo logs in as (set in terraform.tfvars, one per environment)."
}

variable "image_repository" {
  type        = string
  description = "Image repository inside the ACR the app pushes to (e.g. gamezone). GitHub variable IMAGE_REPOSITORY."
}

variable "app_namespace" {
  type        = string
  description = "Kubernetes namespace the app is deployed into. GitHub variable APP_NAMESPACE."
}

variable "github_owner" {
  type        = string
  description = "GitHub user or organization that owns the app repo. GitHub variable OWNER_GITHUB."
}

variable "app_repo_name" {
  type        = string
  description = "Name of the app repository (without the owner). GitHub variable APP_REPO_NAME."
}

variable "app_environment_name" {
  type        = string
  description = "Existing GitHub environment in the app repo that receives the variables."
  default     = "production"
}

variable "github_token" {
  type        = string
  description = "Fine-grained PAT for the app repo (Variables + Environments read/write). Secret TF_VAR_GITHUB_TOKEN."
  sensitive   = true
  ephemeral   = true # used only by the github provider; never written to the plan file or state
}

variable "app_federated_subject" {
  type        = string
  description = "Exact OIDC subject for the app repo. Null/empty = register both the classic (repo:<owner>/<repo>:environment:<env>) and the ID-based (repo:<owner>@<id>/<repo>@<id>:environment:<env>) subjects."
  default     = null
}

#############################
# Argo CD (GitOps)
#############################
variable "enable_argocd" {
  type        = bool
  description = "Install Argo CD on the AKS cluster."
  default     = true
}

variable "argocd_chart_version" {
  type        = string
  description = "Version of the argo-cd Helm chart."
  default     = "10.20.0"
}

variable "argocd_server_service_type" {
  type        = string
  description = "ClusterIP (access with kubectl port-forward) or LoadBalancer (public UI)."
  default     = "ClusterIP"
}

variable "argocd_app_name" {
  type        = string
  description = "Name of the Argo CD Application for the app."
  default     = "gamezone"
}

variable "argocd_app_repo_url" {
  type        = string
  description = "GitOps repo Argo CD deploys from (Kubernetes manifests / Helm chart). GitHub variable GITOPS_REPO_URL. Empty = install Argo CD only, no Application."
  default     = ""

  validation {
    condition     = var.argocd_app_repo_url == "" || can(regex("^(https://|ssh://|git@)\\S+$", var.argocd_app_repo_url))
    error_message = "argocd_app_repo_url (GitHub variable GITOPS_REPO_URL) must be a Git URL without spaces, such as https://github.com/<owner>/<gitops-repo>.git, or empty to install Argo CD only."
  }
}

variable "argocd_app_repo_path" {
  type        = string
  description = "Folder inside the GitOps repo that Argo CD syncs (manifests or Helm chart). GitHub variable GITOPS_REPO_PATH. \".\" = repo root."
  default     = "."

  validation {
    condition = (
      var.argocd_app_repo_path != "" &&
      trimspace(var.argocd_app_repo_path) == var.argocd_app_repo_path &&
      !startswith(var.argocd_app_repo_path, "/") &&
      !strcontains(var.argocd_app_repo_path, "..")
    )
    error_message = "argocd_app_repo_path (GitHub variable GITOPS_REPO_PATH) must be a folder relative to the GitOps repo root, such as k8s/prod, or \".\" for the root: no leading /, no .., no surrounding spaces."
  }
}

variable "argocd_app_values_file" {
  type        = string
  description = "Helm values file in argocd_app_repo_path that Argo CD applies and the app workflow writes each new image into (e.g. values-production.yaml). GitHub variable GITOPS_VALUES_FILE. Empty = the chart's values.yaml only."
  default     = ""

  validation {
    condition = var.argocd_app_values_file == "" || (
      can(regex("^[^/\\s]\\S*\\.ya?ml$", var.argocd_app_values_file)) &&
      !strcontains(var.argocd_app_values_file, "..")
    )
    error_message = "argocd_app_values_file (GitHub variable GITOPS_VALUES_FILE) must be a .yaml or .yml file relative to GITOPS_REPO_PATH, such as values-production.yaml (no leading /, no .., no spaces), or empty."
  }
}

variable "argocd_app_target_revision" {
  type        = string
  description = "Git branch / tag / commit to track."
  default     = "main"
}

variable "argocd_app_namespace" {
  type        = string
  description = "Kubernetes namespace the app is deployed into."
  default     = "gamezone"
}

variable "argocd_app_repo_username" {
  type        = string
  description = "Username for a private repo (any non-empty value works with a GitHub PAT). Null = public repo."
  default     = null
}

variable "argocd_app_repo_password" {
  type        = string
  description = "Password / PAT for a private repo. Null = public repo. Pass via TF_VAR_argocd_app_repo_password, never in tfvars."
  default     = null
  sensitive   = true
}
