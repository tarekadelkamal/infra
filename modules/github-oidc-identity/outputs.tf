output "id" {
  description = "Resource ID of the identity."
  value       = azurerm_user_assigned_identity.this.id
}

output "name" {
  description = "Name of the identity."
  value       = azurerm_user_assigned_identity.this.name
}

output "client_id" {
  description = "Client ID: set it as AZURE_CLIENT_ID / ARM_CLIENT_ID in the GitHub workflow."
  value       = azurerm_user_assigned_identity.this.client_id
}

output "principal_id" {
  description = "Object (principal) ID, used for role assignments."
  value       = azurerm_user_assigned_identity.this.principal_id
}

output "federated_subjects" {
  description = "Subjects allowed to log in as this identity."
  value       = { for k, v in azurerm_federated_identity_credential.this : k => v.subject }
}
