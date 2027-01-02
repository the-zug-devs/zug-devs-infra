# Lakebase Autoscaling project (paid Azure Databricks Postgres).
#
# Cost control is the point of this file: scale-to-zero with the
# MINIMUM suspend timeout (60s) and fixed minimum compute
# (min = max = 0.5 CU; a single-user app does not need autoscaling
# headroom, and a fixed floor keeps the bill predictable at a few
# dollars a month — raise var.lakebase_max_cu deliberately only
# if real load ever demands it).
# The platform default timeout is 24 hours, which with daily use
# means the compute never suspends (~$40/mo always-on at 0.5 CU);
# 60s brings it to a few dollars a month. Do not raise these
# without re-checking the bill math.
#
# Two-phase apply: the workspace-level Databricks provider needs a
# live workspace (var.databricks_host), so these resources are
# gated behind var.enable_lakebase. Phase 1 applies Azure
# resources (workspace included); phase 2 sets enable_lakebase=true
# with DATABRICKS_HOST set and applies again.
#
# No HA group: automatic suspension is unavailable on multi-compute
# (HA) endpoints, and a personal tool does not need failover.

resource "databricks_postgres_project" "platform" {
  count = var.enable_lakebase ? 1 : 0

  project_id = var.lakebase_project_id

  spec = {
    pg_version   = 17
    display_name = var.lakebase_project_id

    # Defaults inherited by implicitly created endpoints; kept at
    # the same minimums as the primary endpoint below so nothing
    # created later defaults to always-on.
    default_endpoint_settings = {
      autoscaling_limit_min_cu = var.lakebase_min_cu
      autoscaling_limit_max_cu = var.lakebase_max_cu
      suspend_timeout_duration = var.lakebase_suspend_timeout
    }
  }

  # Destroy ordering for workspace replacement: the databricks
  # provider talks to the OLD workspace host with a PAT from it,
  # so Lakebase resources must be destroyed while that workspace
  # still exists. See docs/databricks-workspace-recreation.md.
  depends_on = [azurerm_databricks_workspace.platform]
}

# Adopt the implicitly created production branch. Naming
# exception: Lakebase branch rename is not supported (UI/API),
# and the root/default branch is platform-named "production",
# so it cannot become "prd"; dev branch is "dev".
resource "databricks_postgres_branch" "production" {
  count = var.enable_lakebase ? 1 : 0

  branch_id = "production"
  parent    = databricks_postgres_project.platform[0].name

  spec = {
    no_expiry    = true
    is_protected = true
  }

  replace_existing = true
}

# Adopt the implicitly created primary read-write endpoint and pin
# it to minimum compute + minimum suspend timeout.
resource "databricks_postgres_endpoint" "primary" {
  count = var.enable_lakebase ? 1 : 0

  endpoint_id = "primary"
  parent      = databricks_postgres_branch.production[0].name

  spec = {
    endpoint_type            = "ENDPOINT_TYPE_READ_WRITE"
    autoscaling_limit_min_cu = var.lakebase_min_cu
    autoscaling_limit_max_cu = var.lakebase_max_cu
    suspend_timeout_duration = var.lakebase_suspend_timeout
    # No group block: single compute, suspension stays available.
    # Never set no_suspension here.
  }

  replace_existing = true
}

# Dev branch: copy-on-write clone of production, reset from parent
# (UI-only) to refresh — private staging with real data, Entra-gated,
# never demo/screenshot material. Unprotected so reset stays legal;
# no child branches. See dev.tf header for the refresh procedure.
resource "databricks_postgres_branch" "dev" {
  count = var.enable_lakebase && var.enable_dev ? 1 : 0

  branch_id = "dev"
  parent    = databricks_postgres_project.platform[0].name

  spec = {
    source_branch = databricks_postgres_branch.production[0].name
    no_expiry     = true
    is_protected  = false
  }
}

resource "databricks_postgres_endpoint" "dev" {
  count = var.enable_lakebase && var.enable_dev ? 1 : 0

  endpoint_id = "primary"
  parent      = databricks_postgres_branch.dev[0].name

  spec = {
    endpoint_type            = "ENDPOINT_TYPE_READ_WRITE"
    autoscaling_limit_min_cu = var.lakebase_min_cu
    autoscaling_limit_max_cu = var.lakebase_max_cu
    suspend_timeout_duration = var.lakebase_suspend_timeout
    # Single compute, no HA: suspension stays available.
  }

  # Branch creation implicitly creates a primary endpoint (same as
  # production); adopt it instead of failing "read_write endpoint
  # already exists" (Dec 29, 2026).
  replace_existing = true
}
