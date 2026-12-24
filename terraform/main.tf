terraform {
  required_version = ">= 1.6"

  required_providers {
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.60"
    }
  }

  # State backend (Azure Blob, Entra + OIDC) lives in backend.tf.
}

# Workspace-level provider. Free Edition has no account console or
# account-level APIs, so this deliberately uses workspace auth only.
# Credentials come from the environment (DATABRICKS_HOST /
# DATABRICKS_TOKEN) — in CI, from GitHub secrets. No secrets in code.
provider "databricks" {
  host = var.databricks_host
}
