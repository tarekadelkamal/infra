locals {
  deploy_app   = var.app_repo_url != ""
  private_repo = var.app_repo_username != null && var.app_repo_password != null
}

#############################
# Argo CD
#############################
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.chart_version
  namespace        = var.namespace
  create_namespace = true

  wait    = true
  timeout = 600

  values = concat(
    [
      yamlencode({
        server = {
          service = { type = var.server_service_type }
        }
      })
    ],
    # Credentials for a private app repo (Argo CD repository secret)
    local.private_repo ? [
      yamlencode({
        configs = {
          repositories = {
            app-repo = {
              url      = var.app_repo_url
              username = var.app_repo_username
              password = var.app_repo_password
            }
          }
        }
      })
    ] : [],
    var.extra_values
  )
}

#############################
# Application: tells Argo CD which repo/path to deploy to this cluster.
# Uses the argocd-apps chart so the Application CRD is not needed at plan time.
#############################
resource "helm_release" "app" {
  count = local.deploy_app ? 1 : 0

  name       = "argocd-apps"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.apps_chart_version
  namespace  = var.namespace

  values = [
    yamlencode({
      applications = {
        (var.app_name) = {
          namespace = var.namespace
          project   = "default"
          source = merge(
            {
              repoURL        = var.app_repo_url
              targetRevision = var.app_target_revision
              path           = var.app_repo_path
            },
            # Values file on top of the chart's values.yaml, only when set:
            # any `helm` block makes Argo CD treat the folder as a Helm chart.
            { for k, v in { helm = { valueFiles = [var.app_values_file] } } : k => v if var.app_values_file != "" }
          )
          destination = {
            server    = "https://kubernetes.default.svc"
            namespace = var.app_namespace
          }
          syncPolicy = {
            automated   = { prune = true, selfHeal = true }
            syncOptions = ["CreateNamespace=true"]
          }
        }
      }
    })
  ]

  depends_on = [helm_release.argocd]
}
