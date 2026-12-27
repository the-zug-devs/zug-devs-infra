# Entra Easy Auth setup — Martin's steps

Decided 2026-12-25: **Entra Easy Auth for humans, API key for
machines.** Terraform (`terraform/auth.tf`) creates the ACA auth
config; this document is the part only you can do in the Azure
portal, in order. Nothing here is applied yet — Terraform still
runs plan → show → approve → apply.

How it fits together:

- Browser pages: unauthenticated → redirect to Entra login. Only
  your account gets in (step 3 below).
- `/api/wealth/*` and `/api/health` are exempted from Easy Auth at
  the edge. The app authorizes wealth routes itself: Easy Auth
  principal header (your browser session) OR `X-API-Key` (Muse).
- The Entra variables in Terraform have **no defaults** — a plan
  without them fails instead of deploying an open app. So the app
  registration (below) comes *before* the first apply.

## Order of operations

1. Bootstrap state storage + fill `backend.tf` (README steps 1–3).
2. GitHub OIDC app registration + role + GitHub variables
   (README steps 4–6). This is a *different* registration from the
   Easy Auth one below — do not reuse it.
3. Easy Auth app registration (this doc, steps A–D).
4. GitHub secrets/variables for the Entra values (step E).
5. First `terraform plan` → review → approve → apply.
6. Add the real redirect URI (step F) and verify (step G).

## A. Create the app registration

Azure portal → **Microsoft Entra ID** → **App registrations** →
**New registration**:

- **Name:** `zug-devs-hq-easy-auth`
- **Supported account types:** *Accounts in this organizational
  directory only* (single tenant).
- **Redirect URI:** platform **Web**, value
  `https://placeholder.invalid/.auth/login/aad/callback`
  (the real ACA hostname doesn't exist until first apply; you will
  replace this in step F — login cannot work until you do).
- Click **Register**.

On the app's **Overview** page, copy:

- **Application (client) ID** → becomes `ENTRA_CLIENT_ID`
- **Directory (tenant) ID** → becomes `ENTRA_TENANT_ID`

## B. Application ID URI

On the app: **Expose an API** → **Set** (Application ID URI) →
accept the default `api://<client-id>` → **Save**.

(Terraform allows both `<client-id>` and `api://<client-id>` as
token audiences; setting the URI keeps both valid.)

## C. Client secret

On the app: **Certificates & secrets** → **Client secrets** →
**New client secret**:

- **Description:** `aca-easy-auth`
- **Expires:** 24 months (longest offered; calendar a rotation
  before it lapses — an expired secret breaks browser login, not
  the API-key path).
- **Add**, then immediately copy the secret **Value** (not the
  Secret ID). It is shown once. This becomes
  `ENTRA_CLIENT_SECRET`. Do not paste it in chat or commit it.

## D. Restrict to your account only

By default anyone in the tenant could sign in. Lock it down:

1. Microsoft Entra ID → **Enterprise applications** → open
   `zug-devs-hq-easy-auth`.
2. **Properties** → **Assignment required?** → **Yes** → **Save**.
3. **Users and groups** → **Add user/group** → select only your
   own account → **Assign**.

## E. Put the values where Terraform reads them

GitHub repo `the-zug-devs/zug-devs-infra` → Settings → Secrets and
variables → Actions:

| Name | Tab | Value |
|---|---|---|
| `ENTRA_TENANT_ID` | Variables | Directory (tenant) ID from step A |
| `ENTRA_CLIENT_ID` | Variables | Application (client) ID from step A |
| `ENTRA_CLIENT_SECRET` | Secrets | Secret Value from step C |

The Terraform workflow must pass them through as
`TF_VAR_entra_tenant_id`, `TF_VAR_entra_client_id`,
`TF_VAR_entra_client_secret` (workflow file is yours to paste —
check it maps these three before the first plan).

For local runs instead:
`export TF_VAR_entra_tenant_id=... TF_VAR_entra_client_id=... TF_VAR_entra_client_secret=...`

## F. After first apply: real redirect URI

1. Get the app URL: `terraform output container_app_url`
   (looks like `https://zug-devs-hq-prd.<suffix>.centralus.azurecontainerapps.io`).
2. App registration → **Authentication** → under **Web** redirect
   URIs, replace the placeholder with
   `https://<that-hostname>/.auth/login/aad/callback` → **Save**.
3. While there, confirm **ID tokens** is checked under
   *Implicit grant and hybrid flows* (Easy Auth's web login uses
   the authorization code flow; if the portal's Easy Auth blade
   ever re-creates this registration it checks this box — verify
   rather than assume).

## G. Verify (all four must hold)

1. Private/incognito window → app URL → redirects to Entra login;
   sign in as you → the app loads, Metrics page shows data
   (principal-header path).
2. Sign in as any other account (or none) → blocked.
3. Machine path, no browser:
   `curl -H "X-API-Key: <key>" https://<hostname>/api/wealth/metrics`
   → 200. Without the header → 401.
4. `curl https://<hostname>/api/health` → 200, no auth.
   `curl https://<hostname>/docs` → redirect to login (and docs are
   disabled in production anyway).

**Known uncertainty to check at step G.1:** whether ACA injects
`X-MS-CLIENT-PRINCIPAL` on the *exempted* `/api/wealth/*` paths
when the browser session is authenticated. Microsoft documents
header injection for authenticated requests and external callers
being unable to set the headers, but excluded-path behavior is not
explicitly documented. If the Metrics page 401s while logged in,
that's this. Fallbacks, in order: (1) check the app logs for the
401 and confirm the header's absence; (2) narrow `excludedPaths`
to the two write paths (`/api/wealth/values`,
`/api/wealth/definitions`) so reads go through Easy Auth normally,
and give Muse its pull path via a dedicated read route under the
exemption instead. Do not "fix" it by trusting the header without
`ZUG_TRUST_EASY_AUTH_HEADERS` or by opening reads.

## Rotation

- **Client secret:** new secret in portal (step C) → update
  `ENTRA_CLIENT_SECRET` GitHub secret → plan/approve/apply →
  delete the old secret in the portal.
- **API key:** see zug-devs-hq README, "API key hygiene".
