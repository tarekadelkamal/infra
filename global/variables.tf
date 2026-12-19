variable "resource_group_name" {
  description = "Name of the resource group that contains the Terraform state storage."
  type        = string
  default     = "tfstate-rg"
}

variable "infra_repo" {
  description = "This infra repo as <owner>/<repo>. The resource group names and regions are read from its `production` and `dev` GitHub environments (RESOURCE_GROUP_NAME, LOCATION)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.infra_repo))
    error_message = "infra_repo must look like <owner>/<repo>, e.g. my-org/infra."
  }
}

variable "storage_account_name" {
  description = "Globally unique storage account name for the state (e.g. tfstateouf2a8, the name environments/prod/backend.tf expects)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{3,24}$", var.storage_account_name))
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

# Name and region: RESOURCE_GROUP_NAME / LOCATION of the infra repo's `production` environment
variable "production_tags" {
  description = "Tags for the production resource group."
  type        = map(string)
  default = {
    Environment = "production"
    ManagedBy   = "Terraform (global)"
  }
}

#############################
# Dev prerequisites (same shape as production)
#############################
variable "enable_dev" {
  description = "Also prepare dev: read the `dev` GitHub environment and create its resource group and pipeline roles. False = production only. Once dev exists, turning this off makes the plan fail (prevent_destroy) instead of deleting the group."
  type        = bool
  default     = false
}

# Name and region: RESOURCE_GROUP_NAME / LOCATION of the infra repo's `dev` environment
variable "dev_tags" {
  description = "Tags for the dev resource group."
  type        = map(string)
  default = {
    Environment = "dev"
    ManagedBy   = "Terraform (global)"
  }
}

variable "dev_pipeline_principal_object_id" {
  description = "Object ID of the service principal the dev workflow logs in as. Null = the production pipeline (pipeline_principal_object_id). A separate principal keeps dev runs from holding roles on production."
  type        = string
  default     = null

  validation {
    condition     = var.dev_pipeline_principal_object_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.dev_pipeline_principal_object_id))
    error_message = "dev_pipeline_principal_object_id must be a GUID (the service principal's object ID) or null."
  }
}
