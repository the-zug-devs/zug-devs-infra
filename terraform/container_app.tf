# Azure Container Apps: hosts the prod (prd) zug-devs-hq container.
# Naming: per-environment resources end -prd / -dev; shared
# resources (environment, vault, workspace) carry no suffix.
#
# Why ACA (decided 2026-12-25, see zug-devs-hq docs/architecture.md):
# true scale-to-zero on the Consumption plan — min replicas 0, no
# charge while idle, and a monthly free grant (180k vCPU-seconds,
# 360k GiB-seconds, 2M requests) a personal app lives inside.
# Databricks Apps has no idle auto-stop and bills ~$150/month for an
# idle Medium app, so the app tier lives here and only the database
# (paid Lakebase) lives in Databricks.

resource "azurerm_container_app_environment" "platform" {
  name                       = "cae-zug-devs"
  location                   = local.location
  resource_group_name        = local.resource_group_name
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = azurerm_log_analytics_workspace.platform.id
  tags                       = local.common_tags

  # Azure auto-creates this default profile; declaring it stops
  # every plan proposing to remove it (azurerm 5.x drift).
  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_container_app" "hq" {
  name                         = var.app_name
  container_app_environment_id = azurerm_container_app_environment.platform.id
  resource_group_name          = local.resource_group_name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption" # Azure-stamped default; declared to stop plan drift
  tags                         = merge(local.common_tags, { environment = "prd" })

  # User-assigned (not system-assigned) so the identity and its
  # Key Vault Secrets User role assignment exist before the app's
  # first revision resolves secret references. See keyvault.tf.
  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.hq.id]
  }

  # Secrets are Key Vault references (keyvault.tf), never plain
  # values. Versionless URIs: rotating a secret in the vault is
  # picked up by ACA within ~30 minutes with an automatic revision
  # restart. The app runs fail-closed without them: with
  # enable_lakebase=false no database env is declared at all (DB
  # endpoints 503), and agent writes 503 until
  # ZUG_DEVS_AGENT_API_KEY is set.
  dynamic "secret" {
    for_each = var.enable_lakebase ? toset(["set"]) : toset([])
    content {
      name                = "databricks-client-secret-prd"
      key_vault_secret_id = azurerm_key_vault_secret.databricks_client_secret_prd[0].versionless_id
      identity            = azurerm_user_assigned_identity.hq.id
    }
  }

  # Referenced by the Easy Auth config (auth.tf) as
  # clientSecretSettingName. Value is Terraform-generated (entra.tf).
  secret {
    name                = "entra-client-secret"
    key_vault_secret_id = azurerm_key_vault_secret.entra_client_secret.versionless_id
    identity            = azurerm_user_assigned_identity.hq.id
  }

  dynamic "secret" {
    for_each = nonsensitive(var.zug_devs_agent_api_key != "") ? toset(["set"]) : toset([])
    content {
      name                = "zug-devs-agent-api-key-prd"
      key_vault_secret_id = azurerm_key_vault_secret.zug_devs_agent_api_key[0].versionless_id
      identity            = azurerm_user_assigned_identity.hq.id
    }
  }

  template {
    min_replicas = 0 # scale to zero when idle — the whole point
    max_replicas = 1

    container {
      name   = "zug-devs-hq-prd"
      image  = var.container_image
      cpu    = var.container_cpu
      memory = var.container_memory

      # Production posture: interactive docs off, Easy Auth
      # principal headers trusted (only true behind ACA's edge —
      # see zug-devs-hq app/auth.py).
      env {
        name  = "ZUG_ENV"
        value = "production"
      }

      env {
        name  = "ZUG_DEVS_ENVIRONMENT"
        value = "prd"
      }

      env {
        name  = "ZUG_TRUST_EASY_AUTH_HEADERS"
        value = "true"
      }

      # API-key requests act as the owner (zug-devs-hq app/auth.py);
      # without this the app 503s every agent call. Same variable
      # Easy Auth assignment uses; value supplied via TF_VAR, never
      # committed.
      env {
        name  = "ZUG_OWNER_ENTRA_OID"
        value = var.owner_entra_object_id
      }

      # Lakebase service-principal OAuth (databricks_service_principals.tf):
      # the app mints 60-minute database credentials from the SP
      # secret on each new connection. Identifiers/host are plain
      # env; only the secret is a Key Vault reference.
      dynamic "env" {
        for_each = var.enable_lakebase ? {
          DATABRICKS_HOST                 = var.databricks_host
          DATABRICKS_CLIENT_ID            = databricks_service_principal.app_prd[0].application_id
          LAKEBASE_ENDPOINT_RESOURCE_NAME = databricks_postgres_endpoint.primary[0].name
          PGHOST                          = databricks_postgres_endpoint.primary[0].status.hosts.host
          PGUSER                          = databricks_service_principal.app_prd[0].application_id
          PGDATABASE                      = "databricks_postgres"
        } : {}
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = var.enable_lakebase ? toset(["set"]) : toset([])
        content {
          name        = "DATABRICKS_CLIENT_SECRET"
          secret_name = "databricks-client-secret-prd"
        }
      }

      dynamic "env" {
        for_each = nonsensitive(var.zug_devs_agent_api_key != "") ? toset(["set"]) : toset([])
        content {
          name        = "ZUG_DEVS_AGENT_API_KEY"
          secret_name = "zug-devs-agent-api-key-prd"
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

  # CI rolls new images with `az containerapp update`; Terraform owns
  # the app's shape, not which image revision is live. Without this,
  # every plan would try to revert the image to var.container_image.
  lifecycle {
    ignore_changes = [template[0].container[0].image]
  }

  # The app identity must already hold Key Vault Secrets User when
  # the first revision resolves secret references. (RBAC propagation
  # can still lag a few minutes on first apply; a failed first
  # revision that succeeds on retry is that, not a config error.)
  depends_on = [azurerm_role_assignment.key_vault_secrets_user_app]
}
