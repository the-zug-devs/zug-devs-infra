# Azure Key Vault: the platform's secret stores (owner's call,
# 2026-12-26). ONE VAULT PER ENVIRONMENT — kv-zug-devs-prd and
# kv-zug-devs-dev (dev vault in dev.tf) — because Key Vault RBAC
# is vault-scoped with no per-secret RBAC: separate vaults make
# RBAC a real isolation boundary, so the dev app identity cannot
# read prod secrets at all (and vice versa). Standard tier — secrets operations are $0.03 per
# 10,000 with no base fee, so at this volume the vault is
# effectively free. Premium buys HSM-backed keys only; nothing here
# needs them.
#
# The Container App reads secrets as Key Vault references
# (container_app.tf) via a user-assigned managed identity, using
# versionless secret URIs: rotate a secret in the vault and ACA
# picks up the new version within ~30 minutes, restarting active
# revisions that consume it — no redeploy, no Terraform run.
#
# Authorization is Azure RBAC (not vault access policies):
#   - the deployer identity (whoever/whatever runs Terraform — the
#     GitHub OIDC app in CI, the owner locally) gets
#     "Key Vault Secrets Officer" so Terraform can write secrets;
#   - each app's managed identity gets "Key Vault Secrets User"
#     (read-only) on ITS OWN environment's vault only — the app
#     can never modify its own credentials, nor read the other
#     environment's.
#
# Why user-assigned identity instead of system-assigned: a
# system-assigned identity only exists after the app is created, so
# the role assignment granting it vault access cannot exist before
# the app's first revision tries to resolve its secret references —
# a chicken-and-egg that fails first deploys. The user-assigned
# identity and its role assignment are created first; the app then
# starts with access already in place.
#
# Tradeoffs, deliberate for a personal app:
#   - Soft delete 7 days (minimum), purge protection OFF. Purge
#     protection would lock the vault name for the retention window
#     after any delete/recreate cycle; for a single-owner app the
#     recovery value is low and the name-lock pain is real. Revisit
#     if this ever holds secrets that cannot be re-issued.
#   - Public network access enabled, firewall default Allow: ACA
#     Consumption in this design has no VNet integration, so the
#     app reaches the vault over the public endpoint. Access is
#     still gated by Entra ID + RBAC on every operation; the
#     firewall would only add IP allowlisting, and ACA egress IPs
#     are not stable enough to allowlist. Tighten if/when the app
#     moves behind a VNet.

data "azurerm_client_config" "current" {}

resource "azurerm_user_assigned_identity" "hq" {
  name                = "id-zug-devs-hq-prd"
  location            = local.location
  resource_group_name = local.resource_group_name
  tags                = merge(local.common_tags, { environment = "prd" })
}

resource "azurerm_key_vault" "prd" {
  name                       = var.key_vault_name_prd
  location                   = local.location
  resource_group_name        = local.resource_group_name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true

  soft_delete_retention_days = 7
  purge_protection_enabled   = false

  public_network_access_enabled = true

  network_acls {
    default_action = "Allow"
    bypass         = "AzureServices"
  }

  tags = merge(local.common_tags, { environment = "prd" })
}

# Deployer writes secrets (Terraform). In CI this is the GitHub OIDC
# app registration; locally it is the owner's az login identity.
resource "azurerm_role_assignment" "key_vault_secrets_officer_deployer" {
  scope                = azurerm_key_vault.prd.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# App reads secrets, nothing more.
resource "azurerm_role_assignment" "key_vault_secrets_user_app" {
  scope                = azurerm_key_vault.prd.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.hq.principal_id
}

# Secret values arrive via sensitive variables at apply time
# (TF_VAR_*, from GitHub secrets / the owner's secret store) and are
# never committed. Empty variable = secret not created yet, matching
# the app's fail-closed design: no LAKEBASE_DATABASE_URL means DB
# endpoints 503, no ZUG_DEVS_AGENT_API_KEY means agent writes 503.
# Once set, rotation can happen directly in the vault (portal/CLI)
# thanks to versionless references — but then Terraform state holds
# the old value and the next apply would revert it, so prefer
# rotating via the variable + apply, or update both.

resource "azurerm_key_vault_secret" "lakebase_database_url" {
  count = nonsensitive(var.lakebase_database_url != "") ? 1 : 0

  name         = "lakebase-database-url-prd"
  value        = var.lakebase_database_url
  key_vault_id = azurerm_key_vault.prd.id
  content_type = "Prod (prd) Lakebase Postgres connection string (LAKEBASE_DATABASE_URL)"
  tags         = merge(local.common_tags, { environment = "prd" })

  depends_on = [azurerm_role_assignment.key_vault_secrets_officer_deployer]
}

resource "azurerm_key_vault_secret" "zug_devs_agent_api_key" {
  count = nonsensitive(var.zug_devs_agent_api_key != "") ? 1 : 0

  name         = "zug-devs-agent-api-key-prd"
  value        = var.zug_devs_agent_api_key
  key_vault_id = azurerm_key_vault.prd.id
  content_type = "Prod (prd) agent client API key (ZUG_DEVS_AGENT_API_KEY)"
  tags         = merge(local.common_tags, { environment = "prd" })

  depends_on = [azurerm_role_assignment.key_vault_secrets_officer_deployer]
}

# Easy Auth client secret: one Entra registration serves both
# apps, so the same value is stored in BOTH vaults (this prd copy
# + entra_client_secret_dev in dev.tf) — each app reads only its
# own vault. No env suffix on the secret name; the vault provides
# the environment. Auth config references the ACA secret by name
# (auth.tf); that ACA secret is a Key Vault reference like the
# others. Required variable, so no count gate.
resource "azurerm_key_vault_secret" "entra_client_secret" {
  name         = "entra-client-secret"
  value        = var.entra_client_secret
  key_vault_id = azurerm_key_vault.prd.id
  content_type = "Entra Easy Auth client secret (shared prd/dev registration; prd vault copy)"
  tags         = merge(local.common_tags, { environment = "prd" })

  depends_on = [azurerm_role_assignment.key_vault_secrets_officer_deployer]
}
