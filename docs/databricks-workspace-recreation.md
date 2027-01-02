# Recreating the Databricks workspace without the NAT gateway

Owner-approved 2027-01-01. `databricks.tf` now sets
`custom_parameters.no_public_ip = false`. The Azure API default
(`enableNoPublicIp=true`, Secure Cluster Connectivity on a
managed VNet) auto-created an hourly NAT gateway in
`rg-zug-devs-databricks-managed` — ~$1.20/day, ~$36/month —
for a platform that runs no classic compute at all (Lakebase is
serverless, the app is on Container Apps). December 2026
actuals: $3.60 total, $3.23 NAT Gateway + $0.36 Virtual Network,
everything else under a cent.

Changing `no_public_ip` does **not** force workspace
replacement in the current azurerm provider, and Azure rejects
the in-place NPIP update on a managed-VNet workspace
(`NetworkUpdateNotSupportedInManagedVnet`) — both learned from
the failed first Phase A apply on 2027-01-01. Replacement is
forced by a `terraform_data` + `replace_triggered_by` trigger
(PR #19), with one sharp edge: `replace_triggered_by` fires
only when the referenced resource is **updated or replaced**,
never when it is **created**. The apply that created the
trigger (2027-01-01, after `ENABLE_LAKEBASE=false` was wired)
destroyed the Lakebase project and production branch but
still showed the workspace as an in-place update, which Azure
rejected again. The trigger now exists in state, so **bumping
its `input`** plans an in-place update of `terraform_data`,
and that update fires `replace_triggered_by` — the next plan
shows the workspace replacement. (`triggers_replace` on the
`terraform_data` is not needed; it would replace the trigger
itself, and an input update is sufficient.) Remove the
trigger and lifecycle block in a follow-up once recreation
completes. Replacement
changes the workspace host and invalidates the PAT the
databricks provider authenticates with, while the Lakebase
project/branches/endpoints and the app service principals are
databricks-provider resources living in the old workspace. So
recreation is a **two-phase apply**, with the usual gate on each
phase: plan → show the owner → approval → apply that exact plan.

Nothing seeded is lost: as of 2027-01-01 the private seed has
never run and Lakebase holds no real data. What is destroyed
and recreated is empty infrastructure. The Container Apps, Key
Vaults, Entra registration, state storage, and Log Analytics
are untouched. The old managed resource group (NAT gateway,
VNet) is deleted by Azure with the old workspace; the new
workspace's managed group has neither.

Destroy ordering is handled in code: the Lakebase project and
both service principals `depends_on` the workspace resource, so
Terraform destroys databricks-provider resources while the old
workspace (and its PAT) still exists, and only then replaces
the workspace.

## Phase A — tear down Lakebase, replace the workspace

Prerequisite — workflow wiring (owner pastes; the Muse GitHub
App has no workflows permission): in
`.github/workflows/terraform.yml`, `TF_VAR_enable_lakebase`
must read the GitHub **variable**, defaulting to `false` when
unset, so it can be flipped between phases without a workflow
edit. The exact line, replacing any hard-coded or secret-sourced
`TF_VAR_enable_lakebase` entry in the workflow `env:`:

```yaml
  TF_VAR_enable_lakebase: ${{ vars.ENABLE_LAKEBASE || 'false' }}
```

Without this line the variable is ignored: on 2027-01-01 the
post-#19 plan created the service principals, Lakebase
endpoints, and dev branch (i.e. `enable_lakebase` evaluated
true) even though `ENABLE_LAKEBASE=false` was set. **Do not
approve any Phase A plan that creates service principals or
Lakebase resources** — that means the wiring is still wrong.

**State as of 2027-01-01 evening, after two partial Phase A
applies:** Lakebase is **fully destroyed** (endpoints, dev
branch, production branch — unprotected by the owner first —
and project); `terraform_data.databricks_workspace_recreation`
**exists in state**; the workspace is still the old SCC
version, NAT gateway still billing, because both applies
failed at the in-place workspace modify
(`NetworkUpdateNotSupportedInManagedVnet`);
`ENABLE_LAKEBASE` is `false` (variable and secret). Whether
the managed-resource-group budget was created is unconfirmed
— it may appear as a create in the next plan. The remaining
Phase A work is only: bump the trigger input (this PR),
replace the workspace, create the budget if it is not there
yet.

1. Paste the workflow line above, and set the GitHub variable
   `ENABLE_LAKEBASE` to `false` **before merging** the infra
   PR. The PR plan then already shows the Phase A shape;
   merging with it still effectively `true` would plan
   Lakebase/SP creation against the old workspace in the same
   apply that replaces it. (Variable set 2027-01-01; it stays
   `false` until Phase A completes.)
2. **Unprotect the production Lakebase branch** in the old
   workspace before re-running Phase A, or the branch destroy
   fails again with "cannot delete protected branch". (Done
   2027-01-01; branch and project since destroyed.) In the
   Databricks UI: Lakebase project → Branches → `production`
   → unprotect (exact UI wording unverified — look for a
   protect/unprotect toggle or menu item on the branch).
   Deleting the whole Lakebase project in the UI instead also
   works; Terraform state then just drops the already-gone
   resources on the next plan refresh. `is_protected = true`
   stays in `lakebase.tf` — protection is wanted in steady
   state; unprotecting is a one-time teardown step, and Phase
   B recreates the branch protected.
3. Merge the trigger-input-bump PR. The merge plan must show,
   and only show:
   - update in place:
     `terraform_data.databricks_workspace_recreation`
     (input `...-false` → `...-false-v2`);
   - **replace** (not modify):
     `azurerm_databricks_workspace.platform`
     ("will be replaced due to changes in
     replace_triggered_by"; no_public_ip true → false rides
     along). If the plan shows the workspace as an in-place
     update/modify, **stop — do not approve**; Azure will
     reject it again (`NetworkUpdateNotSupportedInManagedVnet`).
     Likewise stop if the plan **creates** any service
     principal, Lakebase branch/endpoint, or Key Vault SP
     secret — that means `enable_lakebase` is evaluating true
     again and the workflow wiring above is not in effect;
   - create: the managed-resource-group budget, only if the
     partial applies did not already create it.
   Nothing else. Lakebase destroys are already done.
   The plan runs against the **old** host with the **old** PAT —
   both are still valid at plan time, and `depends_on` keeps
   them valid through the destroys at apply time.
4. Owner approves the `production` environment gate; the saved
   Phase A plan applies. Outputs afterwards:
   `databricks_workspace_url` is the **new** host;
   `lakebase_*` outputs are empty.

## Between phases — owner steps (manual, ~5 minutes)

1. Open the new workspace (URL from the Phase A outputs). The
   owner already holds Contributor on the platform resource
   group (`owner_resource_group` in `resource_group.tf`), which
   inherits to the new workspace, so workspace-admin access
   carries over — no new grant needed.
2. Create a PAT in the new workspace: Settings → Developer →
   Access tokens → Generate new token. **Set the lifetime
   explicitly** (e.g. 365 days): the no-lifetime default drops
   to 14 days on 2027-03-15, which would silently break every
   later plan.
3. Update the GitHub secrets `DATABRICKS_HOST` (new workspace
   URL) and `DATABRICKS_TOKEN` (new PAT). The old PAT is dead
   with the old workspace; nothing else references it.
4. Set the GitHub variable `ENABLE_LAKEBASE` back to `true`.

## Phase B — recreate Lakebase + service principals

1. Dispatch the Terraform workflow (`workflow_dispatch` on
   main). The plan runs against the **new** host/PAT and must
   show creation of: Lakebase project, production + dev
   branches, both endpoints, `zug-devs-app-prd` /
   `zug-devs-app-dev` service principals + secrets, the Key
   Vault SP secrets, and the database env on both Container
   Apps. No workspace replacement in this plan — if it shows
   one, stop; something drifted.
2. Owner approves; the saved Phase B plan applies.
3. One-time Postgres role creation per branch (prod branch gets
   the prd client ID, dev branch the dev one; IDs are the
   `lakebase_service_principal_client_id_prd` / `_dev`
   outputs) — SQL in `terraform/databricks_service_principals.tf`.
4. Then migrations + private seed proceed as planned. Verify
   in Cost Analysis a few days later that
   `rg-zug-devs-databricks-managed` is ~$0 and no NAT gateway
   exists.

## If a phase fails midway

- Phase A apply failure after Lakebase destroys but before/during
  workspace replacement: re-dispatch with `ENABLE_LAKEBASE`
  still `false` and the old host/PAT still in the secrets; the
  plan converges (destroyed resources stay destroyed, workspace
  replacement retries). Two failure modes already seen
  (2027-01-01): "cannot delete protected branch" → unprotect
  the production branch (Phase A step 2); workspace shown as
  modify instead of replace → do not approve (a
  `replace_triggered_by` trigger does not fire on creation of
  the referenced resource; bumping its `input` once it exists
  in state is the forcing change);
  service principals / Lakebase resources shown as creates →
  `enable_lakebase` is evaluating true, fix the workflow
  wiring, do not approve. Do not flip the variable or secrets
  until Phase A completes and outputs show the new host.
- Phase B failure: fix forward with `ENABLE_LAKEBASE=true` and
  the new host/PAT; creates are idempotent. Never point the
  provider back at the old host — it no longer exists.
