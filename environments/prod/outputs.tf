output "resource_group_name" {
  description = "Name of the Resource Group"
  value       = data.azurerm_resource_group.this.name
}

output "resource_group_id" {
  description = "ID of the Resource Group"
  value       = data.azurerm_resource_group.this.id
}

output "vnet_id" {
  description = "ID of the Virtual Network"
  value       = module.network.vnet_id
}

output "subnet_ids" {
  description = "Subnet IDs map"
  value       = module.network.subnet_ids
}

output "nsg_id" {
  description = "NSG ID"
  value       = module.network.nsg_id
}

# [DISABLED - not needed for AKS + Argo CD]
# output "storage_account_name" {
#   description = "Storage account name"
#   value       = module.storage.storage_account_name
# }

# [DISABLED - not needed for AKS + Argo CD]
# output "storage_account_id" {
#   description = "Storage account ID"
#   value       = module.storage.storage_account_id
# }

output "acr_name" {
  description = "ACR name"
  value       = module.acr.acr_name
}

output "acr_login_server" {
  description = "ACR login server URL"
  value       = module.acr.login_server
}

# [DISABLED - not needed for AKS + Argo CD]
# output "vm_id" {
#   description = "Virtual Machine ID"
#   value       = module.virtual_machine.vm_id
# }

# [DISABLED - not needed for AKS + Argo CD]
# output "vm_name" {
#   description = "Virtual Machine name"
#   value       = module.virtual_machine.vm_name
# }

# [DISABLED - not needed for AKS + Argo CD]
# output "vm_private_ip" {
#   description = "Virtual Machine private IP"
#   value       = module.virtual_machine.private_ip_address
# }

# [DISABLED - not needed for AKS + Argo CD]
# output "vm_public_ip" {
#   description = "Virtual Machine public IP"
#   value       = module.virtual_machine.public_ip_address
# }

output "aks_cluster_name" {
  description = "AKS Cluster name"
  value       = module.aks.cluster_name
}

output "aks_cluster_id" {
  description = "AKS Cluster ID"
  value       = module.aks.cluster_id
}

output "aks_host" {
  description = "AKS Cluster API server endpoint"
  value       = module.aks.host
  sensitive   = true
}

output "argocd_namespace" {
  description = "Namespace Argo CD is installed in (null if disabled)"
  value       = var.enable_argocd ? module.argocd[0].namespace : null
}

output "argocd_application" {
  description = "Argo CD Application bootstrapped for the app (null if none)"
  value       = var.enable_argocd ? module.argocd[0].application_name : null
}

output "get_credentials_command" {
  description = "Command to fetch kubeconfig for the cluster"
  value       = "az aks get-credentials --resource-group ${data.azurerm_resource_group.this.name} --name ${module.aks.cluster_name}"
}

output "acr_push_principal_ids" {
  description = "Principals granted AcrPush on the ACR"
  value       = local.acr_push_principal_ids
}

#############################
# Identifiers for the app pipeline (no secrets)
#############################
output "app_publisher_client_id" {
  description = "Client ID of github-app-publisher (app repo AZURE_CLIENT_ID)"
  value       = azuread_application.app_publisher.client_id
}

output "app_publisher_object_id" {
  description = "Object ID of the github-app-publisher service principal (holds AcrPush)"
  value       = azuread_service_principal.app_publisher.object_id
}

output "acr_id" {
  description = "ACR resource ID"
  value       = module.acr.acr_id
}

output "aks_name" {
  description = "AKS cluster name"
  value       = module.aks.cluster_name
}

output "kubelet_object_id" {
  description = "Object ID of the AKS kubelet identity (holds AcrPull)"
  value       = module.aks.kubelet_identity[0].object_id
}
