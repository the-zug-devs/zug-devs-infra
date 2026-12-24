# The zug-devs-hq Databricks App.
#
# TODO: verify the databricks_app resource schema against the provider
# version pinned in main.tf and the live Free Edition workspace before
# uncommenting. Free Edition boundary questions to answer empirically:
#   - Can Terraform create/manage an app at workspace level?
#   - Can it bind a Lakebase project to the app?
#   - Which attributes are read-only or rejected on Free Edition?
#
# Skeleton (intentionally commented — a correct TODO beats plausible
# but wrong HCL):
#
# resource "databricks_app" "hq" {
#   name        = var.app_name
#   description = "Zug Devs HQ — one app, many personal tools"
#
#   # Source is deployed from the zug-devs-hq repo by its bundle workflow;
#   # Terraform owns the app resource and its bindings, not the code.
# }
#
# Planned alongside it, once verified:
#   - Lakebase project (one per account on Free Edition), schemas per module
#   - SQL warehouse (single 2X-Small on Free Edition)
#   - Workspace permissions for the app's service principal
