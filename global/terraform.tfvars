# Run once by a human (az login as a subscription Owner): terraform init && terraform apply
# State for this layer stays local (global/terraform.tfstate, git-ignored): keep it safe.

# ---- State storage --------------------------------------------------------
resource_group_name = "rg-portfolio-prod"
location            = "East US"
container_name      = "tfstate"

# Exact name expected by environments/prod/backend.tf
storage_account_name = "tfstateouf2a8"

# ---- Production prerequisites ---------------------------------------------
# github-terraform-infra service principal (object ID, not the client ID):
#   az ad sp show --id <client-id> --query id -o tsv
pipeline_principal_object_id = "aee16070-e23d-42fd-ab48-5dbba8000b91"

# MUST equal RESOURCE_GROUP_NAME in the infra repo's `production` environment
production_resource_group_name = "rg-app-prod"
production_location            = "East US"

# ---- Optional extra access -------------------------------------------------
# People/groups that need state access for local runs (account scope)
state_data_contributor_object_ids = []
# Other identities that need the state container only
state_container_data_contributor_object_ids = []
