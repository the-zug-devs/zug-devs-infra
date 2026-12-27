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
  description = "Lakebase primary endpoint resource path; connection host/credentials come from the workspace UI or API, never from Terraform outputs."
  value       = var.enable_lakebase ? databricks_postgres_endpoint.primary[0].name : ""
}

output "key_vault_name" {
  description = "Key Vault holding platform secrets (*-prd / *-dev per environment, plus shared entra-client-secret)."
  value       = azurerm_key_vault.platform.name
}

output "key_vault_uri" {
  description = "Key Vault URI for portal/CLI secret management and rotation."
  value       = azurerm_key_vault.platform.vault_uri
}

output "app_identity_principal_id" {
  description = "Principal ID of the prod (prd) Container App's user-assigned identity (Key Vault Secrets User)."
  value       = azurerm_user_assigned_identity.hq.principal_id
}

output "dev_container_app_url" {
  description = "Public URL of the dev Container App (empty when enable_dev=false). Add its /.auth/login/aad/callback to the Entra registration redirect URIs."
  value       = var.enable_dev ? "https://${azurerm_container_app.dev[0].ingress[0].fqdn}" : ""
}

output "lakebase_dev_branch_name" {
  description = "Lakebase dev branch resource path (empty until enable_lakebase + enable_dev). Private staging clone of prod; reset from parent to refresh."
  value       = var.enable_lakebase && var.enable_dev ? databricks_postgres_branch.dev[0].name : ""
}

output "lakebase_dev_endpoint_name" {
  description = "Lakebase dev endpoint resource path; connection host/credentials come from the workspace UI or API, never from Terraform outputs."
  value       = var.enable_lakebase && var.enable_dev ? databricks_postgres_endpoint.dev[0].name : ""
}
