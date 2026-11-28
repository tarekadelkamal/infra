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
| 0. Global | `global/` | State storage account + container | local (`global/terraform.tfstate`) | a human, once |
| 1. Bootstrap | `bootstrap/` | CI/CD identities (GitHub OIDC) + RBAC | `terraform.bootstrap.tfstate` | human the first time, then `.github/workflows/bootstrap.yml` |
| 2. Environments | `environments/{dev,stg,prod}/` | RG, VNet, ACR, AKS, Argo CD | `terraform.<env>.tfstate` | infra workflow (per-environment identity) |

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
│   └── bootstrap.yml         # Bootstrap layer pipeline (validate on PR, plan + approved apply on main)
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
    └── prod/                 # state key: terraform.prod.tfstate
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
| **State File Key** | `terraform.dev.tfstate` | `terraform.stg.tfstate` | `terraform.prod.tfstate` |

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
| `id-gh-bootstrap` | infra repo, `ref:refs/heads/main` and `environment:bootstrap` | `Contributor` on `rg-cicd-identities`; `RBAC Administrator` on the subscription, **limited** to assigning Contributor / RBAC Administrator / Storage Blob Data Contributor; `Storage Blob Data Contributor` on the tfstate container | `bootstrap.yml` workflow |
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

### Step 1: Remote state storage (once, human)
```bash
cd global
terraform init
terraform apply
```
The same apply gives **you** (the `az login` identity) `Storage Blob Data Contributor` on the state account, which `use_azuread_auth` requires. Add teammates with `state_data_contributor_object_ids`. Wait a few minutes for the role to take effect before running `terraform init` in the next layer.

The storage account name has a random suffix. After every fresh `global` apply, copy `terraform output storage_account_name` into `bootstrap/backend.tf`, `bootstrap/terraform.tfvars`, `environments/*/backend.tf` and the `bootstrap_state` block in `environments/*/terraform.tfvars`.

### Step 2: Bootstrap identities (first run: human, subscription Owner)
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

From then on, changes under `bootstrap/` go through `.github/workflows/bootstrap.yml`:
PR → fmt + validate (no Azure access); merge to `main` → plan → apply after approval on the `bootstrap` environment.

> Changes to the **bootstrap identity's own roles** should be applied locally by an Owner. Otherwise the identity can remove its own access in the middle of an apply.

### Step 3: Deploy an Environment (infra workflow, or locally)
```bash
cd environments/dev      # or stg / prod
terraform init
terraform plan
terraform apply
```

A single `apply` creates AKS, grants `AcrPull` (AKS) and `AcrPush` (app identity from the bootstrap state), then installs Argo CD with the `helm` provider, which uses the new cluster's credentials.
