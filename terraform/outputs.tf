output "resource_group_name" {
  description = "Platform resource group."
  value       = local.resource_group_name
}

output "container_app_url" {
  description = "Public URL of the zug-devs-hq Container App."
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
