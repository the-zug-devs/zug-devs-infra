# Resource group + observability.
#
# The resource group is created by scripts/bootstrap-state.sh because it
# also holds the Terraform state storage account, which must live
# outside the Terraform config whose state it stores. Terraform reads
# it as a data source by default (var.manage_resource_group = false),
# so no apply can ever endanger the state account.

data "azurerm_resource_group" "platform" {
  count = var.manage_resource_group ? 0 : 1
  name  = var.resource_group_name
}

resource "azurerm_resource_group" "platform" {
  count    = var.manage_resource_group ? 1 : 0
  name     = var.resource_group_name
  location = var.location
  tags     = local.common_tags
}

locals {
  resource_group_name = var.manage_resource_group ? azurerm_resource_group.platform[0].name : data.azurerm_resource_group.platform[0].name
  resource_group_id   = var.manage_resource_group ? azurerm_resource_group.platform[0].id : data.azurerm_resource_group.platform[0].id
  location            = var.manage_resource_group ? azurerm_resource_group.platform[0].location : data.azurerm_resource_group.platform[0].location
}

# Log Analytics backs the Container Apps environment's logs. Pay-as-you-go;
# 31 days of retention are included free with ingestion, so keep all 31.
# A personal app's log volume prices near zero, but daily_quota_gb caps
# ingestion anyway: normal volume is megabytes, and a logging loop or
# attack traffic on the public ingress must not bill unbounded at
# ~$2.30/GB. Tradeoff: once the cap trips, logs go blind for the rest of
# the day — bill protection wins for a personal app.
resource "azurerm_log_analytics_workspace" "platform" {
  name                = "log-zug-devs"
  location            = local.location
  resource_group_name = local.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = 31
  daily_quota_gb      = var.log_analytics_daily_quota_gb
  tags                = local.common_tags
}

# The human owner holds Contributor on the resource group: the deployer
# service principal created everything, so without this the owner
# cannot even open the Databricks workspace it created. Contributor,
# not Owner: the deployer's role assignment carries an ABAC condition
# forbidding it from granting Owner (verified Dec 28, 2026), and the
# owner already holds Owner at subscription scope.
resource "azurerm_role_assignment" "owner_resource_group" {
  scope                = local.resource_group_id
  role_definition_name = "Contributor"
  principal_id         = var.owner_entra_object_id
}
