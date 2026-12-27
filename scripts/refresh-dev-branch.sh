#!/usr/bin/env bash
# Refresh the Lakebase dev branch from production (private staging).
#
# Reality check (verified Dec 2026): Lakebase branch reset is
# UI-ONLY. There is no `databricks postgres reset-branch` CLI
# command and no API/SDK method. This script therefore:
#   1. checks the dev branch state via the Databricks CLI
#      (exists, unprotected — protected branches cannot reset),
#   2. prints the exact UI steps.
# Reset replaces dev data+schema with prod's latest; local dev
# changes are lost; connection details do NOT change, so the dev
# app reconnects with no reconfiguration (brief connection drop).
#
# Delete+recreate via CLI would also refresh, but changes the
# endpoint/connection string and drifts Terraform state — not the
# supported path; use the UI reset.
#
# Usage:
#   DATABRICKS_HOST=https://<workspace-url> \
#   DATABRICKS_TOKEN=<token> \
#   ./scripts/refresh-dev-branch.sh [project_id] [branch_id]
# Defaults: project zug-devs, branch dev. No secrets in this file.
set -euo pipefail

PROJECT_ID="${1:-zug-devs}"
BRANCH_ID="${2:-dev}"
BRANCH_PATH="projects/${PROJECT_ID}/branches/${BRANCH_ID}"

if ! command -v databricks >/dev/null 2>&1; then
  echo "Databricks CLI not found; skipping state check." >&2
  echo "Install: https://docs.databricks.com/dev-tools/cli/install.html" >&2
else
  echo "Checking ${BRANCH_PATH} ..."
  # get-branch prints JSON; fail loudly if the branch is missing.
  BRANCH_JSON="$(databricks postgres get-branch "${BRANCH_PATH}")"
  echo "${BRANCH_JSON}"
  if printf '%s' "${BRANCH_JSON}" | grep -q '"is_protected": *true'; then
    echo "ERROR: branch is protected; protected branches cannot be reset." >&2
    echo "Unprotect it first (Terraform keeps dev unprotected; check for drift)." >&2
    exit 1
  fi
fi

cat <<EOF

Reset dev from prod (UI-only operation):
  1. Open the Lakebase App in your Databricks workspace.
  2. Open project "${PROJECT_ID}" -> Branches page.
  3. Menu next to "${BRANCH_ID}" -> "Reset from parent".
  4. Confirm. Dev data+schema are overwritten with prod's latest;
     anything written only in dev is lost.
  5. Connection details are unchanged — the dev Container App
     reconnects automatically after a brief drop. Verify the DEV
     badge app loads and shows current data.

Reminder: dev contains real prod data. Entra-gated, never
screenshot or share it.
EOF
