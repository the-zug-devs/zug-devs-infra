# Azure Container Apps: hosts the zug-devs-hq container.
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
  log_analytics_workspace_id = azurerm_log_analytics_workspace.platform.id
  tags                       = local.common_tags
}

resource "azurerm_container_app" "hq" {
  name                         = var.app_name
  container_app_environment_id = azurerm_container_app_environment.platform.id
  resource_group_name          = local.resource_group_name
  revision_mode                = "Single"
  tags                         = local.common_tags

  identity {
    type = "SystemAssigned"
  }

  # Secrets are only declared once real values exist — an empty secret
  # value is rejected by Azure, and the app is designed to run
  # fail-closed without them (writes 503 until ZUG_API_KEY is set).
  dynamic "secret" {
    for_each = nonsensitive(var.database_url != "") ? toset(["set"]) : toset([])
    content {
      name  = "database-url"
      value = var.database_url
    }
  }

  # Referenced by the Easy Auth config (auth.tf) as
  # clientSecretSettingName. Variable is required/non-empty.
  secret {
    name  = "entra-client-secret"
    value = var.entra_client_secret
  }

  dynamic "secret" {
    for_each = nonsensitive(var.zug_api_key != "") ? toset(["set"]) : toset([])
    content {
      name  = "zug-api-key"
      value = var.zug_api_key
    }
  }

  template {
    min_replicas = 0 # scale to zero when idle — the whole point
    max_replicas = 1

    container {
      name   = "zug-devs-hq"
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
        name  = "ZUG_TRUST_EASY_AUTH_HEADERS"
        value = "true"
      }

      dynamic "env" {
        for_each = nonsensitive(var.database_url != "") ? toset(["set"]) : toset([])
        content {
          name        = "DATABASE_URL"
          secret_name = "database-url"
        }
      }

      dynamic "env" {
        for_each = nonsensitive(var.zug_api_key != "") ? toset(["set"]) : toset([])
        content {
          name        = "ZUG_API_KEY"
          secret_name = "zug-api-key"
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
}
