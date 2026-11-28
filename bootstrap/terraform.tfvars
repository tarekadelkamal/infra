subscription_id = "bab79429-6d4a-482f-9cb9-e76d165fd4ae"
location        = "East US"

identity_resource_group_name = "rg-cicd-identities"
name_prefix                  = "id-gh"

# GitHub repos allowed to log in to Azure (OIDC federated credentials)
github_owner    = "tarekadelkamal" # TODO: your GitHub user / organization
infra_repo_name = "infra"          # TODO: confirm the infra repo name
app_repo_name   = "app"            # TODO: confirm the app repo name

# GitHub environments (workflow jobs must declare `environment: <name>`)
environments                 = ["dev", "stg", "prod"]
bootstrap_github_environment = "bootstrap"

# Terraform state storage (outputs of global/)
tfstate_resource_group_name = "tfstate-rg"
# tfstate_storage_account_name -> read automatically from backend.tf (storage_account_name)
tfstate_container_name = "tfstate"

tags = {
  Scope     = "bootstrap"
  Purpose   = "CICD-Identities"
  ManagedBy = "Terraform"
}
