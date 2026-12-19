# Run once by a human (az login as a subscription Owner):
#   export ARM_SUBSCRIPTION_ID=<subscription-id>   # the subscription comes only from here
#   export GITHUB_TOKEN=<fine-grained PAT: infra repo only, Environments: Read-only>
#   terraform init && terraform apply
# State for this layer stays local (global/terraform.tfstate, git-ignored): keep it safe.

# ---- GitHub settings board ------------------------------------------------
# Resource group names and regions are NOT set here: they are read from this
# repo's `production` and `dev` GitHub environments (RESOURCE_GROUP_NAME, LOCATION),
# the same values the infra workflows use.
infra_repo = "tarekadelkamal/infra"

# ---- State storage (region: LOCATION of `production`) --------------------
resource_group_name = "rg-portfolio-prod"
container_name      = "tfstate"

# Exact name expected by environments/prod/backend.tf
storage_account_name = "tfstateouf2a8"

# ---- Production prerequisites ---------------------------------------------
# github-terraform-infra service principal (object ID, not the client ID):
#   az ad sp show --id <client-id> --query id -o tsv
pipeline_principal_object_id = "aee16070-e23d-42fd-ab48-5dbba8000b91"

# ---- Dev prerequisites -----------------------------------------------------
# false = production only (no dev GitHub environment needed, no rg-app-dev).
# Set to true when you start using dev; the next apply then creates it.
enable_dev = false
# Dev workflow identity (object ID). Unset = github-terraform-infra (also holds prod roles).
# dev_pipeline_principal_object_id = "<object-id>"

# ---- Optional extra access -------------------------------------------------
# People/groups that need state access for local runs (account scope)
state_data_contributor_object_ids = []
# Other identities that need the state container only
state_container_data_contributor_object_ids = []
