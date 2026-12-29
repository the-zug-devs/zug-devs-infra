#!/usr/bin/env bash
# One-time bootstrap: create the Azure storage account that holds
# Terraform state for zug-devs-infra.
#
# This is the chicken-and-egg step — the state account cannot be
# managed by the Terraform config whose state it stores, so it is
# created once with the Azure CLI. Everything after this is Terraform.
#
# What it creates:
#   - Resource group            rg-zug-devs
#   - Storage account           stzugdevs<suffix>  (Standard_LRS,
#                               hierarchical namespace / ADLS Gen2 on,
#                               public blob access off, TLS 1.2+)
#   - Blob container            tfstate  (private — Terraform state)
#   - Blob container            data     (private — future data lake use)
#   - 30-day blob + container soft delete, for state recovery
#     (blob versioning is not supported on HNS/ADLS Gen2 accounts)
#
# Prerequisites: Azure CLI installed and `az login` done, with the
# intended subscription selected (`az account show` to check).
#
# Usage:
#   ./scripts/bootstrap-state.sh              # reuses existing account
#                                             # in the resource group if
#                                             # present; otherwise derives
#                                             # a deterministic suffix
#                                             # from the subscription ID
#   STORAGE_SUFFIX=123456 ./scripts/bootstrap-state.sh
#   LOCATION=eastus ./scripts/bootstrap-state.sh
#
# Safe to re-run (idempotent): if a stzugdevs* storage account already
# exists in the resource group it is reused, never duplicated.
# No keys or secrets are printed or stored.

set -euo pipefail

RESOURCE_GROUP="${RESOURCE_GROUP:-rg-zug-devs}"
LOCATION="${LOCATION:-centralus}"

# Idempotency: reuse an existing stzugdevs* account in the resource
# group before inventing a name. Only if none exists do we derive a
# deterministic suffix from the subscription ID (same subscription ->
# same name on every run), unless STORAGE_SUFFIX/STORAGE_ACCOUNT is set.
if [ -z "${STORAGE_ACCOUNT:-}" ]; then
  EXISTING="$(az storage account list \
    --resource-group "${RESOURCE_GROUP}" \
    --query "[?starts_with(name, 'stzugdevs')].name | [0]" \
    -o tsv 2>/dev/null || true)"
  if [ -n "${EXISTING}" ] && [ "${EXISTING}" != "None" ]; then
    STORAGE_ACCOUNT="${EXISTING}"
    echo "Reusing existing storage account: ${STORAGE_ACCOUNT}"
  else
    if [ -z "${STORAGE_SUFFIX:-}" ]; then
      SUB_ID="$(az account show --query id -o tsv)"
      STORAGE_SUFFIX="$(printf '%s' "${SUB_ID}" | cksum | awk '{printf "%06d", $1 % 1000000}')"
    fi
    STORAGE_ACCOUNT="stzugdevs${STORAGE_SUFFIX}"
  fi
fi

echo "Subscription: $(az account show --query name -o tsv)"
echo "Resource group:  ${RESOURCE_GROUP} (${LOCATION})"
echo "Storage account: ${STORAGE_ACCOUNT}"
echo

# --- Resource group -------------------------------------------------
az group create \
  --name "${RESOURCE_GROUP}" \
  --location "${LOCATION}" \
  --output none
echo "Resource group ready: ${RESOURCE_GROUP}"

# --- Storage account ------------------------------------------------
# Hierarchical namespace (ADLS Gen2) can only be set at creation time,
# which is why it is enabled now even though state alone doesn't need
# it: the same account can serve as a data lake later.
if az storage account show \
     --name "${STORAGE_ACCOUNT}" \
     --resource-group "${RESOURCE_GROUP}" \
     --output none 2>/dev/null; then
  echo "Storage account already exists: ${STORAGE_ACCOUNT}"
else
  # Storage account names are globally unique across all of Azure.
  AVAILABLE="$(az storage account check-name \
    --name "${STORAGE_ACCOUNT}" \
    --query nameAvailable -o tsv)"
  if [ "${AVAILABLE}" != "true" ]; then
    echo "Name ${STORAGE_ACCOUNT} is taken. Re-run with a different STORAGE_SUFFIX." >&2
    exit 1
  fi

  az storage account create \
    --name "${STORAGE_ACCOUNT}" \
    --resource-group "${RESOURCE_GROUP}" \
    --location "${LOCATION}" \
    --sku Standard_LRS \
    --kind StorageV2 \
    --enable-hierarchical-namespace true \
    --allow-blob-public-access false \
    --allow-shared-key-access false \
    --min-tls-version TLS1_2 \
    --https-only true \
    --output none
  echo "Storage account created: ${STORAGE_ACCOUNT}"
fi

# Enforce no shared-key access even on a pre-existing account, matching
# the Entra-only auth story in backend.tf / README.
az storage account update \
  --name "${STORAGE_ACCOUNT}" \
  --resource-group "${RESOURCE_GROUP}" \
  --allow-shared-key-access false \
  --output none
echo "Shared-key access disabled (Entra auth only)."

# --- Containers -----------------------------------------------------
# --auth-mode login uses your Entra identity; no account key involved.
for CONTAINER in tfstate data; do
  az storage container create \
    --name "${CONTAINER}" \
    --account-name "${STORAGE_ACCOUNT}" \
    --auth-mode login \
    --public-access off \
    --output none
  echo "Container ready: ${CONTAINER} (private)"
done

# --- Soft delete (state recovery) -----------------------------------
# Blob versioning is not supported on hierarchical-namespace
# (ADLS Gen2) accounts, so soft delete is the recovery path.
az storage account blob-service-properties update \
  --account-name "${STORAGE_ACCOUNT}" \
  --resource-group "${RESOURCE_GROUP}" \
  --enable-delete-retention true \
  --delete-retention-days 30 \
  --enable-container-delete-retention true \
  --container-delete-retention-days 30 \
  --output none
echo "30-day blob + container soft delete enabled."

# --- What to do with these values -----------------------------------
SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
TENANT_ID="$(az account show --query tenantId -o tsv)"

cat <<EOF

Done. Next steps:

1. Put these values in terraform/backend.tf:
     resource_group_name  = "${RESOURCE_GROUP}"
     storage_account_name = "${STORAGE_ACCOUNT}"

2. Create the Entra app registration + GitHub OIDC federated
   credential and role assignment (README.md, "State backend",
   steps 4-5). The identity needs "Storage Blob Data Contributor"
   on this storage account.

3. Set these GitHub Actions variables on the-zug-devs/zug-devs-infra
   (Settings > Secrets and variables > Actions > Variables).
   They are identifiers, not secrets:
     ZUG_DEVS_AZURE_SUBSCRIPTION_ID = ${SUBSCRIPTION_ID}
     ZUG_DEVS_ENTRA_TENANT_ID       = ${TENANT_ID}
     ZUG_DEVS_AZURE_GITHUB_OIDC_CLIENT_ID       = <client ID of the app registration>

4. Locally: cd terraform && terraform init
EOF
