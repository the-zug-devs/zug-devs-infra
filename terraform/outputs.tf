output "app_name" {
  description = "Configured Databricks App name."
  value       = var.app_name
}

# TODO: output the app URL once the databricks_app resource in app.tf is
# verified against the live workspace and enabled.
