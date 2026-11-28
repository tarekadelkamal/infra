output "namespace" {
  description = "Namespace Argo CD runs in."
  value       = helm_release.argocd.namespace
}

output "application_name" {
  description = "Name of the bootstrapped Argo CD Application (null if none)."
  value       = local.deploy_app ? var.app_name : null
}
