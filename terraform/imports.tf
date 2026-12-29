# One-time adoption (2026-12-28): the first apply created both
# container apps in Azure but failed provisioning their revisions
# (private GHCR package), so they exist outside state. Import
# blocks bring them under management; delete this file after the
# apply that imports them succeeds.

import {
  to = azurerm_container_app.hq
  id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${local.resource_group_name}/providers/Microsoft.App/containerApps/zug-devs-hq-prd"
}

import {
  to = azurerm_container_app.dev[0]
  id = "/subscriptions/${data.azurerm_client_config.current.subscription_id}/resourceGroups/${local.resource_group_name}/providers/Microsoft.App/containerApps/zug-devs-hq-dev"
}
