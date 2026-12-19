output "resource_group_name" {
  description = "Name of the resource group containing the Terraform remote state storage."
  value       = azurerm_resource_group.tfstate.name
}

output "resource_group_id" {
  description = "ID of the resource group containing the Terraform remote state storage."
  value       = azurerm_resource_group.tfstate.id
}

output "storage_account_name" {
  description = "Name of the Terraform remote state storage account."
  value       = azurerm_storage_account.tfstate.name
}

output "storage_account_id" {
  description = "ID of the Terraform remote state storage account."
  value       = azurerm_storage_account.tfstate.id
}

output "container_name" {
  description = "Name of the private Terraform remote state blob container."
  value       = azurerm_storage_container.tfstate.name
}

output "state_data_contributors" {
  description = "Object IDs granted Storage Blob Data Contributor on the state storage account."
  value       = { for k, ra in azurerm_role_assignment.tfstate_data_contributor : k => ra.principal_id }
}

output "production_resource_group_id" {
  description = "ID of the production resource group (read by environments/prod)."
  value       = azurerm_resource_group.production.id
}

output "pipeline_role_assignments" {
  description = "Roles held by the production pipeline identity (github-terraform-infra)."
  value = {
    contributor = azurerm_role_assignment.pipeline_rg_contributor.scope
    rbac_admin  = azurerm_role_assignment.pipeline_rg_rbac_admin.scope
    state_blob  = azurerm_role_assignment.tfstate_container_data_contributor[var.pipeline_principal_object_id].scope
  }
}

output "dev_resource_group_id" {
  description = "ID of the dev resource group (read by environments/dev). Null when enable_dev = false."
  value       = one(azurerm_resource_group.dev[*].id)
}

output "dev_pipeline_role_assignments" {
  description = "Roles held by the dev pipeline identity. Null when enable_dev = false."
  value = var.enable_dev ? {
    principal   = local.dev_pipeline_principal_object_id
    contributor = one(azurerm_role_assignment.dev_pipeline_rg_contributor[*].scope)
    rbac_admin  = one(azurerm_role_assignment.dev_pipeline_rg_rbac_admin[*].scope)
    state_blob  = try(azurerm_role_assignment.tfstate_container_data_contributor[local.dev_pipeline_principal_object_id].scope, null)
  } : null
}

output "state_container_data_contributors" {
  description = "Object IDs granted Storage Blob Data Contributor on the state container only."
  value       = [for ra in azurerm_role_assignment.tfstate_container_data_contributor : ra.principal_id]
}

output "backend_config_reference" {
  description = "Reference block to copy into environment backend.tf files"
  value       = <<EOT
terraform {
  backend "azurerm" {
    resource_group_name  = "${azurerm_resource_group.tfstate.name}"
    storage_account_name = "${azurerm_storage_account.tfstate.name}"
    container_name       = "${azurerm_storage_container.tfstate.name}"
    key                  = "infra/terraform.tfstate" # prod; dev: infra/terraform.dev.tfstate
    use_oidc             = true
    use_azuread_auth     = true
  }
}
EOT
}
