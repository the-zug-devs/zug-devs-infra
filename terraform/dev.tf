# Dev environment (owner-approved 2026-12-26): private staging —
# same image, same ACA environment, same floor size, scale-to-zero —
# backed by a Lakebase dev branch that is a copy of prod, reset to
# refresh. Purpose: prove changes work against real-shaped (real)
# data before they reach prod.
#
# ⚠ PRIVACY: dev contains REAL prod data (branch = copy-on-write
# clone of production, reset from parent to refresh). It is
# Entra-gated like prod and badged DEV in the UI, but it is NOT
# demo-safe: never screenshot, screen-share, or show dev to anyone
# you would not show prod. Public-repo rule unchanged: data lives
# only in the database, never in source.
#
# Refresh procedure: Lakebase branch reset is UI-only (no CLI/API
# as of Dec 2026) — Lakebase App → project → Branches → dev menu →
# "Reset from parent". Connection details do not change; existing
# connections drop briefly and reconnect. Dev branch is deliberately
# unprotected (protected branches cannot be reset) and must have no
# child branches. scripts/refresh-dev-branch.sh checks branch state
# and prints these steps. Delete+recreate via CLI is possible but
# changes endpoint/connection details and drifts Terraform state —
# UI reset is the supported path.
#
# Isolation, honestly stated: one Key Vault serves both
# environments. Key Vault RBAC is vault-scoped — there is no
# per-secret RBAC — so each app identity (Secrets User on the
# vault) can technically read the other environment's secrets.
# Separation is by distinct secrets (*-prd / *-dev), distinct identities,
# and distinct agent keys, not by vault boundary. True isolation
# would need two vaults; for a single-owner portfolio setup the
# one-vault limitation is accepted and documented here. The app
# code only ever reads its own env vars either way.
#
# Cost: dev app scales to zero inside the same ACA free grant;
# dev Lakebase endpoint is pinned 0.5 CU / 60s suspend like prod
# (lakebase.tf). Budget + Log Analytics cap cover both apps.
#
# Easy Auth: same Entra app registration as prod; the dev app's
# redirect URI (https://<dev-fqdn>/.auth/login/aad/callback) must
# be added to the registration after first deploy (checklist).

resource "azurerm_user_assigned_identity" "dev" {
  count = var.enable_dev ? 1 : 0

  name                = "id-zug-devs-hq-dev"
  location            = local.location
  resource_group_name = local.resource_group_name
  tags                = merge(local.common_tags, { environment = "dev" })
}

resource "azurerm_role_assignment" "key_vault_secrets_user_dev" {
  count = var.enable_dev ? 1 : 0

  scope                = azurerm_key_vault.platform.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.dev[0].principal_id
}

resource "azurerm_key_vault_secret" "dev_lakebase_database_url" {
  count = var.enable_dev && nonsensitive(var.dev_lakebase_database_url != "") ? 1 : 0

  name         = "lakebase-database-url-dev"
  value        = var.dev_lakebase_database_url
  key_vault_id = azurerm_key_vault.platform.id
  content_type = "Dev Lakebase branch connection string (LAKEBASE_DATABASE_URL)"
  tags         = merge(local.common_tags, { environment = "dev" })

  depends_on = [azurerm_role_assignment.key_vault_secrets_officer_deployer]
}

resource "azurerm_key_vault_secret" "dev_zug_devs_agent_api_key" {
  count = var.enable_dev && nonsensitive(var.dev_zug_devs_agent_api_key != "") ? 1 : 0

  name         = "zug-devs-agent-api-key-dev"
  value        = var.dev_zug_devs_agent_api_key
  key_vault_id = azurerm_key_vault.platform.id
  content_type = "Dev agent client API key (ZUG_DEVS_AGENT_API_KEY)"
  tags         = merge(local.common_tags, { environment = "dev" })

  depends_on = [azurerm_role_assignment.key_vault_secrets_officer_deployer]
}

resource "azurerm_container_app" "dev" {
  count = var.enable_dev ? 1 : 0

  name                         = var.dev_app_name
  container_app_environment_id = azurerm_container_app_environment.platform.id
  resource_group_name          = local.resource_group_name
  revision_mode                = "Single"
  tags                         = merge(local.common_tags, { environment = "dev" })

  # Own user-assigned identity (see keyvault.tf for why not
  # system-assigned: role assignment must precede first revision).
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.dev[0].id]
  }

  # Same secret-reference pattern as prod; env var names identical
  # in both apps so the image is environment-agnostic.
  dynamic "secret" {
    for_each = nonsensitive(var.dev_lakebase_database_url != "") ? toset(["set"]) : toset([])
    content {
      name                = "lakebase-database-url-dev"
      key_vault_secret_id = azurerm_key_vault_secret.dev_lakebase_database_url[0].versionless_id
      identity            = azurerm_user_assigned_identity.dev[0].id
    }
  }

  secret {
    name                = "entra-client-secret"
    key_vault_secret_id = azurerm_key_vault_secret.entra_client_secret.versionless_id
    identity            = azurerm_user_assigned_identity.dev[0].id
  }

  dynamic "secret" {
    for_each = nonsensitive(var.dev_zug_devs_agent_api_key != "") ? toset(["set"]) : toset([])
    content {
      name                = "zug-devs-agent-api-key-dev"
      key_vault_secret_id = azurerm_key_vault_secret.dev_zug_devs_agent_api_key[0].versionless_id
      identity            = azurerm_user_assigned_identity.dev[0].id
    }
  }

  template {
    min_replicas = 0 # scale to zero; dev costs ~nothing idle
    max_replicas = 1

    container {
      name   = "zug-devs-hq-dev"
      image  = var.dev_container_image
      cpu    = var.container_cpu
      memory = var.container_memory

      env {
        name  = "ZUG_ENV"
        value = "production"
      }

      env {
        name  = "ZUG_DEVS_ENVIRONMENT"
        value = "dev"
      }

      env {
        name  = "ZUG_TRUST_EASY_AUTH_HEADERS"
        value = "true"
      }

      dynamic "env" {
        for_each = nonsensitive(var.dev_lakebase_database_url != "") ? toset(["set"]) : toset([])
        content {
          name        = "LAKEBASE_DATABASE_URL"
          secret_name = "lakebase-database-url-dev"
        }
      }

      dynamic "env" {
        for_each = nonsensitive(var.dev_zug_devs_agent_api_key != "") ? toset(["set"]) : toset([])
        content {
          name        = "ZUG_DEVS_AGENT_API_KEY"
          secret_name = "zug-devs-agent-api-key-dev"
        }
      }

      liveness_probe {
        transport = "HTTP"
        port      = 8000
        path      = "/api/health"
      }

      readiness_probe {
        transport = "HTTP"
        port      = 8000
        path      = "/api/health"
      }
    }
  }

  ingress {
    external_enabled = true
    target_port      = 8000
    transport        = "auto"

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }

  depends_on = [azurerm_role_assignment.key_vault_secrets_user_dev]
}

# Easy Auth for dev: same Entra registration, same exemptions.
# Remember the dev redirect URI on the registration (checklist).
resource "azapi_resource" "dev_auth" {
  count = var.enable_dev ? 1 : 0

  type      = "Microsoft.App/containerApps/authConfigs@2024-03-01"
  name      = "current"
  parent_id = azurerm_container_app.dev[0].id
  body      = local.easy_auth_body
}
