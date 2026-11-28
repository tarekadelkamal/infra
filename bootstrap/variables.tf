variable "subscription_id" {
  type        = string
  description = "Azure Subscription ID"
}

variable "location" {
  type        = string
  description = "Azure region for the identities."
  default     = "East US"
}

variable "identity_resource_group_name" {
  type        = string
  description = "Resource group that holds the CI/CD managed identities."
  default     = "rg-cicd-identities"
}

variable "name_prefix" {
  type        = string
  description = "Prefix for identity names (e.g. id-gh-infra-dev)."
  default     = "id-gh"
}

#############################
# GitHub
#############################
variable "github_owner" {
  type        = string
  description = "GitHub user or organization that owns the repos."

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9-]*$", var.github_owner))
    error_message = "Set github_owner to your GitHub user/organization name."
  }
}

variable "infra_repo_name" {
  type        = string
  description = "Name of the infra (Terraform) repository."
}

variable "app_repo_name" {
  type        = string
  description = "Name of the application repository."
}

variable "environments" {
  type        = list(string)
  description = "Environments that get their own infra + app identity. Must match the GitHub environment names."
  default     = ["dev", "stg", "prod"]
}

variable "bootstrap_github_environment" {
  type        = string
  description = "GitHub environment (with required reviewers) used by the bootstrap apply job."
  default     = "bootstrap"
}

#############################
# Terraform state storage (created by global/)
#############################
variable "tfstate_resource_group_name" {
  type        = string
  description = "Resource group of the Terraform state storage account."
  default     = "tfstate-rg"
}

# [DISABLED] the storage account name is now read from backend.tf (see local.tfstate_storage_account_name in main.tf)
# variable "tfstate_storage_account_name" {
#   type        = string
#   description = "Terraform state storage account (output of global/)."
# }

variable "tfstate_container_name" {
  type        = string
  description = "Blob container holding the state files."
  default     = "tfstate"
}

variable "tags" {
  type        = map(string)
  description = "Tags for the bootstrap resources."
  default     = {}
}

variable "storage_account_name" {
  type        = string
  description = "Terraform state storage account (output of global/)."
}
