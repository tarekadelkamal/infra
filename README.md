# Reusable Infrastructure as Code with Terraform on Azure (ACR + AKS + Argo CD)

This repository holds the **infrastructure** side of a two-repo CI/CD setup:

| Repo | Responsibility | Pipeline auth |
| :--- | :--- | :--- |
| **infra** (this repo) | Provisions ACR + AKS and installs **Argo CD** on AKS (Terraform) | GitHub Actions → Azure via OIDC |
| **app** | Builds the container image, pushes it to ACR, updates the Kubernetes manifests in Git | GitHub Actions → Azure via OIDC |

Argo CD (running in AKS) watches the Git repo holding the app's Kubernetes manifests and keeps the cluster in sync with it (GitOps).

The repo is split into **layers**, each with its own state file and lifecycle:

| Layer | Folder | Creates | State | Run by |
| :--- | :--- | :--- | :--- | :--- |
| 0. Global | `global/` | State storage `rg-portfolio-prod / tfstateouf2a8 / tfstate` + blob data access; the dev and production resource groups and the pipeline roles on them | local (`global/terraform.tfstate`) | a human, once |
| 1. Dev | `environments/dev/` | VNet, ACR, AKS, Argo CD, app publisher identity, app repo variables (RG is read, not managed) | `tfstateouf2a8`, key `infra/terraform.dev.tfstate` | a dev workflow (not created yet), or locally (see [Dev environment](#dev-environment-environmentsdev)) |
| 1. Production | `environments/prod/` | VNet, ACR, AKS, Argo CD, app publisher identity, app repo variables (RG is read, not managed) | `tfstateouf2a8`, key `infra/terraform.tfstate` | `.github/workflows/infra.yml` as `github-terraform-infra` (see [Production pipeline](#production-pipeline-environmentsprod)) |

`environments/dev` and `environments/prod` run the **same code**: `main.tf`, `provider.tf`, `outputs.tf` and `variables.tf` are identical (except the default app repo environment, `dev` / `production`). They differ only in `backend.tf` (state key), `terraform.tfvars` (names, CIDRs, sizing) and the GitHub environment their inputs come from.

---

## Delivery Flow

```text
 app repo push ──► app CI (OIDC) ──► docker build ──► push image to ACR (AcrPush)
                                  └─► update image tag in manifests repo/folder
                                                   │
                                                   ▼
 infra repo push ─► infra CI (OIDC) ─► terraform apply ─► RG, VNet, ACR, AKS, Argo CD
                                                   │
                                Argo CD (in AKS) ◄─┘ watches Git, syncs manifests
                                                   │
                                AKS pulls image from ACR (AcrPull, kubelet identity)
```

---

## Architecture Overview

```text
infra/
├── .github/workflows/
│   └── infra.yml             # Production pipeline (environments/prod): fmt, validate, plan; apply on demand
├── global/                   # State storage + dev/prod resource groups + pipeline roles
├── modules/                  # Reusable child modules
│   ├── network/              # VNet, subnets, NSG
│   ├── acr/                  # Azure Container Registry
│   ├── aks/                  # AKS cluster & node pools
│   └── argocd/               # Argo CD Helm install + bootstrap Application
└── environments/
    ├── dev/                  # same code as prod; state key infra/terraform.dev.tfstate
    └── prod/                 # state key infra/terraform.tfstate
```

> **Removed** (in git history): the Virtual Machine, workload Storage Account, `vm`/`app` subnets and SSH NSG rule (the AKS + Argo CD deployment does not need them), the `stg` environment, and the legacy `bootstrap/` layer with its `resource-group` / `github-oidc-identity` modules (dev now uses the same identity setup as production).

---

## Resources Deployed in Each Environment

1. **Resource Group**: `rg-app-dev`, `rg-app-prod`. Both are created by `global/` and only read by the environment.
2. **Network** (`modules/network`): VNet + `aks` subnet + NSG (inbound HTTP 80 / HTTPS 443 so the app can be reached through the AKS load balancer).
3. **Azure Container Registry** (`modules/acr`): `Basic` in dev and prod. Admin user disabled; access is identity-based only.
4. **AKS** (`modules/aks`): Azure CNI cluster in the `aks` subnet, system node pool (optional user pool, off by default), auto-upgrade.
5. **AcrPull role**: AKS kubelet identity → ACR, so pods can pull images without secrets.
6. **App publisher identity**: an Entra app (`github-app-publisher-dev` / `github-app-publisher`) with a federated credential for the app repo's `dev` / `production` environment, and `AcrPush` on the ACR. Extra principals can be added with `acr_push_principal_ids`.
7. **App repo variables**: the identifiers the app workflow needs, written into the app repo's `dev` / `production` environment.
8. **Argo CD** (`modules/argocd`): installed with the official `argo-cd` Helm chart in namespace `argocd`. If `argocd_app_repo_url` is set, an Argo CD `Application` (via the `argocd-apps` chart) is created with automated sync, prune and self-heal.

---

## Environment Comparison Matrix

| Configuration | DEV | PROD |
| :--- | :--- | :--- |
| **Resource Group** | `rg-app-dev` | `rg-app-prod` |
| **VNet CIDR** | `10.10.0.0/16` | `10.30.0.0/16` |
| **AKS Subnet** | `10.10.3.0/24` | `10.30.3.0/24` |
| **Container Registry** | `Basic` | `Basic` |
| **AKS System Nodes** | 1 × `Standard_D2as_v4` (128 GB OS disk) | 1 × `Standard_D2als_v6` (64 GB OS disk) |
| **AKS User Pool** | Disabled | Disabled |
| **AKS Service CIDR** | `10.100.0.0/16` | `10.250.0.0/16` |
| **Argo CD** | Enabled | Enabled |
| **App publisher** | `github-app-publisher-dev` | `github-app-publisher` |
| **GitHub environment** (infra inputs, app repo variables) | `dev` | `production` |
| **State File Key** (`tfstateouf2a8`) | `infra/terraform.dev.tfstate` | `infra/terraform.tfstate` |

---

## Argo CD Configuration

The GitOps repo URL, folder and Helm values file are the GitHub variables `GITOPS_REPO_URL`, `GITOPS_REPO_PATH` and `GITOPS_VALUES_FILE` in the infra repo's environment (see [Inputs](#inputs)). An unset URL installs Argo CD only, an unset path means the repo root, and an unset values file means the chart's `values.yaml` only. The rest is set in each environment's `terraform.tfvars`:

```hcl
enable_argocd              = true
argocd_server_service_type = "ClusterIP"   # or "LoadBalancer" for a public UI

argocd_app_name            = "gamezone"
argocd_app_target_revision = "main"
argocd_app_namespace       = "gamezone"
```

**Private repo**: pass credentials as environment variables in CI. Do not put them in tfvars:
```bash
TF_VAR_argocd_app_repo_username=git
TF_VAR_argocd_app_repo_password=<GitHub PAT with read access>
```

**Open the Argo CD UI**:
```bash
az aks get-credentials --resource-group rg-app-dev --name aks-app-dev
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d
kubectl port-forward svc/argocd-server -n argocd 8080:443   # https://localhost:8080 (user: admin)
```

---

## CI/CD Identities

GitHub exchanges its OIDC token for an Azure token, so no client secret exists anywhere.

| Identity | Created by | Who can log in (OIDC subject) | Roles |
| :--- | :--- | :--- | :--- |
| `github-terraform-infra` (infra pipeline) | you, manually (Entra app) | infra repo, `environment:production` (and `environment:dev` once the dev workflow exists) | set by `global/`: `Contributor` + `RBAC Administrator` **limited** to `AcrPull` / `AcrPush` on each environment's resource group; `Storage Blob Data Contributor` on the tfstate container |
| `github-app-publisher` / `github-app-publisher-dev` (app pipeline) | `environments/prod` / `environments/dev` | app repo, `environment:production` / `environment:dev` | `AcrPush` on that environment's ACR |

The dev pipeline uses `github-terraform-infra` unless `global/` sets `dev_pipeline_principal_object_id` to a separate identity. A separate one keeps dev runs from holding roles on production.

The role limits use an Azure ABAC condition (`global/templates/rbac-condition.tftpl`), so no pipeline identity can grant itself `Owner`.

All backends use **Entra ID auth** (`use_azuread_auth = true`): no storage account keys are used. Anyone running Terraform locally needs `Storage Blob Data Contributor` on the state storage account. `global/` grants it to whoever applies it and to `state_data_contributor_object_ids`.

---

## Deployment Workflow

Order: **global → environments**. `global/` always comes first, because the environments keep their state in the storage it creates and read the resource groups it creates. For production, follow [Setup order](#setup-order-one-time-in-this-order).

### Step 1: Remote state storage (once, human)
```bash
az login
export ARM_SUBSCRIPTION_ID=<subscription-id>   # no subscription is hardcoded in the repo
export GITHUB_TOKEN=<fine-grained PAT: infra repo only, Environments: Read-only>
cd global
terraform init
terraform apply
```
`global/terraform.tfvars` sets the exact names (`rg-portfolio-prod` / `tfstateouf2a8` / `tfstate`) that both `environments/*/backend.tf` files expect, and `infra_repo` (`<owner>/<repo>` of this repo). The resource group names and regions are **not** in the file: `global/` reads `RESOURCE_GROUP_NAME` and `LOCATION` from this repo's `production` GitHub environment, and from `dev` when `enable_dev = true`, the same values the workflows use. With `enable_dev = false`, `global/` prepares production only. The state storage uses the `production` `LOCATION`. The apply grants `Storage Blob Data Contributor`, which `use_azuread_auth` requires:
- to **you** (the `az login` identity) and `state_data_contributor_object_ids`, on the storage account;
- to `pipeline_principal_object_id` (the `github-terraform-infra` service principal) and `state_container_data_contributor_object_ids`, on the `tfstate` container only.

The same apply also creates the **production and dev resource groups** (named and placed by `RESOURCE_GROUP_NAME` / `LOCATION` of the matching GitHub environment). On each group it gives the pipeline identity `Contributor` plus `Role Based Access Control Administrator` limited to AcrPush/AcrPull (condition in `global/templates/rbac-condition.tftpl`). See [Setup order](#setup-order-one-time-in-this-order).

Wait a few minutes for the roles to take effect before running `terraform init` in the next layer. The state of this layer is local (`global/terraform.tfstate`, git-ignored). Keep it safe, because it's the only record of what `global/` created.

### Step 2: Deploy an environment (infra workflow, or locally)

Production runs in `.github/workflows/infra.yml` (see [Production pipeline](#production-pipeline-environmentsprod)). Dev has no workflow yet (see [Dev environment](#dev-environment-environmentsdev)). Locally, for either one:
```bash
az login
export ARM_SUBSCRIPTION_ID=<subscription-id>
cd environments/dev      # or prod
# export the TF_VAR_* inputs listed in terraform.tfvars.example (never write the token to a file)
terraform init -reconfigure
terraform plan
terraform apply
```

A single `apply` creates the VNet, ACR and AKS, grants `AcrPull` (AKS kubelet), creates the app publisher identity with `AcrPush`, writes the identifiers into the app repo's environment, then installs Argo CD with the `helm` provider, which uses the new cluster's credentials.

---

## Production pipeline (`environments/prod`)

Production runs in `.github/workflows/infra.yml` as the manually created Entra app `github-terraform-infra`, which logs in with GitHub OIDC from the infra repo's `production` environment.

| Managed by Terraform | Read only (created manually) |
| :--- | :--- |
| VNet, subnet, NSG, ACR, AKS, Argo CD | Resource group |
| Entra app `github-app-publisher` + service principal + federated credential | State storage `rg-portfolio-prod / tfstateouf2a8 / tfstate` |
| `AcrPull` for the AKS kubelet identity, `AcrPush` for `github-app-publisher` (both on the ACR) | `github-terraform-infra`, its roles and Graph permission |
| Variables in the app repo's `production` environment (identifiers only) | The app repo and its `production` environment |

### Inputs

Set these in the **infra repo → Settings → Environments → `production`**. The workflow passes them to Terraform as `TF_VAR_<name>`.

| Terraform variable | GitHub name | Example |
| :--- | :--- | :--- |
| `resource_group_name` | variable `RESOURCE_GROUP_NAME` | `rg-app-prod` (`global/` creates it from this value) |
| `location` | variable `LOCATION` (required, no default) | `East US` (also the region `global/` gives the resource group) |
| `acr_name` | variable `ACR_NAME` | `acrappprod2026` |
| `aks_name` | variable `AKS_NAME` | `aks-app-prod` |
| `image_repository` | variable `IMAGE_REPOSITORY` | `gamezone` |
| `app_namespace` | variable `APP_NAMESPACE` | `gamezone` |
| `github_owner` | variable `OWNER_GITHUB` | `<org>` |
| `app_repo_name` | variable `APP_REPO_NAME` | `<app-repo>` |
| `app_environment_name` | variable `APP_ENVIRONMENT_NAME` (optional) | `production` (default) |
| `app_federated_subject` | variable `APP_FEDERATED_SUBJECT` (optional) | leave unset: both subject formats are registered automatically |
| `argocd_app_repo_url` | variable `GITOPS_REPO_URL` (optional) | `https://github.com/<owner>/<gitops-repo>.git` (unset = Argo CD only, no Application) |
| `argocd_app_repo_path` | variable `GITOPS_REPO_PATH` (optional) | `k8s/prod`: folder in the GitOps repo with the manifests or Helm chart (unset = repo root) |
| `argocd_app_values_file` | variable `GITOPS_VALUES_FILE` (optional) | `values-production.yaml`: Helm values file in that folder that Argo CD applies and the app workflow updates (unset = the chart's `values.yaml` only) |
| `github_token` | **secret** `TF_VAR_GITHUB_TOKEN` | fine-grained PAT |
| *(Azure login)* | variables `ARM_CLIENT_ID`, `ARM_TENANT_ID`, `ARM_SUBSCRIPTION_ID` | client ID of `github-terraform-infra`, tenant ID, subscription ID |

- The owner is `OWNER_GITHUB` because GitHub variable names cannot start with `GITHUB_`.
- **Do not add these to `terraform.tfvars`**: `terraform.tfvars` overrides `TF_VAR_*`. `terraform.tfvars.example` documents them and is never loaded.
- Sizing (SKUs, node counts, CIDRs) stays in `terraform.tfvars`. The subscription comes only from `ARM_SUBSCRIPTION_ID`; no subscription ID is stored in the repo.
- `github_token` is an ephemeral variable: it is never written to the plan file or state.

Terraform writes these variables to the **app repo's `production` environment**: `AZURE_CLIENT_ID` (github-app-publisher), `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `ACR_LOGIN_SERVER`, `ACR_NAME`, `IMAGE_REPOSITORY`, `AKS_CLUSTER_NAME`, `AKS_RESOURCE_GROUP`, `AKS_NAMESPACE`. When `GITOPS_REPO_URL` is set (and Argo CD is enabled), also `GITOPS_REPO_URL`, `GITOPS_REPO_PATH`, `GITOPS_VALUES_FILE` (default `values.yaml`) and `GITOPS_TARGET_REVISION` (`argocd_app_target_revision`): the app workflow commits each new image (`<ACR_LOGIN_SERVER>/<repository>` and the tag) to exactly the file and branch Argo CD deploys from.

### Setup order (one time, in this order)

```text
1. Entra app (manual) ──► 2. GitHub envs (manual) ──► 3. global/ (one command, Owner) ──► 4. infra.yml (automatic)
```

| # | Step | Run by | Needs | Why it comes here |
| :--- | :--- | :--- | :--- | :--- |
| 1 | **Entra app `github-terraform-infra`**: federated credential + Graph `Application.ReadWrite.OwnedBy` (admin consent) | you (Entra admin) | nothing | `global/` assigns roles to its service principal, so it must exist first. |
| 2 | **GitHub environments**: infra repo `production` (variables + `TF_VAR_GITHUB_TOKEN`) and, with `enable_dev = true`, `dev`; app repo `production` | you (repo admin) | step 1 (client ID) | The settings board: `global/` reads `RESOURCE_GROUP_NAME` / `LOCATION` from the infra environments, `infra.yml` reads all of `production`, and Terraform writes into the app repo environment. |
| 3 | **`global/`**: `terraform apply` ([Step 1](#step-1-remote-state-storage-once-human)) | you (`az login`, Owner) | step 1 (its object ID is in `global/terraform.tfvars`), step 2 | Creates the state storage, the production and dev resource groups, and every Azure role the pipeline needs. Nothing can `terraform init` before it. |
| 4 | **`infra.yml`**: push to `main` (plan), then *Run workflow* with **apply** | GitHub Actions | steps 1-3 | Everything else is automated, including the app repo's login subject. |

What stays manual, and why: step 1 (an identity can't create its own login), step 2 (repo/environment settings and the token), and step 3 (granting the pipeline its roles needs Owner, which no pipeline identity may hold).

Details per step:

1. **Entra app** federated credential. Use the subject format GitHub sends for this repo; this account uses the ID-based format (portal: *GitHub Actions deploying Azure resources*, entity **Environment** = `production`):
   ```bash
   az ad app federated-credential create --id <infra-app-client-id> --parameters '{
     "name": "infra-production",
     "issuer": "https://token.actions.githubusercontent.com",
     "subject": "repo:<owner>@<owner-id>/<infra-repo>@<repo-id>:environment:production",
     "audiences": ["api://AzureADTokenExchange"] }'
   ```
   Set the Graph permission under *API permissions*, then *Grant admin consent*.
2. **Infra repo `production` environment**: the variables and the `TF_VAR_GITHUB_TOKEN` secret from the [inputs table](#inputs). The token is fine-grained, limited to the app repo, with **Variables** and **Environments** read/write. Give it an expiry date and a reminder to renew it. **Infra repo `dev` environment** (only with `enable_dev = true` in `global/terraform.tfvars`): at least `RESOURCE_GROUP_NAME` and `LOCATION` (`global/` reads them; the rest when dev gets a workflow, see [Dev environment](#dev-environment-environmentsdev)). **App repo `production` environment**: create it empty (Terraform only writes variables into it). App workflow jobs must declare `environment: production`.
3. **global/**: set `infra_repo` in `global/terraform.tfvars`, then, with a second fine-grained token limited to the infra repo with **Environments** read-only:
   ```bash
   export ARM_SUBSCRIPTION_ID=<subscription-id>
   export GITHUB_TOKEN=<infra repo token, Environments: Read-only>
   cd global && terraform init && terraform plan && terraform apply
   ```
   This creates:
   - **state storage** `rg-portfolio-prod / tfstateouf2a8 / tfstate`, with `Storage Blob Data Contributor` for you (account) and the pipeline identities (container);
   - the **production resource group**, and the **dev** one when `enable_dev = true`, named and placed by `RESOURCE_GROUP_NAME` / `LOCATION` of each GitHub environment;
   - **pipeline roles on each resource group**: `Contributor`, and `Role Based Access Control Administrator` limited to AcrPush/AcrPull. No subscription-scope roles are assigned.

   The state account and both resource groups have `prevent_destroy`, so changing `RESOURCE_GROUP_NAME` or `LOCATION` in GitHub later makes the `global/` plan fail instead of replacing a group. Wait about 5 minutes for the roles to propagate before the first pipeline run. Resource providers must already be registered (the production root sets `resource_provider_registrations = "none"`).
4. **infra.yml**: see [Running it](#running-it).

### Running it

- **Push to `main`** (changes under `environments/prod/`, `modules/`, `global/`, or the workflow): first a read-only check of `global/` (fmt, validate, state container and resource group reachable), then fmt check, init, validate, plan. The plan appears in the run summary and as the `tfplan-production-<run id>` artifact (readable text, sensitive values redacted).
- **Apply**: Actions → *infra* → *Run workflow* on `main` with **apply** checked. That run applies the saved plan it just created, which is shown in its summary. Add required reviewers to the `production` environment if you want a second person to approve the run.
- **Locally**: `az login`, export `ARM_SUBSCRIPTION_ID` and the `TF_VAR_*` values, then `terraform init -reconfigure` (the backend moved) and `terraform plan`.

### Destroying production

Actions → *infra* → *Run workflow* on `main`:

| Inputs | Result |
| :--- | :--- |
| **destroy** only | **Dry run**: a destroy plan in the summary and artifact. Nothing is deleted. |
| **destroy** + **apply** + `confirm_destroy` = `destroy production` | Deletes everything listed below. The run is named **DESTROY production**. |
| **destroy** + **apply** with a wrong/empty confirmation, or not on `main` | Fails in the first step, before Terraform runs. Nothing is changed. |

**Deleted:** AKS (and its node resource group), ACR **with all images**, VNet/subnet/NSG, Argo CD, `github-app-publisher` (app, service principal, federated credential), the AcrPush/AcrPull assignments, and the variables Terraform wrote into the app repo's `production` environment. The app pipeline stops working until the next apply.

**Not deleted** (not managed here): the resource group, the state storage (`global/`), `github-terraform-infra` and its roles, and the GitHub environments.

**Rebuild:** run with **apply** only. `github-app-publisher` comes back with a **new client ID**, and Terraform republishes it to the app repo.

Destroy is irreversible. Add **required reviewers** to the infra repo's `production` environment so a second person approves every run, including destroys.

### Troubleshooting

| Error | Cause | Fix |
| :--- | :--- | :--- |
| `AADSTS700213: No matching federated identity record found for presented assertion subject` | The GitHub token's subject doesn't match any federated credential on the app. | The infra job must declare `environment: production`, which gives the subject `repo:<owner>/<infra-repo>:environment:production`. The subject is case-sensitive, so check owner/repo spelling and repo renames. For the app repo, compare the app job's environment with the subject on `github-app-publisher`'s federated credential (`app_federated_subject`). If the org customized the OIDC subject claim, use that format. |
| `AuthorizationPermissionMismatch` (403) during `terraform init` or state lock | The identity has no data-plane access to the state container. `Contributor`/`Owner` do not grant blob data access. | Assign `Storage Blob Data Contributor` on the `tfstate` container to `github-terraform-infra` (and to yourself for local runs). Wait up to ~10 minutes for it to propagate. Keep `use_azuread_auth = true`. |
| `AuthorizationFailed ... Microsoft.Authorization/roleAssignments/write` mentioning a **condition** | Terraform tried to assign a role the RBAC condition does not allow (anything other than AcrPush/AcrPull), or outside the resource group. | Expected guardrail. Do **not** widen the condition. Have an Owner assign that role manually, or remove the assignment from the code. Deletes are checked too, so destroying a non-ACR role assignment also fails. |
| `global/`: `The '<env>' environment of <owner>/<repo> needs the variables LOCATION and RESOURCE_GROUP_NAME`, or a `401`/`403`/`404` from `github_actions_environment_variables` | The infra repo's `production` or `dev` environment is missing, lacks one of the two variables, or `GITHUB_TOKEN` is unset, expired, or can't read the infra repo's environments. | Create the environment and variables (Settings → Environments), check `infra_repo` in `global/terraform.tfvars`, and export a fine-grained `GITHUB_TOKEN` for the infra repo with **Environments** read-only. |
| `403 Resource not accessible by personal access token` or `401 Bad credentials` from the GitHub provider | `TF_VAR_GITHUB_TOKEN` has expired, doesn't include the app repo, lacks **Environments** / **Variables** write, or is waiting for org approval. A `404` usually means the app repo or its `production` environment doesn't exist, or `OWNER_GITHUB`/`APP_REPO_NAME` is wrong. | Regenerate the fine-grained token with the permissions above, update the `TF_VAR_GITHUB_TOKEN` secret, and re-run. |

---

## Dev environment (`environments/dev`)

Dev runs the same code as production (see [Layers](#reusable-infrastructure-as-code-with-terraform-on-azure-acr--aks--argo-cd)). Only the values differ:

| | Dev | Production |
| :--- | :--- | :--- |
| Resource group (created by `global/`) | `rg-app-dev` | `rg-app-prod` |
| State key in `tfstateouf2a8` | `infra/terraform.dev.tfstate` | `infra/terraform.tfstate` |
| App publisher (`app_publisher_name` in tfvars) | `github-app-publisher-dev` | `github-app-publisher` |
| Infra repo environment (inputs) | `dev` | `production` |
| App repo environment (receives the variables) | `dev` (`app_environment_name` default) | `production` |
| Names, CIDRs, sizing | `environments/dev/terraform.tfvars` | `environments/prod/terraform.tfvars` |

There is **no dev workflow yet**. To run dev in CI:

1. **global/**: set `enable_dev = true` in `global/terraform.tfvars` and apply it (creates `rg-app-dev` from the `dev` environment's `RESOURCE_GROUP_NAME` / `LOCATION`, and the pipeline roles on it). To give dev its own pipeline identity, set `dev_pipeline_principal_object_id` first.
2. **Entra**: add a federated credential for `...:environment:dev` to `github-terraform-infra` (or to the dev identity), like step 1 of the [production setup](#setup-order-one-time-in-this-order).
3. **Infra repo `dev` environment**: the same variables as the [production inputs](#inputs), with dev values (`RESOURCE_GROUP_NAME=rg-app-dev`, `ACR_NAME=acrappdev2026`, `AKS_NAME=aks-app-dev`, ...; see `environments/dev/terraform.tfvars.example`), plus the `TF_VAR_GITHUB_TOKEN` secret. **App repo `dev` environment**: create it empty.
4. **Workflow**: a copy of `infra.yml` with `environment: dev`, `working-directory: environments/dev`, trigger paths `environments/dev/**`, its own concurrency group (e.g. `infra-dev`), `TF_VAR_app_environment_name: ${{ vars.APP_ENVIRONMENT_NAME || 'dev' }}`, and its own destroy confirmation text.

Until then, run it locally ([Step 2](#step-2-deploy-an-environment-infra-workflow-or-locally)).
