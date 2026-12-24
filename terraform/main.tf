terraform {
  required_version = ">= 1.6"

  required_providers {
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.60"
    }
  }

  # TODO: state backend decision pending (Terraform Cloud free tier vs
  # Azure Blob vs S3). See README.md. Until then, local state only —
  # never commit .tfstate files.
  #
  # backend "remote" {
  #   organization = "the-zug-devs"
  #   workspaces {
  #     name = "zug-devs-infra"
  #   }
  # }
}

# Workspace-level provider. Free Edition has no account console or
# account-level APIs, so this deliberately uses workspace auth only.
# Credentials come from the environment (DATABRICKS_HOST /
# DATABRICKS_TOKEN) — in CI, from GitHub secrets. No secrets in code.
provider "databricks" {
  host = var.databricks_host
}
