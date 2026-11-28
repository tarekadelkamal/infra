output "tenant_id" {
  description = "Entra ID tenant ID (AZURE_TENANT_ID)."
  value       = data.azurerm_client_config.current.tenant_id
}

output "subscription_id" {
  description = "Subscription ID (AZURE_SUBSCRIPTION_ID)."
  value       = data.azurerm_subscription.current.subscription_id
}

output "bootstrap_identity" {
  description = "Identity used by the bootstrap workflow."
  value = {
    name         = module.bootstrap_identity.name
    client_id    = module.bootstrap_identity.client_id
    principal_id = module.bootstrap_identity.principal_id
  }
}

# Read by environments/<env> through terraform_remote_state: keep the shape stable.
output "infra_identities" {
  description = "Per-environment identities used by the infra workflow."
  value = {
    for env, m in module.infra_identity : env => {
      name         = m.name
      client_id    = m.client_id
      principal_id = m.principal_id
    }
  }
}

# Read by environments/<env> through terraform_remote_state to grant AcrPush: keep the shape stable.
output "app_identities" {
  description = "Per-environment identities used by the app workflow."
  value = {
    for env, m in module.app_identity : env => {
      name         = m.name
      client_id    = m.client_id
      principal_id = m.principal_id
    }
  }
}

output "github_configuration" {
  description = "Variables to create in GitHub (Settings > Secrets and variables > Actions > Variables)."
  value = {
    (local.infra_repo) = {
      repository_variables = {
        AZURE_TENANT_ID           = data.azurerm_client_config.current.tenant_id
        AZURE_SUBSCRIPTION_ID     = data.azurerm_subscription.current.subscription_id
        BOOTSTRAP_AZURE_CLIENT_ID = module.bootstrap_identity.client_id
      }
      environment_variables = {
        for env, m in module.infra_identity : env => { AZURE_CLIENT_ID = m.client_id }
      }
    }
    (local.app_repo) = {
      repository_variables = {
        AZURE_TENANT_ID       = data.azurerm_client_config.current.tenant_id
        AZURE_SUBSCRIPTION_ID = data.azurerm_subscription.current.subscription_id
      }
      environment_variables = {
        for env, m in module.app_identity : env => { AZURE_CLIENT_ID = m.client_id }
      }
    }
  }
}
