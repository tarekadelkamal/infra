
output "cluster_id" {
  description = "Resource ID of the AKS cluster."
  value       = azurerm_kubernetes_cluster.this.id
}

output "cluster_name" {
  description = "Name of the AKS cluster."
  value       = azurerm_kubernetes_cluster.this.name
}

output "kube_config_raw" {
  description = "Raw kubeconfig for the cluster (admin)."
  value       = azurerm_kubernetes_cluster.this.kube_config_raw
  sensitive   = true
}

output "host" {
  description = "Kubernetes API server endpoint."
  value       = azurerm_kubernetes_cluster.this.kube_config[0].host
  sensitive   = true
}

#############################
# Connection details (used by the helm provider to install Argo CD)
# kube_admin_config is only populated when AAD RBAC is enabled; otherwise
# kube_config already carries client-certificate credentials.
#############################
locals {
  kube_credentials = try(
    azurerm_kubernetes_cluster.this.kube_admin_config[0],
    azurerm_kubernetes_cluster.this.kube_config[0]
  )
}

output "kube_client_certificate" {
  description = "Base64-encoded client certificate for the cluster."
  value       = local.kube_credentials.client_certificate
  sensitive   = true
}

output "kube_client_key" {
  description = "Base64-encoded client key for the cluster."
  value       = local.kube_credentials.client_key
  sensitive   = true
}

output "kube_cluster_ca_certificate" {
  description = "Base64-encoded cluster CA certificate."
  value       = local.kube_credentials.cluster_ca_certificate
  sensitive   = true
}

output "kubelet_identity" {
  description = "Kubelet managed identity details."
  value       = azurerm_kubernetes_cluster.this.kubelet_identity
}

output "principal_id" {
  description = "Principal ID of the cluster's system-assigned identity."
  value       = azurerm_kubernetes_cluster.this.identity[0].principal_id
}
