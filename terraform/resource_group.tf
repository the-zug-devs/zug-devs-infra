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
  location            = var.manage_resource_group ? azurerm_resource_group.platform[0].location : data.azurerm_resource_group.platform[0].location
}

# Log Analytics backs the Container Apps environment's logs. Pay-as-you-go
# with 30-day retention; a personal app's log volume prices near zero.
resource "azurerm_log_analytics_workspace" "platform" {
  name                = "log-zug-devs"
  location            = local.location
  resource_group_name = local.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.common_tags
}
