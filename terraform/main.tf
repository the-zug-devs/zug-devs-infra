terraform {
  # >= 1.9 for cross-variable validation (lakebase_max_cu >= lakebase_min_cu).
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.120"
    }
    # azurerm has no container app auth config resource; azapi
    # manages Microsoft.App/containerApps/authConfigs (auth.tf).
    azapi = {
      source  = "azure/azapi"
      version = "~> 2.0"
    }
  }

  # State backend (Azure Blob, Entra + OIDC) lives in backend.tf.
}

# Azure provider. Auth is Entra ID + OIDC from GitHub Actions (or
# `az login` locally); subscription comes from ARM_SUBSCRIPTION_ID.
# No keys or secrets in code.
provider "azurerm" {
  features {}
}

# Workspace-level Databricks provider, for Lakebase/workspace resources
# once the Azure Databricks workspace exists. Credentials come from the
# environment (DATABRICKS_HOST / DATABRICKS_TOKEN) — in CI, from GitHub
# secrets. The workspace itself is created by azurerm (databricks.tf).
provider "databricks" {
  host = var.databricks_host
}

locals {
  common_tags = merge(
    {
      project    = "zug-devs"
      managed_by = "terraform"
    },
    var.tags,
  )
}

# AzAPI uses the same Entra + OIDC credentials as azurerm.
provider "azapi" {}
