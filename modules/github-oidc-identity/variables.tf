variable "name" {
  type        = string
  description = "Name of the user-assigned managed identity."
}

variable "resource_group_name" {
  type        = string
  description = "Resource group that holds the identity."
}

variable "location" {
  type        = string
  description = "Azure region."
}

variable "federated_subjects" {
  type        = map(string)
  description = <<-EOT
    Federated credentials to create, as { credential_name = subject }.
    GitHub subjects look like:
      repo:<owner>/<repo>:environment:<env>   (job declares `environment: <env>`)
      repo:<owner>/<repo>:ref:refs/heads/main (job runs on the main branch)
  EOT
}

variable "issuer" {
  type        = string
  description = "OIDC issuer. Defaults to GitHub Actions."
  default     = "https://token.actions.githubusercontent.com"
}

variable "audience" {
  type        = list(string)
  description = "Token audience expected by Entra ID."
  default     = ["api://AzureADTokenExchange"]
}

variable "role_assignments" {
  type = map(object({
    scope                = string
    role_definition_name = string
    condition            = optional(string)
  }))
  description = "Azure RBAC roles granted to the identity, keyed by a static name. `condition` is an ABAC condition (version 2.0)."
  default     = {}
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to the identity."
  default     = {}
}
