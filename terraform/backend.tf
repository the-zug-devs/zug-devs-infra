# Terraform state backend: Azure Blob Storage (azurerm backend).
#
# Decided 2026-12-24: state lives in an Azure storage account with
# hierarchical namespace (ADLS Gen2) enabled, so the same account can
# double as a data lake ("data" container) alongside state ("tfstate"
# container). See README.md "State backend" for the one-time setup.
#
# Auth is Microsoft Entra ID + OIDC — no storage account keys anywhere:
#   - GitHub Actions: azure/login with a federated credential, then
#     ARM_CLIENT_ID / ARM_TENANT_ID / ARM_SUBSCRIPTION_ID env vars.
#   - Locally: `az login`, then the same ARM_* vars (or ARM_USE_AZUREAD).
#
# Locking is automatic: the backend takes a lease on the state blob
# before writing, so concurrent applies cannot corrupt state.
#
# TODO after running scripts/bootstrap-state.sh: replace the two
# placeholder values below with the names the script prints.
# Storage account names are globally unique across all of Azure,
# hence the suffix. `terraform init` will fail until these are real —
# that is intentional; there is no local-state fallback to drift into.

terraform {
  backend "azurerm" {
    resource_group_name  = "rg-zug-devs"       # TODO: confirm after bootstrap
    storage_account_name = "stzugdevsXXXXXX"   # TODO: replace XXXXXX with your suffix
    container_name       = "tfstate"
    key                  = "zug-dev-infra.tfstate"

    use_azuread_auth = true
    use_oidc         = true
  }
}
