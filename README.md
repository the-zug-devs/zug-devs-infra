# zug-devs-infra

Terraform + GitHub Actions for The Zug Devs' personal platform. This repo
manages the infrastructure underneath
[zug-devs-hq](https://github.com/the-zug-devs/zug-devs-hq) — the Azure
Container App hosting the app, the Azure Databricks workspace hosting
paid Lakebase, and Log Analytics — the same app-repo / infra-repo split
used at work.

> **Public repo:** no secrets, IDs, or personal values are ever
> committed here. See [AGENTS.md](AGENTS.md).

## Target architecture (decided 2026-12-25)

Everything in one Azure subscription (pay-as-you-go), region
`centralus` by default:

- **App tier: Azure Container Apps** (Consumption, min replicas 0).
  True scale-to-zero inside a monthly free grant — ~$0 at personal
  scale. Databricks Apps was rejected for the app tier: no idle
  auto-stop for code-first apps, ~$150/month idle for a Medium app
  (scale-to-zero exists only in Beta for Genie App Builder
  micro-apps).
- **Data tier: paid Lakebase** in an Azure Databricks workspace
  (Premium SKU, required for Unity Catalog + Lakebase). Paid tiers
  exclude training on customer data; Free Edition reserves training
  rights, so real wealth/health values live only in paid Lakebase.
  Lakebase scales to zero; expected cost pennies to a few
  dollars/month. The workspace sets `no_public_ip = false`
  explicitly: the Azure default (SCC managed VNet) auto-creates
  an hourly NAT gateway (~$36/month) in the managed resource
  group, which this platform — no classic compute — does not
  need. See `terraform/databricks.tf` and
  `docs/databricks-workspace-recreation.md`.
- **State:** ADLS Gen2 storage, outside Terraform (see below).
- Full decision record, diagram, and costs:
  [zug-devs-hq/docs/architecture.md](https://github.com/the-zug-devs/zug-devs-hq/blob/main/docs/architecture.md).

Nothing is applied yet — this repo is code plus the
plan → show → approve → apply flow below.

## How changes flow

Plan → show it → get approval → apply:

- **Pull request** → GitHub Actions runs `terraform fmt -check`,
  `terraform validate`, and `terraform plan`, and posts the plan as a
  PR comment (updated in place on each push) for review.
- **Merge to `main`** → plan runs again and the plan file is saved as
  a workflow artifact; the apply job then waits for approval on the
  `production` GitHub Environment and applies **that saved plan file**
  (`terraform apply tfplan`) — never a fresh re-plan. What was shown
  is what gets applied. A concurrency group prevents racing applies.
- **Approval gate setup (required):** add required reviewers to the
  `production` environment (Settings → Environments → production →
  Required reviewers). Until that is configured, the environment
  exists but gates nothing — apply would run without waiting.
- Until the Azure configuration below is done, the workflow skips
  with a notice so the repo stays green pre-setup. Absent Databricks
  secrets do not block Azure-only plans.

Credentials, two separate systems:

- **Azure (state):** Entra ID + OIDC federation from GitHub Actions.
  No stored keys or secrets — only identifier variables
  (`ZUG_DEVS_AZURE_GITHUB_OIDC_CLIENT_ID`, `ZUG_DEVS_ENTRA_TENANT_ID`, `ZUG_DEVS_AZURE_SUBSCRIPTION_ID`).
- **Databricks (resources):** `DATABRICKS_HOST` + `DATABRICKS_TOKEN`
  GitHub secrets. Databricks Free Edition has no account console or
  account-level APIs, so OIDC federation cannot be configured there;
  a stored credential with an explicit lifetime is used instead.

## State backend — Azure Blob Storage

Decided 2026-12-24. Terraform state lives in an Azure storage account
via the `azurerm` backend (`terraform/backend.tf`):

- **Locking is automatic.** The backend takes a lease on the state
  blob before writing, so concurrent applies cannot corrupt state.
  No separate lock table.
- **Hierarchical namespace (ADLS Gen2) is enabled at creation** —
  it cannot be turned on later — so the same account doubles as a
  data lake: `tfstate` container for state, `data` container for
  future platform data. Both private.
- **Blob versioning + 30-day soft delete** are on, so a bad apply's
  state can be rolled back.
- **Cost is pennies per year.** A ~1 MB state file and a handful of
  transactions price out near zero. Honest caveat: Azure Blob has no
  always-free tier (the 5 GB free is 12-months-only on a new account),
  so this is "effectively free," not literally $0 forever.
- **State is plain text and can contain secrets.** The container
  stays private, access is Entra-authenticated only, and no storage
  account key is used anywhere. Never commit `.tfstate` files
  (see `.gitignore`).

### One-time setup

1. **Azure account.** Create a free Azure account if needed
   (https://azure.microsoft.com/free — includes $200 credit for
   30 days), then install the Azure CLI and sign in:

   ```bash
   az login
   az account show   # confirm the intended subscription
   ```

2. **Bootstrap the state account.** The state account can't be
   managed by the Terraform config whose state it stores, so it is
   created once by script (safe to re-run):

   ```bash
   ./scripts/bootstrap-state.sh
   ```

   This creates resource group `rg-zug-devs`, storage account
   `stzugdevs<suffix>` (Standard_LRS, ADLS Gen2, public access off),
   the `tfstate` and `data` containers, and versioning/soft delete.
   Shared-key access is disabled (Entra auth only). Re-running reuses
   the existing `stzugdevs*` account in the resource group — it never
   creates a second one. It prints the values for the next steps.
   No keys are printed.

3. **Fill in `terraform/backend.tf`** with the printed
   `resource_group_name` and `storage_account_name` (storage account
   names are globally unique, hence the suffix), and commit that.

4. **Entra app registration for GitHub OIDC.** In the Azure portal:
   Microsoft Entra ID → App registrations → New registration
   (name e.g. `github-zug-devs-infra`, single tenant, no redirect URI).
   Note the **Application (client) ID** and **Directory (tenant) ID**.
   Then on that app: Certificates & secrets → Federated credentials →
   Add credential → GitHub Actions deploying Azure resources, with:
   - Organization: `the-zug-devs`
   - Repository: `zug-devs-infra`
   - Entity type: Branch, branch `main`

   (Add a second federated credential with entity type
   "Pull request" if PR plans should also read state — they should,
   for a real plan. Apply stays gated by the GitHub Environment.)

5. **Role assignment.** On the storage account: Access control (IAM)
   → Add role assignment → **Storage Blob Data Contributor** →
   assign to the app registration from step 4. Scope it to the
   storage account, not the subscription. Your own user needs the
   same role for local `terraform` runs.

6. **GitHub Actions variables** on `the-zug-devs/zug-devs-infra`
   (Settings → Secrets and variables → Actions → Variables tab —
   these are identifiers, not secrets):
   `ZUG_DEVS_AZURE_GITHUB_OIDC_CLIENT_ID`, `ZUG_DEVS_ENTRA_TENANT_ID`, `ZUG_DEVS_AZURE_SUBSCRIPTION_ID`.
   Plus `TF_VAR_owner_entra_object_id` (your Entra user object
   ID — the only account assigned to the Easy Auth app). The
   Easy Auth registration itself is Terraform-managed
   (`terraform/entra.tf`); the deployer needs Microsoft Graph
   `Application.ReadWrite.OwnedBy` + admin consent — see
   `docs/entra-easy-auth.md`. No Entra client secret exists as a
   variable or GitHub secret: Entra generates it during apply
   and Terraform writes it straight into both Key Vaults.
   Plus the Databricks secrets `DATABRICKS_HOST` / `DATABRICKS_TOKEN`
   when the workspace exists, and **required reviewers on the
   `production` environment** (Settings → Environments → production) —
   that reviewer list is the approval gate for apply; without it,
   nothing waits for approval. Branch protection on `main`
   (Settings → Branches) is likewise owner-configured; recommended:
   require a pull request and the Terraform plan check before merging.

7. **Initialize:**

   ```bash
   cd terraform
   terraform init
   terraform plan
   ```

## Notes

- The resource group is created by the bootstrap script (it holds the
  state account) and read by Terraform as a data source
  (`manage_resource_group = false`), so no apply can endanger state
  storage.
- The Container App's live image tag is owned by CI
  (`az containerapp update`); Terraform ignores image drift.
- Secrets live in **Azure Key Vault — one vault per environment**
  (`kv-zug-devs-prd` in `keyvault.tf`, `kv-zug-devs-dev` in
  `dev.tf`; Standard tier, RBAC authorization). Key Vault RBAC is
  vault-scoped with no per-secret RBAC, so separate vaults make
  RBAC a real isolation boundary: each app identity holds Secrets
  User on its own vault only and cannot read the other
  environment's secrets. Per-environment secrets carry a `-prd` /
  `-dev` suffix — `databricks-client-secret-prd` (the prd
  service principal's OAuth secret, Terraform-generated),
  `zug-devs-agent-api-key-prd` (the agent client credential —
  Muse, distinct from Entra human auth) in the prd vault,
  `databricks-client-secret-dev`, `zug-devs-agent-api-key-dev` in
  the dev vault — plus `entra-client-secret` stored as a copy in
  **both** vaults (one Terraform-managed Entra registration for
  both apps, so no suffix; each app reads only its own vault;
  the value is Entra-generated during apply, never a variable).
  Other values arrive via sensitive Terraform variables at apply time, never
  committed; optional secrets are created only once real values
  exist, and the app fails closed without them. The Container App
  reads them as Key Vault references (versionless URIs) via a
  user-assigned identity holding Key Vault Secrets User; the
  deployer holds Secrets Officer.
- **Rotation:** supplied secrets — update the variable and apply.
  Terraform-generated secrets (Entra, Databricks service
  principals) — bump the matching rotation-id variable
  (`entra_client_secret_rotation_id` /
  `databricks_service_principal_secret_rotation_id`) and apply;
  ACA picks up versionless references within ~30 minutes and
  restarts consuming revisions. Rotating in the vault only
  leaves Terraform state holding the old value for the next
  apply to revert.
- **Lakebase auth is service-principal OAuth, no connection
  string.** With `enable_lakebase=true`, Terraform creates one
  Databricks service principal per environment
  (`zug-devs-app-prd` / `zug-devs-app-dev`, workspace access
  only, 365-day OAuth secret) and wires each app with
  `DATABRICKS_HOST`, `DATABRICKS_CLIENT_ID`,
  `LAKEBASE_ENDPOINT_RESOURCE_NAME`, `PGHOST`, `PGUSER`,
  `PGDATABASE` plus `DATABRICKS_CLIENT_SECRET` as a Key Vault
  reference. The app mints 60-minute database credentials per
  connection. The generated secret exists in Databricks,
  Terraform state (private, Entra-auth-only), the encrypted
  1-day plan artifact, the environment's Key Vault, and the
  Container App secret env — never a variable or output. Rotate
  before the 365-day expiry via the rotation-id bump above.
  One-time after first apply, per branch in the Lakebase SQL
  editor (client IDs are Terraform outputs
  `lakebase_service_principal_client_id_prd` / `_dev`; prod
  branch gets prd, dev branch gets dev):
  `CREATE EXTENSION IF NOT EXISTS databricks_auth;`
  `SELECT databricks_create_role('<client-id>', 'SERVICE_PRINCIPAL');`
  plus CONNECT / schema grants for that role.

## Environments

Prod + dev (`enable_dev`, default true): second scale-to-zero
Container App in the same environment, own identity, own Key
Vault (`kv-zug-devs-dev`; prod `kv-zug-devs-prd`), Lakebase dev
branch cloned from prod. Naming convention: per-environment
resources end `-prd` / `-dev` (apps `zug-devs-hq-prd` /
`zug-devs-hq-dev`, identities `id-zug-devs-hq-prd` /
`id-zug-devs-hq-dev`, vaults `kv-zug-devs-prd` /
`kv-zug-devs-dev`); shared resources (resource group, ACA
environment, Databricks workspace, Log Analytics, budget,
Lakebase project) carry no suffix. Lakebase branch exception: rename is unsupported and the
root branch is platform-named `production`; dev branch is `dev`.
Dev is private staging with **real data** — Entra-gated, DEV-badged,
never screenshot/share it. Refresh = Lakebase App → Branches → dev →
"Reset from parent" (UI-only; connection details unchanged;
`scripts/refresh-dev-branch.sh` checks state and prints steps).
Two vaults (one per environment) make RBAC the isolation
boundary — dev identity cannot read prod secrets. See
`terraform/keyvault.tf` + `terraform/dev.tf`.

## Layout

```text
terraform/
  main.tf            providers (azurerm + databricks + azapi + azuread), tags
  backend.tf         azurerm state backend (Entra + OIDC)
  variables.tf       region, image, secrets, workspace name
  resource_group.tf  bootstrap-owned RG (data source) + Log Analytics
  container_app.tf   ACA environment + zug-devs-hq-prd app (scale-to-zero)
  keyvault.tf        prd Key Vault (kv-zug-devs-prd) + RBAC + identity + secrets
  dev.tf             dev environment (app, identity, kv-zug-devs-dev, auth)
  lakebase.tf        Lakebase project/branch/endpoint (min CU, 60s suspend)
  databricks_service_principals.tf  per-env SPs for Lakebase OAuth auth
  budget.tf          $10/mo budget alerts (platform + Databricks managed RG)
  auth.tf            ACA Easy Auth (Entra) via azapi; /api/wealth/* exempt
  entra.tf           Easy Auth app registration (Terraform-managed)
  databricks.tf      Azure Databricks workspace (Premium, for Lakebase)
  app.tf             why there is no databricks_app resource
  outputs.tf         app URL, workspace URL
docs/
  entra-easy-auth.md   manual OIDC bootstrap + Terraform-managed Easy Auth
  databricks-workspace-recreation.md  two-phase workspace replacement (NAT fix)
scripts/
  bootstrap-state.sh   one-time Azure state-account bootstrap
.github/workflows/terraform.yml
```
