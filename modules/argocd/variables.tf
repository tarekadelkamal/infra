#############################
# Argo CD
#############################
variable "namespace" {
  type        = string
  description = "Namespace Argo CD is installed into."
  default     = "argocd"
}

variable "chart_version" {
  type        = string
  description = "Version of the argo-cd Helm chart (argo-helm repo)."
  default     = "10.20.0"
}

variable "server_service_type" {
  type        = string
  description = "Service type of argocd-server. ClusterIP (use kubectl port-forward) or LoadBalancer (public UI)."
  default     = "ClusterIP"

  validation {
    condition     = contains(["ClusterIP", "LoadBalancer"], var.server_service_type)
    error_message = "Valid values: ClusterIP, LoadBalancer."
  }
}

variable "extra_values" {
  type        = list(string)
  description = "Extra YAML values documents merged into the argo-cd release."
  default     = []
}

#############################
# Bootstrap Application (app deployed by Argo CD)
# Leave app_repo_url empty to install Argo CD only.
#############################
variable "apps_chart_version" {
  type        = string
  description = "Version of the argocd-apps Helm chart (used to create the Application)."
  default     = "2.0.10"
}

variable "app_name" {
  type        = string
  description = "Name of the Argo CD Application."
  default     = "gamezone"
}

variable "app_repo_url" {
  type        = string
  description = "Git repo holding the Kubernetes manifests / Helm chart of the app. Empty = no Application is created."
  default     = ""
}

variable "app_repo_path" {
  type        = string
  description = "Path inside the repo that Argo CD syncs."
  default     = "."
}

variable "app_values_file" {
  type        = string
  description = "Helm values file in app_repo_path, applied on top of the chart's values.yaml (e.g. values-production.yaml). Empty = values.yaml only, or plain manifests."
  default     = ""
}

variable "app_target_revision" {
  type        = string
  description = "Git branch, tag or commit to track."
  default     = "main"
}

variable "app_namespace" {
  type        = string
  description = "Kubernetes namespace the app is deployed into (created automatically)."
  default     = "gamezone"
}

variable "app_repo_username" {
  type        = string
  description = "Username for a private app repo (any non-empty value for a GitHub PAT). Null = public repo."
  default     = null
}

variable "app_repo_password" {
  type        = string
  description = "Password / personal access token for a private app repo. Null = public repo. Stored in Terraform state."
  default     = null
  sensitive   = true
}
