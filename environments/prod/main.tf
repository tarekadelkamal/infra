#############################
# Azure Resource Group (created manually; the pipeline identity only has
# Contributor on it, so Terraform reads it instead of managing it)
#############################
data "azurerm_resource_group" "this" {
  name = var.resource_group_name
}

data "azurerm_client_config" "current" {}

data "azuread_client_config" "current" {}

#############################
# Network (VNet, Subnets, NSGs)
#############################
module "network" {
  source = "../../modules/network"

  resource_group_name = data.azurerm_resource_group.this.name
  location            = var.location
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
#   resource_group_name      = data.azurerm_resource_group.this.name
#   location                 = var.location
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
  resource_group_name = data.azurerm_resource_group.this.name
  location            = var.location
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
#   resource_group_name  = data.azurerm_resource_group.this.name
#   location             = var.location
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

  cluster_name        = var.aks_name
  location            = var.location
  resource_group_name = data.azurerm_resource_group.this.name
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
  principal_type       = "ServicePrincipal"

  # the kubelet identity is created in the same apply and may not have
  # replicated in Entra ID yet
  skip_service_principal_aad_check = true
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
# App publisher identity (app repo -> Azure via GitHub OIDC, no secret)
# Created with Application.ReadWrite.OwnedBy: the pipeline app owns what it creates.
#############################
# GitHub sends one of two subject formats, depending on account/repo settings:
#   repo:<owner>/<repo>:environment:<env>                        (classic)
#   repo:<owner>@<owner-id>/<repo>@<repo-id>:environment:<env>   (ID-based; this account's infra repo uses it)
# Both are registered, so the app repo can log in either way, unless
# app_federated_subject overrides them with one exact subject.
data "github_user" "app_owner" {
  username = var.github_owner

  lifecycle {
    postcondition {
      condition     = self.id != null && self.id != ""
      error_message = "GitHub user/organization '${var.github_owner}' was not found. Check the OWNER_GITHUB variable."
    }
  }
}

# The provider returns empty attributes (no error) when the repo is missing
# OR the token cannot see it, so fail here with a clear message instead.
data "github_repository" "app" {
  full_name = "${var.github_owner}/${var.app_repo_name}"

  lifecycle {
    postcondition {
      condition     = self.repo_id != null
      error_message = "App repo '${var.github_owner}/${var.app_repo_name}' not found with TF_VAR_GITHUB_TOKEN. Check that APP_REPO_NAME is only the repo name (no owner/URL), and that the fine-grained token's resource owner is '${var.github_owner}' and its repository access includes this repo (Variables + Environments: read and write)."
    }
  }
}

locals {
  app_subject_overridden = try(trimspace(var.app_federated_subject), "") != ""

  app_federated_subject = coalesce(
    var.app_federated_subject,
    "repo:${var.github_owner}/${var.app_repo_name}:environment:${var.app_environment_name}"
  )

  app_federated_subject_id_based = join("", [
    "repo:${var.github_owner}@${data.github_user.app_owner.id}",
    "/${var.app_repo_name}@${data.github_repository.app.repo_id}",
    ":environment:${var.app_environment_name}",
  ])
}

resource "azuread_application" "app_publisher" {
  display_name     = "github-app-publisher"
  sign_in_audience = "AzureADMyOrg" # single tenant
  owners           = [data.azuread_client_config.current.object_id]
}

resource "azuread_service_principal" "app_publisher" {
  client_id = azuread_application.app_publisher.client_id
  owners    = [data.azuread_client_config.current.object_id]
}

resource "azuread_application_federated_identity_credential" "app_publisher" {
  application_id = azuread_application.app_publisher.id
  display_name   = "github-${var.app_repo_name}-${var.app_environment_name}"
  description    = "GitHub Actions: ${local.app_federated_subject}"
  issuer         = "https://token.actions.githubusercontent.com"
  audiences      = ["api://AzureADTokenExchange"]
  subject        = local.app_federated_subject
}

resource "azuread_application_federated_identity_credential" "app_publisher_id_based" {
  count = local.app_subject_overridden ? 0 : 1

  application_id = azuread_application.app_publisher.id
  display_name   = "github-${var.app_repo_name}-${var.app_environment_name}-ids"
  description    = "GitHub Actions (ID-based subject): ${local.app_federated_subject_id_based}"
  issuer         = "https://token.actions.githubusercontent.com"
  audiences      = ["api://AzureADTokenExchange"]
  subject        = local.app_federated_subject_id_based
}

# Lets the app repo's workflow `docker push` to the registry.
# Allowed by the RBAC Administrator condition (AcrPush / AcrPull only).
resource "azurerm_role_assignment" "app_publisher_acr_push" {
  scope                = module.acr.acr_id
  role_definition_name = "AcrPush"
  principal_id         = azuread_service_principal.app_publisher.object_id
  principal_type       = "ServicePrincipal"

  # new service principal: may not have replicated in Entra ID yet
  skip_service_principal_aad_check = true
}

#############################
# Publish identifiers to the app repo's GitHub environment (no secrets).
# The repo and the environment already exist; Terraform only manages these variables.
#############################
locals {
  app_repo_variables = {
    AZURE_CLIENT_ID       = azuread_application.app_publisher.client_id
    AZURE_TENANT_ID       = data.azuread_client_config.current.tenant_id
    AZURE_SUBSCRIPTION_ID = data.azurerm_client_config.current.subscription_id
    ACR_LOGIN_SERVER      = module.acr.login_server
    ACR_NAME              = module.acr.acr_name
    IMAGE_REPOSITORY      = var.image_repository
    AKS_CLUSTER_NAME      = module.aks.cluster_name
    AKS_RESOURCE_GROUP    = data.azurerm_resource_group.this.name
    AKS_NAMESPACE         = var.app_namespace
  }
}

resource "github_actions_environment_variable" "app" {
  for_each = local.app_repo_variables

  repository    = var.app_repo_name
  environment   = var.app_environment_name
  variable_name = each.key
  value         = each.value

  # publish only once everything the app workflow needs is in place
  depends_on = [
    module.acr,
    module.aks,
    azuread_service_principal.app_publisher,
    azuread_application_federated_identity_credential.app_publisher,
    azuread_application_federated_identity_credential.app_publisher_id_based,
    azurerm_role_assignment.app_publisher_acr_push,
    azurerm_role_assignment.aks_acr_pull,
  ]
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
