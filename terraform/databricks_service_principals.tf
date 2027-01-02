# Databricks service principals for Lakebase OAuth auth (owner's
# call, 2027-01-01: service-principal approach now, before wiring,
# instead of native Postgres password roles).
#
# One Databricks-managed service principal per environment —
# zug-devs-app-prd / zug-devs-app-dev — so dev access never
# implies prod access, mirroring the two-Key-Vault isolation.
# Workspace access entitlement only: no cluster create, no SQL
# access, no instance pools. The app exchanges the SP OAuth
# secret for 60-minute Lakebase database credentials at connect
# time (zug-devs-hq app/db.py do_connect hook).
#
# Secret containment (owner-reviewed 2027-01-01): the SP secret
# is Terraform-generated, so its value exists in exactly these
# places — Databricks itself, Terraform state (private,
# Entra-auth-only state container), the AES-256-encrypted plan
# artifact (1-day retention), the environment's Key Vault, and
# the Container App's secret env (DATABRICKS_CLIENT_SECRET, via
# versionless Key Vault reference). It is never a variable, never
# an output, and never in source, comments, or docs. The provider
# marks the secret attribute sensitive; plans mask it.
#
# Lifetime is explicit: 365 days ("31536000s"), the maximum from
# 2027-03-15 (and explicit beats the shrinking no-lifetime
# default). No hashicorp/time provider dependency for automatic
# rotation: rotate manually by bumping
# var.databricks_service_principal_secret_rotation_id and
# applying — the time_rotating argument forces secret recreation,
# Key Vault gets the new version, and ACA picks it up via the
# versionless reference. Rotate before expiry; an expired secret
# means DB endpoints fail until the next apply.
#
# One-time manual step after first apply (per branch, in the
# Lakebase SQL editor — Postgres roles are not Terraform-managed):
#   CREATE EXTENSION IF NOT EXISTS databricks_auth;
#   SELECT databricks_create_role('<client-id>', 'SERVICE_PRINCIPAL');
#   GRANT CONNECT ON DATABASE databricks_postgres TO "<client-id>";
#   GRANT USAGE, CREATE ON SCHEMA public TO "<client-id>";
#   -- plus table/sequence grants for schemas the app owns, or
#   -- run migrations as the SP so it owns what it creates.
# Client IDs are in outputs (identifiers, not secrets):
# lakebase_service_principal_client_id_prd / _dev. Prod branch
# gets the prd SP, dev branch gets the dev SP — never cross them.

resource "databricks_service_principal" "app_prd" {
  count = var.enable_lakebase ? 1 : 0

  display_name = "zug-devs-app-prd"

  workspace_access           = true
  databricks_sql_access      = false
  allow_cluster_create       = false
  allow_instance_pool_create = false

  # Destroy before workspace replacement (provider PAT dies with
  # the old workspace). See docs/databricks-workspace-recreation.md.
  depends_on = [azurerm_databricks_workspace.platform]
}

resource "databricks_service_principal_secret" "app_prd" {
  count = var.enable_lakebase ? 1 : 0

  service_principal_id = databricks_service_principal.app_prd[0].id
  lifetime             = "31536000s" # 365 days; rotate via rotation-id bump
  time_rotating        = var.databricks_service_principal_secret_rotation_id

  lifecycle {
    create_before_destroy = true
  }
}

resource "databricks_service_principal" "app_dev" {
  count = var.enable_lakebase && var.enable_dev ? 1 : 0

  display_name = "zug-devs-app-dev"

  workspace_access           = true
  databricks_sql_access      = false
  allow_cluster_create       = false
  allow_instance_pool_create = false

  # Destroy before workspace replacement (provider PAT dies with
  # the old workspace). See docs/databricks-workspace-recreation.md.
  depends_on = [azurerm_databricks_workspace.platform]
}

resource "databricks_service_principal_secret" "app_dev" {
  count = var.enable_lakebase && var.enable_dev ? 1 : 0

  service_principal_id = databricks_service_principal.app_dev[0].id
  lifetime             = "31536000s" # 365 days; rotate via rotation-id bump
  time_rotating        = var.databricks_service_principal_secret_rotation_id

  lifecycle {
    create_before_destroy = true
  }
}
