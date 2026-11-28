#############################
# User-assigned managed identity used by a GitHub Actions workflow.
# No client secret exists: GitHub exchanges its OIDC token for an Azure token
# through the federated credentials below.
#############################
resource "azurerm_user_assigned_identity" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

#############################
# Federated credentials (which repo / branch / environment may log in)
#############################
resource "azurerm_federated_identity_credential" "this" {
  for_each = var.federated_subjects

  name                      = each.key
  user_assigned_identity_id = azurerm_user_assigned_identity.this.id
  issuer                    = var.issuer
  audience                  = var.audience
  subject                   = each.value
}

#############################
# RBAC
#############################
resource "azurerm_role_assignment" "this" {
  for_each = var.role_assignments

  scope                = each.value.scope
  role_definition_name = each.value.role_definition_name
  principal_id         = azurerm_user_assigned_identity.this.principal_id
  principal_type       = "ServicePrincipal" # avoids Entra ID replication delays on new identities
  condition            = each.value.condition
  condition_version    = each.value.condition != null ? "2.0" : null
}
