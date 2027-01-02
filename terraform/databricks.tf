# Azure Databricks workspace: hosts paid Lakebase (the database).
#
# Premium SKU is required for Unity Catalog and Lakebase. Paid
# tiers contractually exclude training on customer data, unlike
# Databricks Free Edition; that is why real wealth/health values
# may live in this Lakebase and never in a Free Edition one. See
# zug-devs-hq docs/architecture.md.
#
# COST TRAP (found 2027-01-01, owner-approved fix): this file
# originally never set custom_parameters.no_public_ip, and the
# Azure API defaults enableNoPublicIp=true — Secure Cluster
# Connectivity on a managed VNet, which auto-creates an hourly
# NAT gateway (~$1.20/day, ~$36/month) in the managed resource
# group even though the workspace itself bills nothing idle.
# December 2026 actuals: $3.60 total, $3.23 of it NAT Gateway +
# $0.36 Virtual Network in rg-zug-devs-databricks-managed,
# everything else under a cent. This platform runs NO classic
# compute (Lakebase is serverless, the app is on Container Apps),
# so SCC buys nothing here: no_public_ip=false, explicitly,
# forever. Do not remove it.
#
# Changing no_public_ip does NOT force workspace replacement in
# the current azurerm provider (learned 2027-01-01: the Phase A
# apply tried an in-place modify and Azure rejected it —
# NetworkUpdateNotSupportedInManagedVnet — because NPIP cannot
# be updated in place on a managed-VNet workspace). A
# terraform_data + replace_triggered_by trigger below forces
# the replacement, with one sharp edge learned 2027-01-01:
# replace_triggered_by fires only on update/replacement of the
# referenced resource, never on its creation. The apply that
# created the trigger therefore still showed the workspace as
# an in-place update (rejected again), while destroying the
# Lakebase project/branch. The trigger now exists in state, so
# bumping its input (below) fires replace_triggered_by and the
# next plan shows the workspace replacement. Replacement
# changes the workspace host
# and invalidates the PAT the databricks provider authenticates
# with — recreation is a two-phase apply, sequenced in
# docs/databricks-workspace-recreation.md. Read it before
# approving any plan that replaces this resource.
#
# The Lakebase project/branch/endpoint are in lakebase.tf
# (enable_lakebase), pinned to minimum scale-to-zero. Apps
# authenticate to it as per-environment Databricks service
# principals (databricks_service_principals.tf), minting
# 60-minute OAuth database credentials — no connection string
# anywhere.

# One-time recreation trigger (2027-01-01): azurerm does not
# force-new on custom_parameters.no_public_ip, and Azure
# rejects the in-place NPIP update on managed-VNet workspaces
# (NetworkUpdateNotSupportedInManagedVnet), so the workspace
# replacement that removes the NAT gateway is forced here.
# replace_triggered_by fires on UPDATE of this resource, not
# on its creation — the creating apply (2027-01-01) destroyed
# Lakebase but left the workspace modify to fail; the input
# bump to "-v2" is what now triggers the replacement. No
# triggers_replace needed: an input change plans an in-place
# update of terraform_data, and that update is the trigger.
# Once recreation completes (workspace running with
# no_public_ip=false), remove this resource and the lifecycle
# block below in a follow-up PR; removing them after the fact
# is a no-op plan.
resource "terraform_data" "databricks_workspace_recreation" {
  input = "recreate-without-nat-gateway-no-public-ip-false-v2"
}

resource "azurerm_databricks_workspace" "platform" {
  name                        = var.databricks_workspace_name
  resource_group_name         = local.resource_group_name
  location                    = local.location
  sku                         = "premium"
  managed_resource_group_name = "rg-zug-devs-databricks-managed"
  tags                        = local.common_tags

  custom_parameters {
    # See COST TRAP above: false = no SCC managed VNet, no NAT
    # gateway. Changing this does not by itself replace the
    # workspace in current azurerm — see the terraform_data
    # trigger above.
    no_public_ip = false
  }

  lifecycle {
    # One-time (2027-01-01): force the replacement azurerm will
    # not force on no_public_ip. Remove with
    # terraform_data.databricks_workspace_recreation after the
    # recreation completes.
    replace_triggered_by = [terraform_data.databricks_workspace_recreation]
  }
}
