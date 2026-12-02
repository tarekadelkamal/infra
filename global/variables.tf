variable "resource_group_name" {
  description = "Name of the resource group that contains the Terraform state storage."
  type        = string
  default     = "tfstate-rg"
}

variable "location" {
  description = "Azure region where the Terraform state resources are created."
  type        = string
  default     = "East US"
}

variable "storage_account_name_prefix" {
  description = "Lowercase alphanumeric prefix for the globally unique storage account name."
  type        = string
  default     = "tfstate"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.storage_account_name_prefix)) && length(var.storage_account_name_prefix) >= 1 && length(var.storage_account_name_prefix) <= 18
    error_message = "storage_account_name_prefix must be 1-18 lowercase letters or numbers."
  }
}

variable "storage_account_name" {
  description = "Exact storage account name (e.g. tfstateouf2a8, the name environments/prod/backend.tf expects). Null = prefix + random suffix."
  type        = string
  default     = null

  validation {
    condition     = var.storage_account_name == null || can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
    error_message = "storage_account_name must be 3-24 lowercase letters or numbers."
  }
}

variable "container_name" {
  description = "Name of the private blob container used for Terraform state."
  type        = string
  default     = "tfstate"
}

variable "tags" {
  description = "Tags applied to the remote state backend resources."
  type        = map(string)
  default = {
    Scope     = "global"
    Purpose   = "TerraformRemoteState"
    ManagedBy = "Terraform"
  }
}

variable "state_data_contributor_object_ids" {
  description = "Extra Entra ID object IDs (users/groups) that need to read/write Terraform state. The identity running this layer is always added."
  type        = list(string)
  default     = []
}

variable "state_container_data_contributor_object_ids" {
  description = "Extra object IDs granted Storage Blob Data Contributor on the state container only (the pipeline principal is added automatically)."
  type        = list(string)
  default     = []
}

#############################
# Production prerequisites
#############################
variable "pipeline_principal_object_id" {
  description = "Object ID of the github-terraform-infra service principal (az ad sp show --id <client-id> --query id -o tsv). Not the client ID."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.pipeline_principal_object_id))
    error_message = "pipeline_principal_object_id must be a GUID (the service principal's object ID)."
  }
}

variable "production_resource_group_name" {
  description = "Production resource group. Must equal RESOURCE_GROUP_NAME in the infra repo's production environment."
  type        = string
}

variable "production_location" {
  description = "Region of the production resource group."
  type        = string
  default     = "East US"
}

variable "production_tags" {
  description = "Tags for the production resource group."
  type        = map(string)
  default = {
    Environment = "production"
    ManagedBy   = "Terraform (global)"
  }
}

variable "subscription_id" {
  type        = string
  description = "Azure Subscription ID"
  default     = "bab79429-6d4a-482f-9cb9-e76d165fd4ae"
}
