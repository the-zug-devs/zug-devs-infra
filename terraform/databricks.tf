# Azure Databricks workspace: hosts paid Lakebase (the database).
#
# Premium SKU is required for Unity Catalog and Lakebase. The workspace
# itself costs nothing idle — Databricks bills only for compute that
# runs, and Lakebase scales to zero. Paid tiers contractually exclude
# training on customer data, unlike Databricks Free Edition; that is
# why real wealth/health values may live in this Lakebase and never
# in a Free Edition one. See zug-devs-hq docs/architecture.md.
#
# The Lakebase project/branch/endpoint are in lakebase.tf (phase-2,
# enable_lakebase), pinned to minimum scale-to-zero. Its connection
# string then feeds var.lakebase_database_url for the Container App secret.

resource "azurerm_databricks_workspace" "platform" {
  name                        = var.databricks_workspace_name
  resource_group_name         = local.resource_group_name
  location                    = local.location
  sku                         = "premium"
  managed_resource_group_name = "rg-zug-devs-databricks-managed"
  tags                        = local.common_tags
}
