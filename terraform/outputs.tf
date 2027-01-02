output "resource_group_name" {
  description = "Platform resource group."
  value       = local.resource_group_name
}

output "container_app_url" {
  description = "Public URL of the prod (prd) Container App, zug-devs-hq-prd."
  value       = "https://${azurerm_container_app.hq.ingress[0].fqdn}"
}

output "container_app_environment_id" {
  description = "Container Apps environment ID."
  value       = azurerm_container_app_environment.platform.id
}

output "databricks_workspace_url" {
  description = "Azure Databricks workspace URL (set as DATABRICKS_HOST once created)."
  value       = "https://${azurerm_databricks_workspace.platform.workspace_url}"
}

output "databricks_workspace_id" {
  description = "Azure Databricks workspace resource ID."
  value       = azurerm_databricks_workspace.platform.id
}

output "lakebase_project_name" {
  description = "Lakebase project resource path (empty until enable_lakebase)."
  value       = var.enable_lakebase ? databricks_postgres_project.platform[0].name : ""
}

output "lakebase_endpoint_name" {
  description = "Lakebase primary endpoint resource path (app env LAKEBASE_ENDPOINT_RESOURCE_NAME)."
  value       = var.enable_lakebase ? databricks_postgres_endpoint.primary[0].name : ""
}

output "key_vault_name_prd" {
  description = "Prod Key Vault (kv-zug-devs-prd): *-prd secrets plus the prd copy of entra-client-secret. Prod identity reads this vault only."
  value       = azurerm_key_vault.prd.name
}

output "key_vault_uri_prd" {
  description = "Prod Key Vault URI for portal/CLI secret management and rotation."
  value       = azurerm_key_vault.prd.vault_uri
}

output "key_vault_name_dev" {
  description = "Dev Key Vault (kv-zug-devs-dev; empty when enable_dev=false): *-dev secrets plus the dev copy of entra-client-secret. Dev identity reads this vault only."
  value       = var.enable_dev ? azurerm_key_vault.dev[0].name : ""
}

output "key_vault_uri_dev" {
  description = "Dev Key Vault URI for portal/CLI secret management and rotation (empty when enable_dev=false)."
  value       = var.enable_dev ? azurerm_key_vault.dev[0].vault_uri : ""
}

output "app_identity_principal_id" {
  description = "Principal ID of the prod (prd) Container App's user-assigned identity (Key Vault Secrets User)."
  value       = azurerm_user_assigned_identity.hq.principal_id
}

output "dev_container_app_url" {
  description = "Public URL of the dev Container App (empty when enable_dev=false). Its Easy Auth redirect URI is registered by Terraform (entra.tf)."
  value       = var.enable_dev ? "https://${azurerm_container_app.dev[0].ingress[0].fqdn}" : ""
}

output "lakebase_dev_branch_name" {
  description = "Lakebase dev branch resource path (empty until enable_lakebase + enable_dev). Private staging clone of prod; reset from parent to refresh."
  value       = var.enable_lakebase && var.enable_dev ? databricks_postgres_branch.dev[0].name : ""
}

output "lakebase_dev_endpoint_name" {
  description = "Lakebase dev endpoint resource path (dev app env LAKEBASE_ENDPOINT_RESOURCE_NAME)."
  value       = var.enable_lakebase && var.enable_dev ? databricks_postgres_endpoint.dev[0].name : ""
}

output "easy_auth_client_id" {
  description = "Application (client) ID of the Terraform-managed Easy Auth registration (identifier, not a secret)."
  value       = azuread_application.easy_auth.client_id
}

output "easy_auth_client_secret_end_date" {
  description = "Expiry of the Terraform-generated Easy Auth client secret. Rotate before this by bumping var.entra_client_secret_rotation_id and applying."
  value       = azuread_application_password.easy_auth.end_date
}

output "lakebase_service_principal_client_id_prd" {
  description = "Client ID (application ID) of the zug-devs-app-prd Databricks service principal — identifier, not a secret. Needed for the one-time Postgres role creation on the production branch (see databricks_service_principals.tf). Empty until enable_lakebase."
  value       = var.enable_lakebase ? databricks_service_principal.app_prd[0].application_id : ""
}

output "lakebase_service_principal_client_id_dev" {
  description = "Client ID (application ID) of the zug-devs-app-dev Databricks service principal — identifier, not a secret. Needed for the one-time Postgres role creation on the dev branch (see databricks_service_principals.tf). Empty until enable_lakebase + enable_dev."
  value       = var.enable_lakebase && var.enable_dev ? databricks_service_principal.app_dev[0].application_id : ""
}
