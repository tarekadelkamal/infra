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
| 0. Global | `global/` | State storage `rg-portfolio-prod / tfstateouf2a8 / tfstate` + blob data access | local (`global/terraform.tfstate`) | a human, once |
| 1. Bootstrap (legacy, dev/stg only) | `bootstrap/` | CI/CD managed identities (GitHub OIDC) + RBAC | `terraform.bootstrap.tfstate` | a subscription Owner, locally (no workflow) |
| 2. Environments | `environments/{dev,stg}/` | RG, VNet, ACR, AKS, Argo CD | `terraform.<env>.tfstate` | infra workflow (per-environment identity) |
| 2. Production | `environments/prod/` | VNet, ACR, AKS, Argo CD, app publisher identity, app repo variables (RG is read, not managed) | `tfstateouf2a8`, key `infra/terraform.tfstate` | `.github/workflows/infra.yml` as `github-terraform-infra` (see [Production pipeline](#production-pipeline-environmentsprod)) |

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
├── global/                   # Remote state backend (RG + Storage + container)
├── bootstrap/                # CI/CD identities: managed identities + federated credentials + RBAC
├── modules/                  # Reusable child modules
│   ├── resource-group/       # Azure Resource Group                         (used)
│   ├── github-oidc-identity/ # Managed identity + GitHub federated creds + roles (used by bootstrap)
│   ├── network/              # VNet, subnets, NSG                           (used)
│   ├── acr/                  # Azure Container Registry                     (used)
│   ├── aks/                  # AKS cluster & node pools                     (used)
│   ├── argocd/               # Argo CD Helm install + bootstrap Application (used)
│   ├── storage/              # Storage account          (kept, not used - disabled in environments)
│   ├── virtual-machine/      # Linux VM                 (kept, not used - disabled in environments)
│   ├── key-vault/            # Placeholder              (not used)
│   └── global/               # Duplicate of global/     (not used)
└── environments/
    ├── dev/                  # state key: terraform.dev.tfstate
    ├── stg/                  # state key: terraform.stg.tfstate
    └── prod/                 # production: state key infra/terraform.tfstate (tfstateouf2a8)
```

> **Disabled components**: the Virtual Machine, workload Storage Account, the `vm`/`app` subnets and the SSH NSG rule are **commented out** in every environment (`main.tf`, `variables.tf`, `outputs.tf`, `terraform.tfvars`) because the AKS + Argo CD deployment does not need them. Uncomment them to bring them back.

---

## Resources Deployed in Each Environment

1. **Resource Group** (`modules/resource-group`): `rg-app-dev`, `rg-app-stg`, `rg-app-prod`.
2. **Network** (`modules/network`): VNet + `aks` subnet + NSG (inbound HTTP 80 / HTTPS 443 so the app can be reached through the AKS load balancer).
3. **Azure Container Registry** (`modules/acr`): `Basic` (dev), `Standard` (stg), `Premium` (prod). Admin user disabled; access is identity-based only.
4. **AKS** (`modules/aks`): Azure CNI cluster in the `aks` subnet, system node pool (+ user pool in prod), auto-upgrade.
5. **AcrPull role**: AKS kubelet identity → ACR, so pods can pull images without secrets.
6. **AcrPush role**: the app repo's identity for this environment (read from the bootstrap state) → ACR. Extra principals can be added with `acr_push_principal_ids`.
7. **Argo CD** (`modules/argocd`): installed with the official `argo-cd` Helm chart in namespace `argocd`. If `argocd_app_repo_url` is set, an Argo CD `Application` (via the `argocd-apps` chart) is created with automated sync, prune and self-heal.

---

## Environment Comparison Matrix

| Configuration | DEV | STG | PROD |
| :--- | :--- | :--- | :--- |
| **Resource Group** | `rg-app-dev` | `rg-app-stg` | `rg-app-prod` |
| **VNet CIDR** | `10.10.0.0/16` | `10.20.0.0/16` | `10.30.0.0/16` |
| **AKS Subnet** | `10.10.3.0/24` | `10.20.3.0/24` | `10.30.3.0/24` |
| **Container Registry** | `Basic` | `Standard` | `Premium` |
| **AKS System Nodes** | 1 × `Standard_D2as_v4` | 2 × `Standard_D2as_v4` | 3 × `Standard_D4as_v4` |
| **AKS User Pool** | Disabled | Disabled | 3 × `Standard_D4as_v4` |
| **AKS Service CIDR** | `10.100.0.0/16` | `10.200.0.0/16` | `10.250.0.0/16` |
| **Argo CD** | Enabled | Enabled | Enabled |
| **State File Key** | `terraform.dev.tfstate` | `terraform.stg.tfstate` | `infra/terraform.tfstate` (`tfstateouf2a8`) |

---

## Argo CD Configuration

Set these in each environment's `terraform.tfvars`:

```hcl
enable_argocd              = true
argocd_server_service_type = "ClusterIP"   # or "LoadBalancer" for a public UI

argocd_app_name            = "gamezone"
argocd_app_repo_url        = "https://github.com/<org>/<manifests-repo>.git"   # empty = Argo CD only
argocd_app_repo_path       = "k8s/dev"       # folder with manifests / Helm chart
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

## CI/CD Identities (Bootstrap Layer)

`bootstrap/` creates **user-assigned managed identities** with **GitHub federated credentials**. GitHub exchanges its OIDC token for an Azure token, so no client secret exists anywhere.

| Identity | Who can log in (OIDC subject) | Roles | Used for |
| :--- | :--- | :--- | :--- |
| `id-gh-bootstrap` | infra repo, `ref:refs/heads/main` and `environment:bootstrap` | `Contributor` on `rg-cicd-identities`; `RBAC Administrator` on the subscription, **limited** to assigning Contributor / RBAC Administrator / Storage Blob Data Contributor; `Storage Blob Data Contributor` on the tfstate container | nothing (the bootstrap workflow was removed) |
| `id-gh-infra-<env>` | infra repo, `environment:<env>` | `Contributor` on the subscription; `RBAC Administrator` **limited** to `AcrPull` / `AcrPush`; `Storage Blob Data Contributor` on the tfstate container | infra workflow → `environments/<env>` |
| `id-gh-app-<env>` | app repo, `environment:<env>` | `AcrPush` on the `<env>` ACR (granted by `environments/<env>`) | app workflow → `docker push` |

The role limits use Azure ABAC conditions (`bootstrap/templates/rbac-condition.tftpl`), so no pipeline identity can grant itself `Owner`.

All backends use **Entra ID auth** (`use_azuread_auth = true`): no storage account keys are used. Anyone running Terraform locally needs `Storage Blob Data Contributor` on the state storage account. `global/` grants it to whoever applies it and to `state_data_contributor_object_ids`.

### GitHub workflows

Every workflow that logs in to Azure needs:
```yaml
permissions:
  id-token: write
  contents: read
env:
  ARM_USE_OIDC: "true"
  ARM_CLIENT_ID: ${{ vars.AZURE_CLIENT_ID }}           # environment variable (per env)
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}
  ARM_SUBSCRIPTION_ID: ${{ vars.AZURE_SUBSCRIPTION_ID }}
```
Jobs of the **infra** and **app** workflows must declare `environment: dev|stg|prod`. That is what the federated credential matches, and it also selects that environment's `AZURE_CLIENT_ID`.

`terraform output github_configuration` (in `bootstrap/`) prints every variable to create in both repos.

---

## Deployment Workflow

Order: **global → (bootstrap, dev/stg only) → environments**. `global/` always comes first, because every other layer keeps its state in the storage it creates. For production, follow [Setup order](#setup-order-one-time-in-this-order); it does not use bootstrap.

### Step 1: Remote state storage (once, human)
```bash
cd global
terraform init
terraform apply
```
`global/terraform.tfvars` sets the exact names (`rg-portfolio-prod` / `tfstateouf2a8` / `tfstate`) that `environments/prod/backend.tf` expects. The apply grants `Storage Blob Data Contributor`, which `use_azuread_auth` requires:
- to **you** (the `az login` identity) and `state_data_contributor_object_ids`, on the storage account;
- to `pipeline_principal_object_id` (the `github-terraform-infra` service principal) and `state_container_data_contributor_object_ids`, on the `tfstate` container only.

The same apply also creates the **production resource group** (`production_resource_group_name`, which must equal `RESOURCE_GROUP_NAME`). On that group it gives `github-terraform-infra` `Contributor` plus `Role Based Access Control Administrator` limited to AcrPush/AcrPull (condition in `global/templates/rbac-condition.tftpl`). See [Setup order](#setup-order-one-time-in-this-order).

Wait a few minutes for the roles to take effect before running `terraform init` in the next layer. The state of this layer is local (`global/terraform.tfstate`, git-ignored). Keep it safe, because it's the only record of what `global/` created.

If you leave `storage_account_name` unset, the name becomes `tfstate` + a random suffix. You then have to copy `terraform output storage_account_name` into every `backend.tf` (and the `bootstrap_state` blocks of dev/stg).

### Step 2: Bootstrap identities (legacy: dev/stg only, human, subscription Owner)

> **Production does not use this layer** (see [Production pipeline](#production-pipeline-environmentsprod)). It grants subscription-scope `Contributor` and `RBAC Administrator`, which the production setup forbids. There is no workflow for it any more. Run it only if you need the dev/stg identities.

```bash
cd bootstrap
# set github_owner / infra_repo_name / app_repo_name in terraform.tfvars
terraform init
terraform apply
terraform output github_configuration
```
In GitHub:
- **infra repo**: repository variables `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `BOOTSTRAP_AZURE_CLIENT_ID`; environments `bootstrap` (required reviewers), `dev`, `stg`, `prod`, each with an `AZURE_CLIENT_ID` variable.
- **app repo**: repository variables `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`; environments `dev`, `stg`, `prod`, each with an `AZURE_CLIENT_ID` variable.

Changes under `bootstrap/` are applied locally by a subscription Owner (`terraform plan`, review, `terraform apply`). No pipeline applies them.

### Step 3: Deploy an Environment (infra workflow, or locally)
```bash
cd environments/dev      # or stg / prod
terraform init
terraform plan
terraform apply
```

A single `apply` creates AKS, grants `AcrPull` (AKS) and `AcrPush` (app identity from the bootstrap state), then installs Argo CD with the `helm` provider, which uses the new cluster's credentials.

---

## Production pipeline (`environments/prod`)

Production does **not** use the bootstrap layer. It runs in `.github/workflows/infra.yml` as the manually created Entra app `github-terraform-infra`, which logs in with GitHub OIDC from the infra repo's `production` environment.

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
| `resource_group_name` | variable `RESOURCE_GROUP_NAME` | `rg-app-prod` (must exist) |
| `location` | variable `LOCATION` | `East US` |
| `acr_name` | variable `ACR_NAME` | `acrappprod2026` |
| `aks_name` | variable `AKS_NAME` | `aks-app-prod` |
| `image_repository` | variable `IMAGE_REPOSITORY` | `gamezone` |
| `app_namespace` | variable `APP_NAMESPACE` | `gamezone` |
| `github_owner` | variable `OWNER_GITHUB` | `<org>` |
| `app_repo_name` | variable `APP_REPO_NAME` | `<app-repo>` |
| `app_environment_name` | variable `APP_ENVIRONMENT_NAME` (optional) | `production` (default) |
| `app_federated_subject` | variable `APP_FEDERATED_SUBJECT` (optional) | leave unset: both subject formats are registered automatically |
| `github_token` | **secret** `TF_VAR_GITHUB_TOKEN` | fine-grained PAT |
| *(Azure login)* | variables `ARM_CLIENT_ID`, `ARM_TENANT_ID`, `ARM_SUBSCRIPTION_ID` | client ID of `github-terraform-infra`, tenant ID, subscription ID |

- The owner is `OWNER_GITHUB` because GitHub variable names cannot start with `GITHUB_`.
- **Do not add these to `terraform.tfvars`**: `terraform.tfvars` overrides `TF_VAR_*`. `terraform.tfvars.example` documents them and is never loaded.
- Sizing (SKUs, node counts, CIDRs) and `subscription_id` stay in `terraform.tfvars`. Keep `subscription_id` equal to `ARM_SUBSCRIPTION_ID`.
- `github_token` is an ephemeral variable: it is never written to the plan file or state.

Terraform writes these variables to the **app repo's `production` environment**: `AZURE_CLIENT_ID` (github-app-publisher), `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `ACR_LOGIN_SERVER`, `ACR_NAME`, `IMAGE_REPOSITORY`, `AKS_CLUSTER_NAME`, `AKS_RESOURCE_GROUP`, `AKS_NAMESPACE`.

### Setup order (one time, in this order)

```text
1. Entra app (manual) ──► 2. global/ (one command, Owner) ──► 3. GitHub envs (manual) ──► 4. infra.yml (automatic)
                               │
          bootstrap/ is NOT in this chain (legacy, dev/stg only; if ever used: after 2, before dev/stg)
```

| # | Step | Run by | Needs | Why it comes here |
| :--- | :--- | :--- | :--- | :--- |
| 1 | **Entra app `github-terraform-infra`**: federated credential + Graph `Application.ReadWrite.OwnedBy` (admin consent) | you (Entra admin) | nothing | `global/` assigns roles to its service principal, so it must exist first. |
| 2 | **`global/`**: `terraform apply` ([Step 1](#step-1-remote-state-storage-once-human)) | you (`az login`, Owner) | step 1 (its object ID is in `global/terraform.tfvars`) | Creates the state storage, the production resource group, and every Azure role the pipeline needs. Nothing can `terraform init` before it. |
| 3 | **GitHub environments**: infra repo `production` (variables + `TF_VAR_GITHUB_TOKEN`), app repo `production` | you (repo admin) | step 1 (client ID) | `infra.yml` reads them, and Terraform writes into the app repo environment. |
| 4 | **`infra.yml`**: push to `main` (plan), then *Run workflow* with **apply** | GitHub Actions | steps 1-3 | Everything else is automated, including the app repo's login subject. |

What stays manual, and why: step 1 (an identity can't create its own login), step 2 (granting the pipeline its roles needs Owner, which no pipeline identity may hold), and step 3 (repo/environment settings and the token).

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
2. **global/**: check `global/terraform.tfvars`, where `production_resource_group_name` **must equal** `RESOURCE_GROUP_NAME`. Then:
   ```bash
   cd global && terraform init && terraform plan && terraform apply
   ```
   This creates:
   - **state storage** `rg-portfolio-prod / tfstateouf2a8 / tfstate`, with `Storage Blob Data Contributor` for you (account) and `github-terraform-infra` (container);
   - the **production resource group**;
   - **`github-terraform-infra` roles on that resource group**: `Contributor`, and `Role Based Access Control Administrator` limited to AcrPush/AcrPull. No subscription-scope roles are assigned.

   The state account and the production resource group have `prevent_destroy`. Wait about 5 minutes for the roles to propagate before the first pipeline run. Resource providers must already be registered (the production root sets `resource_provider_registrations = "none"`).
3. **Infra repo `production` environment**: the variables and the `TF_VAR_GITHUB_TOKEN` secret from the [inputs table](#inputs). The token is fine-grained, limited to the app repo, with **Variables** and **Environments** read/write. Give it an expiry date and a reminder to renew it. **App repo `production` environment**: create it empty (Terraform only writes variables into it). App workflow jobs must declare `environment: production`.
4. **infra.yml**: see [Running it](#running-it).

### Running it

- **Push to `main`** (changes under `environments/prod/`, `modules/`, or the workflow): fmt check, init, validate, plan. The plan appears in the run summary and as the `tfplan-production-<run id>` artifact (readable text, sensitive values redacted).
- **Apply**: Actions → *infra* → *Run workflow* on `main` with **apply** checked. That run applies the saved plan it just created, which is shown in its summary. Add required reviewers to the `production` environment if you want a second person to approve the run.
- **Locally**: `az login`, export the `TF_VAR_*` values, then `terraform init -reconfigure` (the backend moved) and `terraform plan`.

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
| `403 Resource not accessible by personal access token` or `401 Bad credentials` from the GitHub provider | `TF_VAR_GITHUB_TOKEN` has expired, doesn't include the app repo, lacks **Environments** / **Variables** write, or is waiting for org approval. A `404` usually means the app repo or its `production` environment doesn't exist, or `OWNER_GITHUB`/`APP_REPO_NAME` is wrong. | Regenerate the fine-grained token with the permissions above, update the `TF_VAR_GITHUB_TOKEN` secret, and re-run. |
