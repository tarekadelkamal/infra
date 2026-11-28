#############################
# Azure Resource Group
#############################
module "resource_group" {
  source   = "../../modules/resource-group"
  name     = var.resource_group_name
  location = var.location
  tags     = var.tags
}

#############################
# Network (VNet, Subnets, NSGs)
#############################
module "network" {
  source = "../../modules/network"

  resource_group_name = module.resource_group.name
  location            = module.resource_group.location
  vnet_name           = var.vnet_name
  address_space       = var.vnet_address_space
  nsg_name            = var.nsg_name
  allowed_ssh_cidr    = var.allowed_ssh_cidr # null = no SSH rule (no VM any more)
  subnets             = var.subnets
  tags                = var.tags
}

# #############################
# # [DISABLED - not needed for the AKS + Argo CD deployment] Storage Account
# #############################
# module "storage" {
#   source = "../../modules/storage"
#
#   resource_group_name      = module.resource_group.name
#   location                 = module.resource_group.location
#   storage_account_name     = var.storage_account_name
#   account_tier             = var.storage_account_tier
#   account_replication_type = var.storage_account_replication_type
#   container_name           = var.storage_container_name
#   tags                     = var.tags
# }
#
#############################
# Azure Container Registry (ACR)
#############################
module "acr" {
  source = "../../modules/acr"

  acr_name            = var.acr_name
  resource_group_name = module.resource_group.name
  location            = module.resource_group.location
  sku                 = var.acr_sku
  admin_enabled       = var.acr_admin_enabled
  tags                = var.tags
}

# #############################
# # [DISABLED - not needed for the AKS + Argo CD deployment] Virtual Machine
# #############################
# module "virtual_machine" {
#   source = "../../modules/virtual-machine"
#
#   vm_name              = var.vm_name
#   resource_group_name  = module.resource_group.name
#   location             = module.resource_group.location
#   subnet_id            = module.network.subnet_ids["vm"]
#   vm_size              = var.vm_size
#   enable_public_ip     = var.vm_enable_public_ip
#   admin_username       = var.vm_admin_username
#   admin_password       = var.vm_admin_password
#   admin_ssh_public_key = var.vm_admin_ssh_public_key
#   os_disk_type         = var.vm_os_disk_type
#   os_disk_size_gb      = var.vm_os_disk_size_gb
#   tags                 = var.tags
# }
#
#############################
# AKS Cluster
#############################
module "aks" {
  source = "../../modules/aks"

  cluster_name        = var.aks_cluster_name
  location            = module.resource_group.location
  resource_group_name = module.resource_group.name
  dns_prefix          = var.aks_dns_prefix
  kubernetes_version  = var.aks_kubernetes_version

  # Node pools
  system_node_count     = var.aks_system_node_count
  system_vm_size        = var.aks_system_vm_size
  enable_user_node_pool = var.aks_enable_user_node_pool
  user_node_count       = var.aks_user_node_count
  user_vm_size          = var.aks_user_vm_size
  os_disk_size_gb       = var.aks_os_disk_size_gb

  # Networking
  aks_subnet_id  = module.network.subnet_ids["aks"]
  network_plugin = var.aks_network_plugin
  network_policy = var.aks_network_policy
  service_cidr   = var.aks_service_cidr
  dns_service_ip = var.aks_dns_service_ip

  # Monitoring
  log_analytics_workspace_id = var.aks_log_analytics_workspace_id

  tags = var.tags
}

#############################
# AKS to ACR Role Assignment (AcrPull)
#############################
resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                = module.acr.acr_id
  role_definition_name = "AcrPull"
  principal_id         = module.aks.kubelet_identity[0].object_id
}

#############################
# Bootstrap layer outputs (CI/CD identities)
# Reads bootstrap/ state to find this environment's app identity.
#############################
data "terraform_remote_state" "bootstrap" {
  count   = var.bootstrap_state != null ? 1 : 0
  backend = "azurerm"

  config = merge(var.bootstrap_state, { use_azuread_auth = true })
}

locals {
  bootstrap_app_principal_id = try(
    data.terraform_remote_state.bootstrap[0].outputs.app_identities[var.environment].principal_id,
    null
  )

  # app identity from bootstrap + any extra principals from tfvars
  acr_push_principal_ids = distinct(compact(concat(
    var.acr_push_principal_ids,
    [local.bootstrap_app_principal_id]
  )))
}

#############################
# ACR push access for the app's CI pipeline (OIDC)
# Lets the app repo's GitHub Actions workflow `docker push` to the registry.
#############################
resource "azurerm_role_assignment" "acr_push" {
  for_each = toset(local.acr_push_principal_ids)

  scope                = module.acr.acr_id
  role_definition_name = "AcrPush"
  principal_id         = each.value
  principal_type       = "ServicePrincipal"
}

#############################
# Argo CD (GitOps) on AKS
# Installs Argo CD and, if argocd_app_repo_url is set, an Application that
# continuously deploys the app manifests from Git into this cluster.
#############################
module "argocd" {
  source = "../../modules/argocd"
  count  = var.enable_argocd ? 1 : 0

  chart_version       = var.argocd_chart_version
  server_service_type = var.argocd_server_service_type

  app_name            = var.argocd_app_name
  app_repo_url        = var.argocd_app_repo_url
  app_repo_path       = var.argocd_app_repo_path
  app_target_revision = var.argocd_app_target_revision
  app_namespace       = var.argocd_app_namespace
  app_repo_username   = var.argocd_app_repo_username
  app_repo_password   = var.argocd_app_repo_password

  # AKS (and the ACR pull permission) must exist before Argo CD deploys workloads
  depends_on = [module.aks, azurerm_role_assignment.aks_acr_pull]
}
