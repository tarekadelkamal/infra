# Run once by a human (az login as a subscription Owner): terraform init && terraform apply
# State for this layer stays local (global/terraform.tfstate, git-ignored): keep it safe.

resource_group_name = "tfstate-rg"
location            = "East US"
container_name      = "tfstate"

# Exact name expected by environments/prod/backend.tf
storage_account_name = "tfstateouf2a8"

# github-terraform-infra service principal (object ID, not the client ID):
#   az ad sp show --id <client-id> --query id -o tsv
state_container_data_contributor_object_ids = [
  "aee16070-e23d-42fd-ab48-5dbba8000b91",
]

# Extra people/groups that need state access for local runs (account scope)
state_data_contributor_object_ids = []
